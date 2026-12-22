#!/usr/bin/env python3
"""telepath badges: a tiny signed lookup service, and the command that manages it.

the app asks about people by key: GET /v1/badge/<key>, where key is
sha256("telepath-badge-v1:" + user id) in hex, or up to 100 keys at once with
POST /v1/badges {"keys": [...]}, answered {"answers": {key: answer}} with the
same signed answer per key. there is no listing endpoint, so the server only
ever answers about the keys asked about, and nginx limits how fast one address
may ask: 5 requests a second, and the batch route 2 a second on its own (up to
200 keys a second, 1000 at once). a key is only a hash of a user id, so that
limit, not the key, is what bounds how fast one address can learn who has
badges; the client's hmac covers neither the body nor a nonce. GET /v1/rev
answers {"rev": "..."}, a string that changes whenever anything an answer
depends on changes (badges.json, an arrangement), so the app asks everyone it
knows again at once instead of waiting for its cached answers to go stale; it
says nothing about who has badges. every answer is signed with an ed25519 key
that never leaves this server; the app carries only the public key, so nobody else can make
a badge appear, even by putting another server in the middle.

    telepath_badges.py serve                      run the service (systemd does this)
    telepath_badges.py keygen                     make the signing key, print the public key
    telepath_badges.py pubkey                     print the public key again
    telepath_badges.py add <user id> <emoji id> [--left] [--title TEXT]
    telepath_badges.py remove <user id> [emoji id]
    telepath_badges.py list
    telepath_badges.py reset-owner <user id>     forget the key bound to a user's badges

state lives in /var/lib/telepath-badges (badges.json, readable by root and the
service only) and the key in /etc/telepath-badges/signing.key.

"my badges": a person arranges the badges they were given (which side of the
name, the order, hidden ones, whose title the profile shows) from the app
(POST /v1/own), signed with the account's own ed25519 key, which every device
of the account derives alike. the server takes the key only once telegram
itself has said whose it is: the app asks for a code (POST /v1/bind/begin,
signed), sends "/start <code>" to the telepath bot from the account without
showing anything, and the bot, which telegram tells who wrote, binds the key
to that account, deletes the message and says nothing; the app deletes the
chat. an arrangement can only reorder or hide what was granted, never add a
badge or change a title. bindings and arrangements live in own.json, written
by the service; the bot token is in /etc/telepath-badges/bot.token.

settings profiles: the app publishes a profile of telepath's options (POST
/v1/profiles {"name", "values"}) and gets a random 12 character code, the time
the link stops working and a token; GET /v1/profile/<code> gives the name and
the options to anyone with the code, and POST /v1/profile/revoke {"code",
"token"} removes it. nothing says who published one, there is no listing, and
the server keeps only the token's hash. one file per profile in profiles/.

every request must carry X-Telepath-Client: "<unix time>.<hex hmac-sha256>"
over "<time>\n<method>\n<path>" with the client key in
/etc/telepath-badges/client.key, which only the app's builds hold (a ci
secret); without it the service answers 404 as if nothing were there. no
client key file: the check is off.
"""
import argparse
import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import shutil
import sys
import tempfile
import threading
import time
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from cryptography.hazmat.primitives import serialization
from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey

DATA_DIR = os.environ.get("TELEPATH_BADGES_DATA", "/var/lib/telepath-badges")
KEY_PATH = os.environ.get("TELEPATH_BADGES_KEY", "/etc/telepath-badges/signing.key")
BADGES_PATH = os.path.join(DATA_DIR, "badges.json")
LISTEN = ("127.0.0.1", int(os.environ.get("TELEPATH_BADGES_PORT", "4590")))
KEY_PREFIX = "telepath-badge-v1:"
# how long an answer stays valid in the app; a removed badge disappears at the latest this long after removal.
ANSWER_TTL = 3 * 24 * 3600
MAX_ITEMS = 6
SERVICE_GROUP = "telepath-badges"
KEY_RE = re.compile(r"^[0-9a-f]{64}$")
OWN_PATH = os.path.join(DATA_DIR, "own.json")
BOT_TOKEN_PATH = os.environ.get("TELEPATH_BADGES_BOT_TOKEN", "/etc/telepath-badges/bot.token")
BIND_TTL = 120
CLIENT_KEY_PATH = os.environ.get("TELEPATH_BADGES_CLIENT_KEY", "/etc/telepath-badges/client.key")
CLOCK_SKEW = 300
MAX_BODY = 16384
# the most keys one batch lookup answers.
MAX_BATCH = 100
PROFILES_DIR = os.path.join(DATA_DIR, "profiles")
# no i, l, o or u, which are misread; the app reads them as 1, 1, 0 and v.
PROFILE_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
PROFILE_CODE_RE = re.compile("^[%s]{12}$" % PROFILE_ALPHABET)
PROFILE_KEY_RE = re.compile(r"^telepath\.[A-Za-z0-9.]{1,80}$")
PROFILE_TTL = 90 * 24 * 3600
MAX_PROFILES = 5000
MAX_PROFILE_VALUES = 250
MAX_PROFILE_NAME = 64
MAX_PROFILE_STRING = 4096


