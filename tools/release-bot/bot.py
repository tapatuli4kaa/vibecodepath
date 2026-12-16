#!/usr/bin/env python3
"""telepath release bot.

polls github and posts to a forum supergroup:
- new telepath builds (releases of the telepath repo, with the .ipa) to the builds topic;
- new telegram ios versions (release-* tags of telegram-ios) to the sources topic.

stdlib only. configuration comes from the environment (see telepath-bot.env.example).
on the first run it remembers what already exists and posts nothing.
"""

import calendar
import html
import json
import logging
import os
import re
import sys
import time
import urllib.error
import urllib.request

TOKEN = os.environ["BOT_TOKEN"]
CHAT_ID = int(os.environ.get("CHAT_ID", "-1006098020216"))
BUILDS_TOPIC = int(os.environ.get("BUILDS_TOPIC", "2"))
SOURCES_TOPIC = int(os.environ.get("SOURCES_TOPIC", "4"))
CLIENT_REPO = os.environ.get("CLIENT_REPO", "tapatuli4kaa/vibecodepath")
UPSTREAM_REPO = os.environ.get("UPSTREAM_REPO", "TelegramMessenger/Telegram-iOS")
INTERVAL = int(os.environ.get("POLL_INTERVAL", "180"))
STATE_PATH = os.environ.get("STATE_PATH", os.path.join(os.path.dirname(os.path.abspath(__file__)), "state.json"))
GITHUB_TOKEN = os.environ.get("GITHUB_TOKEN", "")

log = logging.getLogger("telepath-bot")

# etag -> cached body, so unchanged polls are 304s that do not count against github's rate limit
_etags = {}


