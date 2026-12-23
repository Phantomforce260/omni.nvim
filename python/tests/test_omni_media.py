import io
import json
import os
import sys
import unittest
from contextlib import redirect_stdout
from unittest import mock

# Make python/ importable and vendor/ visible (same as script expects)
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
PY_DIR = os.path.join(ROOT, "python")
VENDOR = os.path.join(PY_DIR, "vendor")
if PY_DIR not in sys.path:
    sys.path.insert(0, PY_DIR)
if VENDOR not in sys.path:
    sys.path.insert(0, VENDOR)

import omni_media  # noqa: E402


class FakeInfo:
    length = 12.5
    bitrate = 320000
    sample_rate = 44100
    channels = 2
    bits_per_sample = 16
    codec = "mp3"
    nope = "ignore-me"


class FakeTags(dict):
    pass


class FakeFile:
    def __init__(self, tags=None):
        self.tags = FakeTags(tags or {})
        self.info = FakeInfo()
        self.saved = False

    def keys(self):
        return list(self.tags.keys())

    def get(self, k, default=None):
        return self.tags.get(k, default)

    def __getitem__(self, k):
        return self.tags[k]

    def __setitem__(self, k, v):
        self.tags[k] = v

    def __delitem__(self, k):
        del self.tags[k]

    def __contains__(self, k):
        return k in self.tags

    def save(self):
        self.saved = True

    def add_tags(self):
        if self.tags is None:
            self.tags = FakeTags()
        return self.tags


class TestHelpers(unittest.TestCase):
    def test_tags_to_dict_normalizes_values(self):
        f = FakeFile({"title": ["Hello"], "artist": "Someone", "tracknumber": [1], "none": None})
        out = omni_media._tags_to_dict(f)
        self.assertEqual(out["title"], ["Hello"])
        self.assertEqual(out["artist"], ["Someone"])
        self.assertEqual(out["tracknumber"], ["1"])
        self.assertNotIn("none", out)

    def test_info_to_dict_filters_and_normalizes(self):
        f = FakeFile()
        out = omni_media._info_to_dict(f)
        self.assertEqual(out["length"], 12.5)
        self.assertEqual(out["bitrate"], 320000)
        self.assertEqual(out["sample_rate"], 44100)
        self.assertEqual(out["channels"], 2)
        self.assertEqual(out["bits_per_sample"], 16)
        self.assertEqual(out["codec"], "mp3")
        self.assertNotIn("nope", out)

    def test_info_to_dict_stringifies_non_json_native(self):
        class WeirdInfo:
            length = b"bytes"

        f = FakeFile()
        f.info = WeirdInfo()
        out = omni_media._info_to_dict(f)
        self.assertEqual(out["length"], "b'bytes'")


class TestRead(unittest.TestCase):
    def test_cmd_read_outputs_expected_shape(self):
        fake = FakeFile({"title": ["Song"], "artist": ["Me"]})
        with mock.patch.object(omni_media, "_open_easy", return_value=fake):
            buf = io.StringIO()
            with redirect_stdout(buf):
                omni_media.cmd_read("/tmp/song.mp3")
        data = json.loads(buf.getvalue())
        self.assertEqual(os.path.abspath("/tmp/song.mp3"), data["_source"])
        self.assertEqual("FakeFile", data["_format"])
        self.assertIn("info", data)
        self.assertEqual(data["tags"]["title"], ["Song"])
        self.assertEqual(data["tags"]["artist"], ["Me"])


class TestWrite(unittest.TestCase):
    def test_cmd_write_updates_removes_and_saves(self):
        fake = FakeFile({"title": ["Old"], "artist": ["Old Artist"], "album": ["Old Album"]})
        payload = {
            "tags": {
                "title": ["New"],
                "artist": ["Old Artist"],
                "genre": ["Rock"],
                "album": None,
            }
        }
        with mock.patch.object(omni_media, "_open_easy", return_value=fake):
            with mock.patch.object(sys, "stdin", io.StringIO(json.dumps(payload))):
                buf = io.StringIO()
                with redirect_stdout(buf):
                    omni_media.cmd_write("/tmp/song.mp3")
        self.assertEqual(fake.tags["title"], ["New"])
        self.assertEqual(fake.tags["artist"], ["Old Artist"])
        self.assertEqual(fake.tags["genre"], ["Rock"])
        self.assertNotIn("album", fake.tags)
        self.assertTrue(fake.saved)
        self.assertEqual(buf.getvalue().strip(), "ok")

    def test_cmd_write_accepts_scalar_values(self):
        fake = FakeFile({})
        payload = {"tags": {"tracknumber": 1, "comment": "hi", "flag": True}}
        with mock.patch.object(omni_media, "_open_easy", return_value=fake):
            with mock.patch.object(sys, "stdin", io.StringIO(json.dumps(payload))):
                with redirect_stdout(io.StringIO()):
                    omni_media.cmd_write("/tmp/song.mp3")
        self.assertEqual(fake.tags["tracknumber"], ["1"])
        self.assertEqual(fake.tags["comment"], ["hi"])
        self.assertEqual(fake.tags["flag"], ["True"])

    def test_cmd_write_rejects_invalid_payloads(self):
        fake = FakeFile({})
        with mock.patch.object(omni_media, "_open_easy", return_value=fake):
            with mock.patch.object(sys, "stdin", io.StringIO("[]")):
                with self.assertRaises(RuntimeError):
                    omni_media.cmd_write("/tmp/song.mp3")
            with mock.patch.object(sys, "stdin", io.StringIO(json.dumps({"tags": []}))):
                with self.assertRaises(RuntimeError):
                    omni_media.cmd_write("/tmp/song.mp3")
            with mock.patch.object(sys, "stdin", io.StringIO(json.dumps({"tags": {"bad": {"x": 1}}}))):
                with self.assertRaises(RuntimeError):
                    omni_media.cmd_write("/tmp/song.mp3")


class TestCLI(unittest.TestCase):
    def test_main_usage_and_unknown_command(self):
        with mock.patch.object(sys, "argv", ["omni_media.py"]):
            with self.assertRaises(SystemExit) as cm:
                omni_media.main()
            self.assertEqual(cm.exception.code, 2)

        with mock.patch.object(sys, "argv", ["omni_media.py", "nope", "x"]):
            with self.assertRaises(SystemExit) as cm:
                omni_media.main()
            self.assertEqual(cm.exception.code, 2)


if __name__ == "__main__":
    unittest.main()