def user_key(user_id):
    return hashlib.sha256((KEY_PREFIX + str(int(user_id))).encode()).hexdigest()


def load_badges():
    try:
        with open(BADGES_PATH, encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return {"users": {}}


def save_badges(data):
    os.makedirs(DATA_DIR, mode=0o750, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=DATA_DIR, prefix=".badges-")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1, sort_keys=True)
    os.chmod(tmp, 0o640)
    try:
        shutil.chown(tmp, group=SERVICE_GROUP)  # readable by the service, no one else
    except (LookupError, PermissionError):
        pass
    os.replace(tmp, BADGES_PATH)


def load_key():
    with open(KEY_PATH, "rb") as f:
        return serialization.load_pem_private_key(f.read(), password=None)


def public_key_b64(key):
    raw = key.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    return base64.b64encode(raw).decode()


def signed_answer(key, lookup_key, items):
    payload = json.dumps({
        "v": 1,
        "key": lookup_key,
        "exp": int(time.time()) + ANSWER_TTL,
        "items": items,
    }, ensure_ascii=False, separators=(",", ":"), sort_keys=True).encode()
    return {
        "payload": base64.b64encode(payload).decode(),
        "sig": base64.b64encode(key.sign(payload)).decode(),
    }


def batch_keys(body):
    """the keys a batch lookup asks about: valid ones only, each once, at most MAX_BATCH; None when the body is not a
    batch lookup."""
    keys = body.get("keys") if isinstance(body, dict) else None
    if not isinstance(keys, list):
        return None
    result = []
    seen = set()
    for value in keys:
        if isinstance(value, str) and KEY_RE.match(value) and value not in seen:
            seen.add(value)
            result.append(value)
            if len(result) >= MAX_BATCH:
                break
    return result


def batch_answers(sign_key, keys, lookup):
    """a signed answer for each key, as GET /v1/badge/<key> gives it; lookup(key) is the key's items."""
    return {"answers": {k: signed_answer(sign_key, k, lookup(k)) for k in keys}}


def revision(badges_mtime, own_revision):
    """a short string that changes with badges.json and with the arrangements; reveals nothing else."""
    return hashlib.sha256(("%r\n%r" % (badges_mtime, own_revision)).encode()).hexdigest()[:16]


class Index:
    """badges by lookup key, reloaded when the file changes."""

    def __init__(self):
        self.mtime = None
        self.by_key = {}
        self.by_user = {}
        self.lock = threading.Lock()

    def refresh(self):
        try:
            mtime = os.stat(BADGES_PATH).st_mtime
        except FileNotFoundError:
            mtime = None
        with self.lock:
            if mtime != self.mtime:
                self.mtime = mtime
                users = load_badges().get("users", {})
                self.by_user = {str(uid): entry.get("items", []) for uid, entry in users.items()}
                self.by_key = {user_key(uid): str(uid) for uid in users}

    def current_mtime(self):
        """the mtime of badges.json as last loaded, after loading it again if it changed."""
        self.refresh()
        with self.lock:
            return self.mtime

    def granted(self, user_id):
        self.refresh()
        return self.by_user.get(str(user_id), [])

    def get(self, lookup_key, own):
        self.refresh()
        uid = self.by_key.get(lookup_key)
        if uid is None:
            return []
        return arranged(self.by_user.get(uid, []), own.arrangement(uid))


