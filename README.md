# omni.nvim

Edit media file metadata directly in Neovim.

`omni.nvim` opens supported audio/video files as a JSON buffer. Edit the metadata, save with `:w`, and the changes are written back to the file.

> **Note:** Image metadata editing is planned but not included yet. Coming soon.

## How it works

- Opening a supported media file loads its metadata into a scratch-like buffer as JSON.
- Saving the buffer (`:w`) validates the JSON and writes metadata back to the source file.
- Two backends are used depending on file type:
  - **mutagen** (via bundled Python script): `mp3`, `flac`, `ogg`, `opus`, `m4a`, `wav`, `aiff`, `mp4`, `m4v`
  - **ffprobe/ffmpeg**: `webm`, `avi`, `mov`, `mkv`

### Editable fields

- **mutagen backend:** edit the `tags` object. Top-level fields like `_source`, `_format`, and `info` are read-only.
- **ffmpeg backend:** edit `format.tags`. Other fields (streams, format metadata outside `tags`, etc.) are read-only.

When `guard` is enabled (default), `omni.nvim` refuses to write if read-only fields were changed.

## Dependencies

- [Neovim](https://neovim.io/) >= 0.10 (uses `vim.system`)
- [Python 3](https://www.python.org/) (`python3` by default)
- [mutagen](https://mutagen.readthedocs.io/) is **vendored** in `python/vendor/` (no separate install required for the mutagen backend)
- [FFmpeg](https://ffmpeg.org/) (`ffprobe` for reading, `ffmpeg` for writing) for ffmpeg-backed formats (`webm`, `avi`, `mov`, `mkv`)

## Installation

### lazy.nvim

```lua
{
  "Phantomforce260/omni.nvim",
  opts = {
    -- optional overrides
  },
}
```

## Configuration

Defaults:

```lua
require("omni").setup({
  -- File extensions intercepted by BufReadCmd/BufWriteCmd
  extensions = {
    "mp3", "flac", "ogg", "m4a", "opus", "wav",
    "mp4", "webm", "mov", "avi", "m4v",
  },

  -- Binary names / paths
  python = "python3",
  ffmpeg = "ffmpeg",
  ffprobe = "ffprobe",

  -- Prevent writes when read-only fields are changed.
  -- Set to false to allow writing anyway.
  guard = true,
})
```

## Usage

1. Open a supported media file in Neovim (e.g. `:e song.mp3`).
2. Edit the JSON metadata (usually the `tags` / `format.tags` values).
3. Save with `:w` to apply changes.

Example (mutagen-backed file):

```json
{
  "_source": "/path/to/song.mp3",
  "_format": "MP3",
  "info": {
    "length": 215.2,
    "bitrate": 320000
  },
  "tags": {
    "title": ["My Song"],
    "artist": ["Artist Name"]
  }
}
```

## Notes

- Tag values are written as lists of strings (matching mutagen's interface).
- The ffmpeg backend rewrites the file to a temporary output and replaces the original; it is intended for common tag edits.
- Removing/clearing some tags depends on format/backend support.
- Image metadata support is not implemented yet.
