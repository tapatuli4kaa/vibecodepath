import hashlib
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from TelepathCache import stage


def field(number, data):
    size = len(data)
    length = bytearray()
    while size >= 128:
        length.append(128 | (size & 127))
        size >>= 7
    return bytes([8 * number + 2, *length, size]) + data


class CacheTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name) / "work"
        self.snapshot = self.root.parent / "snapshot"

    def store(self, data, kind="cas"):
        digest = hashlib.sha256(data).hexdigest()
        path = self.root / kind / digest[:2] / digest
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return path.relative_to(self.root)

    def output(self, package, blob):
        path = f"bazel-out/ios_arm64-opt/bin/{package}/file.o".encode()
        return field(2, field(1, path) + field(2, field(1, blob.name.encode())))

    def test_only_complete_dependency_actions_are_staged(self):
        shared = self.store(b"reusable")
        secret = self.store(b"secret")
        good = self.output("submodules/TelegramCore", shared)
        action = self.store(good, "ac")
        self.store(self.output("Telegram", secret), "ac")
        self.store(good + self.output("submodules/BuildConfig", secret), "ac")
        missing = self.store(b"missing")
        (self.root / missing).unlink()
        self.store(self.output("third-party/webrtc", missing), "ac")
        self.store(b"truncated", "ac")
        stage(self.root, self.snapshot)
        self.assertEqual({p.relative_to(self.snapshot) for p in self.snapshot.rglob("*")
                          if p.is_file()}, {shared, action})

    def test_oversize_action_is_skipped_as_a_unit(self):
        big = self.store(b"x" * 2048)
        self.store(self.output("third-party/td", big), "ac")
        with self.assertRaises(SystemExit):
            stage(self.root, self.snapshot, limit=1024)
        self.assertFalse(any(self.snapshot.iterdir()))