def arranged(items, arrangement):
    """the granted items as their owner arranged them: the left ones, then the right ones, each in the owner's order,
    then any the owner has not placed yet, as granted; hidden ones left out, the chosen title's item marked "desc"."""
    if not arrangement:
        return list(items)
    by_id = {i["emoji"]: i for i in items}
    hidden = set(arrangement.get("hidden", []))
    result = []
    placed = set()
    for side in ("left", "right"):
        for emoji in arrangement.get(side, []):
            if emoji in by_id and emoji not in placed and emoji not in hidden:
                item = dict(by_id[emoji])
                item["placement"] = side
                result.append(item)
                placed.add(emoji)
    for item in items:
        if item["emoji"] not in placed and item["emoji"] not in hidden:
            result.append(dict(item))
    desc = arrangement.get("desc")
    if desc:
        for item in result:
            if item["emoji"] == desc and item.get("title"):
                item["desc"] = True
    return result


class Own:
    """the key bound to each account, and the arrangements (own.json)."""

    def __init__(self):
        self.lock = threading.Lock()
        self.data = load_own()
        self.nonces = {}
        self.pending = {}

    def save(self):
        save_own(self.data)

    def arrangement(self, user_id):
        with self.lock:
            return self.data["arrangements"].get(str(user_id))

    def fresh(self, pub, ts, nonce):
        """whether a signed request is recent and has not been seen before."""
        now = time.time()
        with self.lock:
            if abs(now - ts) > CLOCK_SKEW:
                return False
            for key in [k for k, t in self.nonces.items() if now - t > 2 * CLOCK_SKEW]:
                del self.nonces[key]
            if (pub, nonce) in self.nonces:
                return False
            self.nonces[(pub, nonce)] = now
            return True

    def is_bound(self, user_id, pub):
        with self.lock:
            return self.data["owners"].get(str(user_id)) == pub

    def begin(self, user_id, pub):
        now = time.time()
        with self.lock:
            for code in [c for c, p in self.pending.items() if now - p["created"] > BIND_TTL]:
                del self.pending[code]
            if len(self.pending) > 500:
                return None
            code = "tp_" + secrets.token_urlsafe(24)
            self.pending[code] = {"user": str(user_id), "pub": pub, "created": now, "bound": False}
            return code

    def confirm(self, code, sender_id):
        """binds the code's key when telegram says the code came from the account it was asked for."""
        with self.lock:
            entry = self.pending.get(code)
            if entry is None or time.time() - entry["created"] > BIND_TTL or entry["user"] != str(sender_id):
                return False
            entry["bound"] = True
            self.data["owners"][entry["user"]] = entry["pub"]
            self.save()
            return True

    def status(self, code):
        with self.lock:
            entry = self.pending.get(code)
            if entry is None or time.time() - entry["created"] > BIND_TTL:
                return None
            return entry["bound"]

    def store(self, user_id, arrangement):
        with self.lock:
            # an unchanged arrangement changes no answer, so it leaves the revision (and every client's cache) alone.
            if self.data["arrangements"].get(str(user_id)) == arrangement:
                return
            self.data["arrangements"][str(user_id)] = arrangement
            # kept in own.json, so neither a restart nor a bind (which saves the file too) changes it.
            self.data["rev"] += 1
            self.save()

    def current_revision(self):
        """changes with every arrangement that changes."""
        with self.lock:
            return self.data["rev"]


def load_own():
    try:
        with open(OWN_PATH, encoding="utf-8") as f:
            data = json.load(f)
    except FileNotFoundError:
        data = {}
    rev = data.get("rev", 0)
    return {"owners": data.get("owners", {}), "arrangements": data.get("arrangements", {}),
            "rev": rev if isinstance(rev, int) else 0}


def save_own(data):
    fd, tmp = tempfile.mkstemp(dir=DATA_DIR, prefix=".own-")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1, sort_keys=True)
    os.chmod(tmp, 0o660)
    try:
        shutil.chown(tmp, group=SERVICE_GROUP)  # written by the service
    except (LookupError, PermissionError):
        pass
    os.replace(tmp, OWN_PATH)


def clean_profile(body):
    """the name and options of a profile to publish; None when the body is not one."""
    name = body.get("name")
    values = body.get("values")
    if not isinstance(name, str) or not isinstance(values, dict) or len(values) > MAX_PROFILE_VALUES:
        return None
    name = "".join(c for c in name if c.isprintable()).strip()[:MAX_PROFILE_NAME]
    if not name:
        return None
    for key, value in values.items():
        if not PROFILE_KEY_RE.match(key):
            return None
        if isinstance(value, bool):
            continue
        if isinstance(value, int) and -2 ** 31 <= value < 2 ** 31:
            continue
        if isinstance(value, str) and len(value) <= MAX_PROFILE_STRING:
            continue
        return None
    return {"name": name, "values": values}


