# EcoLearn – optimised media (`optimisedMedia` technique)

Eco Mode's `optimisedMedia` technique opens a smaller copy of each learning material instead of the file the lecturer uploaded. This file records exactly how those copies are made, so the comparison can be reproduced and checked.

## 1. Where the files come from

| Step | What happens |
|---|---|
| Upload | The admin CLI ([EcoLearn_Admin_CLI](https://github.com/Ellis7886/EcoLearn_Admin_CLI), `materials_management.js`) uploads the original to `materials/original/<materialId>/<file>` and stores its URL in `file_url` (and the path in `original_file_path`). |
| Optimise | The upload triggers the Cloud Function `optimizeMaterial` (`functions/index.js` in the same repository, a Storage `onObjectFinalized` trigger). |
| Store | The function uploads the result to `materials/optimized/<materialId>/<name>_720p.<ext>` and sets `eco_file_path` and `optimization_status: "completed"` on the material in Firestore. |
| Use | With `optimisedMedia` on, the app opens `eco_file_path`; with it off, `file_url` (`lib/helpers/material_opener.dart`). |

## 2. Conversion settings

### Images (library: `sharp` 0.35.3)

| Setting | Value |
|---|---|
| Resize | Fit **inside 1280 × 720** px, aspect ratio kept, never enlarged |
| Output format | JPEG (any input format, e.g. PNG, is re-encoded) |
| JPEG quality | 80 |

### Videos (`ffmpeg`, bundled by `ffmpeg-static` 5.3.0)

| Setting | FFmpeg option | Value |
|---|---|---|
| Video codec | `-c:v` | H.264 (`libx264`) |
| Resolution | `-vf scale=...` | Fit inside **1280 × 720**, aspect ratio kept (`force_original_aspect_ratio=decrease`) |
| Frame rate | `-r` | 30 fps |
| Quality | `-crf` | 28 (constant quality; no fixed bitrate) |
| Encoder preset | (not set) | x264 default, `medium` |
| Audio | `-c:a`, `-b:a` | AAC, 128 kbit/s |
| Container | `-movflags` | MP4 with `+faststart` (playback can start before the whole file has downloaded) |

Note: unlike images, the video settings **can enlarge** a video smaller than 720p, because the scale filter has no "never enlarge" condition. Check the test videos are at least 720p, or the "optimised" file may be larger than the original.

Function resources: 2 vCPU, 2 GiB memory, 540 s timeout, at most 10 instances.

### Not optimised

| Type | What Eco Mode uses |
|---|---|
| PDF | The original file. The function skips it. |
| Audio | The original file. The function skips it. |

For these types `optimisedMedia` has no effect, so the technique is only tested in the video and image scenarios. (Earlier versions of the app showed an error for PDFs and audio when `optimisedMedia` was on, because there was no optimised file; they now fall back to the original.)

## 3. Size of every test file

Generate the table from Firebase, instead of copying sizes by hand:

```bash
# in the EcoLearn_Admin_CLI folder (needs serviceAccountKey.json)
node media_report.js
```

It writes `media_report.csv` and `media_report.md`, with the original size, the optimised size and the reduction for every material. It also warns about images or videos that have no optimised file. Paste `media_report.md` below and into the thesis appendix, and record the date you ran it.

For the thesis, also record the properties of each **original** test file (resolution, duration, bitrate for videos; pixel size and format for images). For example: `ffprobe -v error -show_entries format=duration,bit_rate:stream=width,height -of csv=p=0 <file>`.

<!-- Paste media_report.md here -->

| Material | Type | Original (MB) | Optimised (MB) | Reduction |
|---|---|---|---|---|
| *(run `node media_report.js`)* | | | | |

## 4. What to write in the thesis

- The savings from `optimisedMedia` depend on these settings and on the original files. Report both, so readers can see that a large saving comes from, for example, converting a 1080p video to 720p at CRF 28.
- These settings lower the visual quality. The usability evaluation should check that videos and images are still good enough to learn from in Eco Mode.
