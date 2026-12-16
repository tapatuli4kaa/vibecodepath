"""Stage reusable Bazel actions for the public GitHub Actions cache."""
import hashlib
import os
from pathlib import Path
import re
import sys


# Bazel 9 stores REv2 ActionResult messages in ac/ and SHA-256 blobs in cas/.
# Only stage results from dependency packages. In particular, BuildConfig
# embeds the API credentials and Telegram/ contains signing and packaging.
PACKAGE = re.compile(rb"bazel-out/[^/]+/bin/(submodules/(?!BuildConfig/)|third-party/|external/)")
DIGEST = re.compile(rb"\x0a\x40([0-9a-f]{64})")
EMPTY = hashlib.sha256(b"").hexdigest()
LIMIT = 8 * 1024 ** 3


def fields(data):
    """Read length-delimited fields of a protobuf, skipping varints."""
    def varint():
        nonlocal pos
        value = 0
        for shift in range(0, 64, 7):
            byte = data[pos]
            pos += 1
            value |= (byte & 127) << shift
            if byte < 128:
                return value
        raise ValueError("invalid varint")

    pos = 0
    while pos < len(data):
        tag = varint()
        if tag & 7 == 0:
            varint()
        elif tag & 7 == 2:
            size = varint()
            end = pos + size
            if end > len(data):
                raise ValueError("truncated message")
            yield tag >> 3, data[pos:end]
            pos = end
        else:
            raise ValueError("unsupported wire type")


def dependencies(root, result):
    def blobs(message):
        return {root / "cas" / h[:2] / h for h in
                (v.decode() for v in DIGEST.findall(message)) if h != EMPTY}

    files = set()
    has_output = False
    for field, value in fields(result):
        if field in (2, 3):  # OutputFile or OutputDirectory
            output = dict(fields(value))
            if not PACKAGE.match(output.get(1, b"")):
                return None
            has_output = True
            files.update(blobs(value))
            if field == 3:
                # A Tree also references the blobs of the files it contains.
                for tree in blobs(output[3]):
                    files.update(path for path in blobs(tree.read_bytes()) if path.exists())
        elif field in (6, 8):  # stdout/stderr digests
            files.update(blobs(value))
        elif field != 9:  # Skip actions with inline logs or symlink outputs.
            return None
    return files if has_output else None


def stage(root, destination, limit=LIMIT):
    destination.mkdir(parents=True)
    total = count = 0
    saved = set()
    # DiskCacheClient refreshes mtimes on hits. Prefer current results to stale ones.
    for entry in sorted((root / "ac").glob("*/*"), key=lambda p: p.stat().st_mtime, reverse=True):
        try:
            files = dependencies(root, entry.read_bytes())
            if files is None:
                continue
            new = (files | {entry}) - saved
            size = sum(path.stat().st_size for path in new)
        except (FileNotFoundError, KeyError, IndexError, ValueError):
            continue
        if total + size > limit:
            continue
        for path in new:
            target = destination / path.relative_to(root)
            target.parent.mkdir(parents=True, exist_ok=True)
            os.link(path, target)
        saved.update(new)
        total += size
        count += 1

    print(f"Staged {count} dependency actions ({total / 1024**2:.1f} MiB)")
    if not count:
        raise SystemExit("No reusable actions found, skipping cache upload")


if __name__ == "__main__":
    stage(Path(sys.argv[1]), Path(sys.argv[2]))