class Profiles:
    """the published settings profiles, one file each."""

    def __init__(self, directory=PROFILES_DIR):
        self.directory = directory
        self.lock = threading.Lock()

    def path(self, code):
        return os.path.join(self.directory, code + ".json")

    def load(self, code):
        """a published profile that is still valid."""
        try:
            with open(self.path(code), encoding="utf-8") as f:
                entry = json.load(f)
        except (FileNotFoundError, ValueError):
            return None
        return entry if entry["exp"] > time.time() else None

    def make_room(self):
        """removes the expired ones when there are too many; whether there is room for one more."""
        names = [n for n in os.listdir(self.directory) if n.endswith(".json")]
        if len(names) < MAX_PROFILES:
            return True
        # a file is written once, so its age is its profile's.
        oldest = time.time() - PROFILE_TTL
        left = len(names)
        for name in names:
            path = os.path.join(self.directory, name)
            if os.stat(path).st_mtime < oldest:
                os.remove(path)
                left -= 1
        return left < MAX_PROFILES

    def publish(self, profile):
        with self.lock:
            os.makedirs(self.directory, mode=0o750, exist_ok=True)
            if not self.make_room():
                return None
            code = "".join(secrets.choice(PROFILE_ALPHABET) for _ in range(12))
            token = secrets.token_urlsafe(24)
            expires = int(time.time()) + PROFILE_TTL
            entry = dict(profile, exp=expires, token=hashlib.sha256(token.encode()).hexdigest())
            fd, tmp = tempfile.mkstemp(dir=self.directory, prefix=".profile-")
            with os.fdopen(fd, "w", encoding="utf-8") as f:
                json.dump(entry, f, ensure_ascii=False, separators=(",", ":"))
            os.replace(tmp, self.path(code))
            return {"code": code, "token": token, "expires": expires}

    def revoke(self, code, token):
        with self.lock:
            entry = self.load(code)
            if entry is None:
                return False
            if not hmac.compare_digest(entry["token"], hashlib.sha256(token.encode()).hexdigest()):
                return False
            os.remove(self.path(code))
            return True


def load_client_key():
    try:
        with open(CLIENT_KEY_PATH, encoding="utf-8") as f:
            return bytes.fromhex(f.read().strip())
    except FileNotFoundError:
        return None


def client_allowed(client_key, header, method, path):
    """whether a request comes from the app: a fresh time and its hmac with the client key."""
    if client_key is None:
        return True
    try:
        ts, mac = (header or "").split(".", 1)
        if abs(time.time() - int(ts)) > CLOCK_SKEW:
            return False
    except ValueError:
        return False
    expected = hmac.new(client_key, ("%s\n%s\n%s" % (ts, method, path)).encode(), hashlib.sha256).hexdigest()
    return hmac.compare_digest(expected, mac.lower())


def clean_arrangement(raw, items):
    """the owner's arrangement with only their own badges, each once; None when it is not one."""
    if not isinstance(raw, dict):
        return None
    granted = {i["emoji"]: i for i in items}
    seen = set()
    result = {}
    for side in ("left", "right", "hidden"):
        values = raw.get(side, [])
        if not isinstance(values, list):
            return None
        cleaned = []
        for value in values:
            value = str(value)
            if value in granted and value not in seen:
                seen.add(value)
                cleaned.append(value)
        result[side] = cleaned
    desc = raw.get("desc")
    desc = str(desc) if desc is not None else None
    result["desc"] = desc if desc in granted and granted[desc].get("title") else None
    return result