def github(path):
    url = "https://api.github.com" + path
    headers = {"Accept": "application/vnd.github+json", "User-Agent": "telepath-release-bot"}
    if GITHUB_TOKEN:
        headers["Authorization"] = "Bearer " + GITHUB_TOKEN
    cached = _etags.get(url)
    if cached:
        headers["If-None-Match"] = cached[0]
    req = urllib.request.Request(url, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            data = json.load(resp)
            etag = resp.headers.get("ETag")
            if etag:
                _etags[url] = (etag, data)
            return data
    except urllib.error.HTTPError as e:
        if e.code == 304 and cached:
            return cached[1]
        raise


def telegram(method, **params):
    req = urllib.request.Request(
        "https://api.telegram.org/bot%s/%s" % (TOKEN, method),
        data=json.dumps(params).encode(),
        headers={"Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return json.load(resp)
    except urllib.error.HTTPError as e:
        body = json.loads(e.read() or b"{}")
        retry = body.get("parameters", {}).get("retry_after")
        if e.code == 429 and retry:
            time.sleep(retry + 1)
            return telegram(method, **params)
        raise RuntimeError("telegram %s failed: %s %s" % (method, e.code, body.get("description")))


def post(topic, text):
    telegram(
        "sendMessage",
        chat_id=CHAT_ID,
        message_thread_id=topic,
        text=text,
        parse_mode="HTML",
        link_preview_options={"is_disabled": True},
    )


def load_state():
    try:
        with open(STATE_PATH) as f:
            return json.load(f)
    except FileNotFoundError:
        return None


def save_state(state):
    tmp = STATE_PATH + ".tmp"
    with open(tmp, "w") as f:
        json.dump(state, f, indent=1)
    os.replace(tmp, STATE_PATH)


def mb(size):
    return "%.1f мб" % (size / 1024 / 1024)


def trim(text, limit=1500):
    text = (text or "").strip()
    return text if len(text) <= limit else text[:limit].rstrip() + "…"


# --- telepath builds ---

def client_releases():
    rels = github("/repos/%s/releases?per_page=30" % CLIENT_REPO)
    return [r for r in rels if not r.get("draft")]


def build_message(rel):
    e = html.escape
    ipa = next((a for a in rel.get("assets", []) if a["name"].endswith(".ipa")), None)
    lines = ["📦 <b>%s</b>" % e(rel.get("name") or rel["tag_name"])]
    meta = [e(rel["tag_name"])]
    if ipa:
        meta.append(mb(ipa["size"]))
    if rel.get("prerelease"):
        meta.append("pre-release")
    lines.append(" · ".join(meta))
    body = trim(rel.get("body"))
    if body:
        lines += ["", e(body)]
    links = []
    if ipa:
        links.append('<a href="%s">скачать ipa</a>' % e(ipa["browser_download_url"]))
    links.append('<a href="%s">релиз</a>' % e(rel["html_url"]))
    lines += ["", " · ".join(links)]
    return "\n".join(lines)


def check_builds(state):
    seen = set(state["builds"])
    fresh = [r for r in client_releases() if r["tag_name"] not in seen]
    for rel in sorted(fresh, key=lambda r: r.get("published_at") or ""):
        # the ipa is uploaded with the release; wait for it rather than post a release without a link
        if not any(a["name"].endswith(".ipa") and a.get("state", "uploaded") == "uploaded" for a in rel.get("assets", [])):
            age = time.time() - _ts(rel.get("published_at"))
            if age < 3600:
                log.info("release %s has no ipa yet, waiting", rel["tag_name"])
                continue
        post(BUILDS_TOPIC, build_message(rel))
        log.info("posted build %s", rel["tag_name"])
        state["builds"].append(rel["tag_name"])
        save_state(state)


# --- telegram ios sources ---

TAG_RE = re.compile(r"^release-(\d+(?:\.\d+)*)$")


def version_key(v):
    return tuple(int(x) for x in v.split("."))


def upstream_versions():
    tags = github("/repos/%s/tags?per_page=50" % UPSTREAM_REPO)
    out = {}
    for t in tags:
        m = TAG_RE.match(t["name"])
        if m:
            out[t["name"]] = (m.group(1), t["commit"]["sha"])
    return out


def source_message(tag, version, sha, previous):
    e = html.escape
    base = "https://github.com/%s" % UPSTREAM_REPO
    date = ""
    try:
        c = github("/repos/%s/commits/%s" % (UPSTREAM_REPO, sha))
        date = c["commit"]["committer"]["date"][:10]
    except Exception as ex:  # the date is a nicety
        log.warning("commit date for %s: %s", tag, ex)
    lines = ["🆕 <b>Telegram iOS %s</b> — новые исходники" % e(version)]
    lines.append(" · ".join(x for x in [e(tag), date, sha[:8]] if x))
    links = [
        '<a href="%s/tree/%s">исходники</a>' % (base, e(tag)),
        '<a href="%s/archive/refs/tags/%s.zip">zip</a>' % (base, e(tag)),
    ]
    if previous:
        links.append('<a href="%s/compare/%s...%s">изменения с %s</a>' % (base, e(previous[0]), e(tag), e(previous[1])))
    lines += ["", " · ".join(links)]
    return "\n".join(lines)


def check_sources(state):
    versions = upstream_versions()
    seen = set(state["sources"])
    fresh = sorted((t for t in versions if t not in seen), key=lambda t: version_key(versions[t][0]))
    for tag in fresh:
        version, sha = versions[tag]
        older = [t for t in versions if t != tag and version_key(versions[t][0]) < version_key(version)]
        prev_tag = max(older, key=lambda t: version_key(versions[t][0])) if older else None
        previous = (prev_tag, versions[prev_tag][0]) if prev_tag else None
        post(SOURCES_TOPIC, source_message(tag, version, sha, previous))
        log.info("posted sources %s", tag)
        state["sources"].append(tag)
        save_state(state)


def _ts(iso):
    if not iso:
        return time.time()
    return calendar.timegm(time.strptime(iso, "%Y-%m-%dT%H:%M:%SZ"))


def main():
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s", stream=sys.stdout)
    state = load_state()
    if state is None:
        state = {
            "builds": [r["tag_name"] for r in client_releases()],
            "sources": list(upstream_versions()),
        }
        save_state(state)
        log.info("first run: remembered %d builds and %d source tags", len(state["builds"]), len(state["sources"]))
    once = "--once" in sys.argv
    while True:
        for check in (check_builds, check_sources):
            try:
                check(state)
            except Exception as ex:
                log.warning("%s: %s", check.__name__, ex)
        # keep the state file small
        state["builds"] = state["builds"][-200:]
        state["sources"] = state["sources"][-200:]
        if once:
            return
        time.sleep(INTERVAL)


if __name__ == "__main__":
    main()
