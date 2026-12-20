#!/usr/bin/env python3
import json
import os
import sys

_HERE = os.path.dirname(os.path.abspath(__file__))
_VENDOR = os.path.join(_HERE, "vendor")
if os.path.isdir(_VENDOR) and _VENDOR not in sys.path:
    sys.path.insert(0, _VENDOR)

from mutagen import File  # noqa: E402


def _open_easy(path):
    f = File(path, easy=True)
    if f is None:
        raise RuntimeError(f"Unsupported or unreadable file: {path}")
    if f.tags is None:
        try:
            f.add_tags()
        except Exception:
            # Some formats may not support adding tags. continue with empty view.
            pass
    return f


def _tags_to_dict(f):
    tags = {}
    if f.tags is None:
        return tags
    for k in f.keys():
        v = f.get(k)
        if isinstance(v, list):
            tags[k] = [str(x) for x in v]
        elif v is None:
            continue
        else:
            tags[k] = [str(v)]
    return tags


def _info_to_dict(f):
    info = {}
    info_obj = getattr(f, "info", None)
    if info_obj is None:
        return info
    for attr in (
        "length",
        "bitrate",
        "sample_rate",
        "channels",
        "bits_per_sample",
        "codec",
        "codec_description",
        "bitrate_mode",
    ):
        if hasattr(info_obj, attr):
            val = getattr(info_obj, attr)
            if val is not None:
                # normalize non-JSON-native values
                if isinstance(val, (int, float, str, bool)):
                    info[attr] = val
                else:
                    info[attr] = str(val)
    return info


def cmd_read(path):
    f = _open_easy(path)
    out = {
        "_source": os.path.abspath(path),
        "_format": type(f).__name__,
        "info": _info_to_dict(f),
        "tags": _tags_to_dict(f),
    }
    print(json.dumps(out, indent=2, ensure_ascii=False))


def cmd_write(path):
    data = json.load(sys.stdin)
    if not isinstance(data, dict):
        raise RuntimeError("JSON input must be an object")
    tags = data.get("tags")
    if not isinstance(tags, dict):
        raise RuntimeError("JSON must contain a 'tags' object")

    f = _open_easy(path)
    if f.tags is None:
        try:
            f.add_tags()
        except Exception as e:
            raise RuntimeError(f"Cannot add tags for this file: {e}")

    # Remove keys that were deleted from the JSON
    for k in list(f.keys()):
        if k not in tags:
            try:
                del f[k]
            except Exception:
                # Ignore keys that cannot be removed
                pass

    # Set/update keys from JSON
    for k, v in tags.items():
        if v is None:
            try:
                if k in f:
                    del f[k]
            except Exception:
                pass
            continue
        if isinstance(v, list):
            f[k] = [str(x) for x in v]
        elif isinstance(v, (str, int, float, bool)):
            f[k] = [str(v)]
        else:
            raise RuntimeError(f"Tag '{k}' must be a list of strings (or string)")

    f.save()
    print("ok")


def main():
    if len(sys.argv) < 3:
        print("usage: omni_media.py read|write <path>", file=sys.stderr)
        sys.exit(2)

    cmd = sys.argv[1]
    path = sys.argv[2]

    if cmd == "read":
        cmd_read(path)
    elif cmd == "write":
        cmd_write(path)
    else:
        print(f"unknown command: {cmd}", file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        print(str(e), file=sys.stderr)
        sys.exit(1)