class Bot:
    """the telepath bot: binds a key when an account sends it "/start <code>", then deletes that message. it never
    writes anything itself."""

    def __init__(self, token, own):
        self.token = token
        self.own = own
        self.username = None

    def call(self, method, params, timeout=10):
        data = urllib.parse.urlencode(params).encode()
        url = "https://api.telegram.org/bot%s/%s" % (self.token, method)
        with urllib.request.urlopen(url, data=data, timeout=timeout) as response:
            answer = json.load(response)
        if not answer.get("ok"):
            raise RuntimeError(answer.get("description", "telegram error"))
        return answer["result"]

    def run(self):
        offset = 0
        while True:
            try:
                if self.username is None:
                    self.username = self.call("getMe", {})["username"]
                updates = self.call("getUpdates", {"offset": offset, "timeout": 50, "allowed_updates": '["message"]'}, timeout=60)
                for update in updates:
                    offset = max(offset, update["update_id"] + 1)
                    self.handle(update.get("message") or {})
            except Exception as error:
                print("bot:", type(error).__name__, file=sys.stderr, flush=True)
                time.sleep(5)

    def handle(self, message):
        chat = message.get("chat") or {}
        sender = message.get("from") or {}
        parts = (message.get("text") or "").split()
        if chat.get("type") != "private" or sender.get("is_bot") or not sender.get("id"):
            return
        if len(parts) == 2 and parts[0] == "/start" and parts[1].startswith("tp_"):
            self.own.confirm(parts[1], sender["id"])
            try:
                self.call("deleteMessage", {"chat_id": chat["id"], "message_id": message["message_id"]})
            except Exception:
                pass


def serve():
    key = load_key()
    index = Index()
    own = Own()
    profiles = Profiles()
    client_key = load_client_key()
    bot = None
    try:
        with open(BOT_TOKEN_PATH, encoding="utf-8") as f:
            token = f.read().strip()
        if token:
            bot = Bot(token, own)
            threading.Thread(target=bot.run, daemon=True).start()
    except FileNotFoundError:
        pass

    class Handler(BaseHTTPRequestHandler):
        server_version = "telepath"
        sys_version = ""

        def log_message(self, *args):
            pass  # nginx logs requests; nothing about who asked is kept here

        def reply(self, code, body=None):
            data = json.dumps(body, separators=(",", ":")).encode() if body is not None else b""
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(data)

        def allowed(self, method):
            path = "/" + self.path.split("?", 1)[0].strip("/")
            if client_allowed(client_key, self.headers.get("X-Telepath-Client"), method, path):
                return True
            self.reply(404)
            return False

        def do_GET(self):
            if not self.allowed("GET"):
                return
            parts = self.path.split("?", 1)[0].strip("/").split("/")
            if len(parts) == 3 and parts[0] == "v1" and parts[1] == "badge" and KEY_RE.match(parts[2]):
                self.reply(200, signed_answer(key, parts[2], index.get(parts[2], own)))
            elif len(parts) == 2 and parts[0] == "v1" and parts[1] == "rev":
                self.reply(200, {"rev": revision(index.current_mtime(), own.current_revision())})
            elif len(parts) == 3 and parts[0] == "v1" and parts[1] == "profile" and PROFILE_CODE_RE.match(parts[2]):
                entry = profiles.load(parts[2])
                if entry is None:
                    self.reply(404)
                else:
                    self.reply(200, {"name": entry["name"], "values": entry["values"]})
            else:
                self.reply(404)

        def do_POST(self):
            if not self.allowed("POST"):
                return
            path = self.path.split("?", 1)[0].strip("/")
            try:
                length = int(self.headers.get("Content-Length", "0"))
                if length <= 0 or length > MAX_BODY:
                    raise ValueError()
                body = json.loads(self.rfile.read(length))
                if not isinstance(body, dict):
                    raise ValueError()
            except ValueError:
                self.reply(400)
                return
            if path == "v1/own":
                self.own_request(body)
            elif path == "v1/badges":
                keys = batch_keys(body)
                if keys is None:
                    self.reply(400)
                else:
                    self.reply(200, batch_answers(key, keys, lambda k: index.get(k, own)))
            elif path == "v1/profiles":
                profile = clean_profile(body)
                if profile is None:
                    self.reply(400)
                    return
                published = profiles.publish(profile)
                if published is None:
                    self.reply(503)
                else:
                    self.reply(200, published)
            elif path == "v1/profile/revoke":
                code, token = body.get("code"), body.get("token")
                if not isinstance(code, str) or not PROFILE_CODE_RE.match(code) or not isinstance(token, str):
                    self.reply(400)
                elif profiles.revoke(code, token):
                    self.reply(200, {})
                else:
                    self.reply(404)
            elif path == "v1/bind/status":
                code = body.get("code")
                state = own.status(code) if isinstance(code, str) else None
                if state is None:
                    self.reply(404)
                else:
                    self.reply(200, {"bound": state})
            else:
                self.reply(404)

        def own_request(self, body):
            try:
                payload_data = base64.b64decode(body["payload"], validate=True)
                signature = base64.b64decode(body["sig"], validate=True)
                payload = json.loads(payload_data)
                pub = payload["pub"]
                user = str(int(payload["userId"]))
                Ed25519PublicKey.from_public_bytes(base64.b64decode(pub, validate=True)).verify(signature, payload_data)
                ts = float(payload["ts"])
                nonce = str(payload["nonce"])[:64]
                op = payload["op"]
            except (KeyError, TypeError, ValueError, InvalidSignature):
                self.reply(403)
                return
            if payload.get("v") != 1:
                self.reply(400)
                return
            items = index.granted(user)
            if not items:
                self.reply(404)
                return
            if not own.fresh(pub, ts, nonce):
                self.reply(403)
                return
            if op == "bind":
                if bot is None or bot.username is None:
                    self.reply(503)
                    return
                code = own.begin(user, pub)
                if code is None:
                    self.reply(503)
                else:
                    self.reply(200, {"code": code, "bot": bot.username})
                return
            if not own.is_bound(user, pub):
                self.reply(401)
                return
            if op == "set":
                arrangement = clean_arrangement(payload.get("arrangement"), items)
                if arrangement is None:
                    self.reply(400)
                    return
                own.store(user, arrangement)
            elif op != "get":
                self.reply(400)
                return
            self.reply(200, {"userId": int(user), "items": items, "arrangement": own.arrangement(user)})

    ThreadingHTTPServer(LISTEN, Handler).serve_forever()


def main():
    parser = argparse.ArgumentParser(description="telepath badges")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("serve")
    sub.add_parser("keygen")
    sub.add_parser("pubkey")
    add = sub.add_parser("add")
    add.add_argument("user_id", type=int)
    add.add_argument("emoji_id", type=int, help="custom emoji document id")
    add.add_argument("--left", action="store_true", help="before the name instead of after it")
    add.add_argument("--title", default=None, help="shown when the badge is tapped")
    remove = sub.add_parser("remove")
    remove.add_argument("user_id", type=int)
    remove.add_argument("emoji_id", type=int, nargs="?")
    sub.add_parser("list")
    reset = sub.add_parser("reset-owner")
    reset.add_argument("user_id", type=int)
    args = parser.parse_args()

    if args.command == "serve":
        serve()
    elif args.command == "keygen":
        if os.path.exists(KEY_PATH):
            sys.exit("a key already exists; a new one would invalidate every app build")
        os.makedirs(os.path.dirname(KEY_PATH), mode=0o750, exist_ok=True)
        key = Ed25519PrivateKey.generate()
        pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
        fd = os.open(KEY_PATH, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o640)
        with os.fdopen(fd, "wb") as f:
            f.write(pem)
        print(public_key_b64(key))
    elif args.command == "pubkey":
        print(public_key_b64(load_key()))
    elif args.command == "add":
        data = load_badges()
        entry = data["users"].setdefault(str(args.user_id), {"items": []})
        items = [i for i in entry["items"] if i["emoji"] != str(args.emoji_id)]
        item = {"emoji": str(args.emoji_id), "placement": "left" if args.left else "right"}
        if args.title:
            item["title"] = args.title[:48]
        items.append(item)
        entry["items"] = items[-MAX_ITEMS:]
        save_badges(data)
        print("ok:", args.user_id, entry["items"])
    elif args.command == "remove":
        data = load_badges()
        entry = data["users"].get(str(args.user_id))
        if entry is None:
            sys.exit("no badges for this user")
        if args.emoji_id is None:
            del data["users"][str(args.user_id)]
        else:
            entry["items"] = [i for i in entry["items"] if i["emoji"] != str(args.emoji_id)]
            if not entry["items"]:
                del data["users"][str(args.user_id)]
        save_badges(data)
        print("ok")
    elif args.command == "reset-owner":
        data = load_own()
        if data["owners"].pop(str(args.user_id), None) is None:
            sys.exit("no key is bound to this user's badges")
        save_own(data)
        print("ok; restart the service to apply: systemctl restart telepath-badges")
    elif args.command == "list":
        for uid, entry in sorted(load_badges()["users"].items()):
            print(uid, json.dumps(entry["items"], ensure_ascii=False))


if __name__ == "__main__":
    main()
