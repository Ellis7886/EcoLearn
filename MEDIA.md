# EcoLearn – optimised media (`optimisedMedia` technique)

Eco Mode's `optimisedMedia` technique opens a smaller copy of each learning material instead of the file the lecturer uploaded. This file records exactly how those copies are made, so the comparison can be reproduced and checked.

The settings below are those of the Cloud Function in [EcoLearn_Admin_CLI](https://github.com/Ellis7886/EcoLearn_Admin_CLI) commit `99248c1` (3 Dec 2026, "Admin CLI updates"). **If the function changes, update this file.**

## 1. Where the files come from

| Step | What happens |
|---|---|
| Upload | The admin CLI (`materials_management.js`) uploads the original to `materials/original/<materialId>/<file>` and stores its URL in `file_url` (and the path in `original_file_path`). |
| Optimise | The upload triggers the Cloud Function `optimizeMaterial` (`functions/index.js`, a Storage `onObjectFinalized` trigger, region `asia-southeast1`, Node.js 24, 4 vCPU, 4 GiB, 540 s timeout). |
| Store | The function writes the result to `materials/optimized/<materialId>/...` and records the outcome on the material in Firestore (see section 3). |
| Use | With `optimisedMedia` on, the app opens `eco_file_path`; with it off, `file_url` (`lib/helpers/material_opener.dart`). If a material has no `eco_file_path`, the app uses the original. |

## 2. Conversion settings

### Images (library: `sharp` 0.35.3)

| Setting | Value |
|---|---|
| Orientation | Rotated according to EXIF, so photos stay upright |
| Resize | Fit **inside 1280 × 720** px, aspect ratio kept, never enlarged |
| Transparency | Flattened onto a white background |
| Output format | JPEG with the mozjpeg encoder (any input format, e.g. PNG, is re-encoded) |
| JPEG quality | 80 |
| Output name | `<name>_720p.jpg` |

### Videos (`ffmpeg`, bundled by `ffmpeg-static` 5.3.0)

| Setting | FFmpeg option | Value |
|---|---|---|
| Video codec | `-c:v` | H.264 (`libx264`) |
| Resolution | `-vf scale=...` | Fit inside **1280 × 720**, aspect ratio kept, width and height rounded down to even numbers |
| Frame rate | `-fpsmax` | At most 30 fps; slower videos keep their own frame rate |
| Quality | `-crf` | 28 (constant quality; no fixed bitrate) |
| Encoder preset | `-preset` | `veryfast` |
| Audio | `-c:a`, `-b:a` | AAC, 128 kbit/s |
| Container | `-movflags` | MP4 with `+faststart` (playback can start before the whole file has downloaded) |
| Output name | | `<name>_720p.mp4` |

The resize has no "never enlarge" condition for videos, so a video below 720p is scaled **up**. The safeguard below catches the case where that makes the file larger, but an upscaled file can still be smaller and be used. Use test videos of at least 720p.

### Safeguard: the optimised file must be smaller

For images and videos, if the converted file is **not smaller** than the original, the function copies the original instead and records `optimization_method: "original kept (optimised was not smaller): ..."`. Eco Mode therefore never downloads more data than Normal Mode.

### PDF and other types

| Type | What the function does | Effect of `optimisedMedia` |
|---|---|---|
| PDF | Copies the original **unchanged** to the optimised folder (no compression available in Cloud Functions) | None: the same file. `offlineCache` still applies |
| Audio and anything else | Nothing; marks the material `optimization_status: "unsupported"` | None: the app uses the original |

`optimisedMedia` is therefore only tested in the video and image scenarios.

## 3. What the function records in Firestore

Every processed material gets these fields, so the sizes do not have to be measured by hand:

| Field | Meaning |
|---|---|
| `eco_file_path` | Storage path of the file Eco Mode uses |
| `optimization_status` | `completed`, `failed` or `unsupported` |
| `optimization_method` | The exact settings used, e.g. `ffmpeg: H.264 max 1280x720, max 30 fps, CRF 28, preset veryfast, AAC 128k, faststart` |
| `original_size_bytes`, `eco_size_bytes` | File sizes |
| `size_reduction_percent` | Reduction, one decimal |
| `optimized_at` | When it was processed |
| `optimization_error` | Reason, if it failed or was unsupported |

**Materials processed by the older function** (before commit `99248c1`) have no `optimization_method`. They were made with different settings: frame rate forced to 30 fps, x264 preset `medium`, no mozjpeg, no EXIF rotation, no size safeguard, and PDFs got no optimised file. Do not mix the two in the experiment: re-upload those materials so the current function processes them again.

## 4. Size of every test file

Generate the table from Firebase, instead of copying sizes by hand:

```bash
# in the EcoLearn_Admin_CLI folder (needs serviceAccountKey.json)
node media_report.js
```

It writes `media_report.csv` and `media_report.md`, with the original size, the optimised size, the reduction and the method for every material. It warns about images or videos with no optimised file and about materials made by the older function. Paste `media_report.md` below and into the thesis appendix, and record the date you ran it.

For the thesis, also record the properties of each **original** test file (resolution, duration, frame rate and bitrate for videos; pixel size and format for images). For example: `ffprobe -v error -show_entries format=duration,bit_rate:stream=width,height,r_frame_rate -of csv=p=0 <file>`.

<!-- Paste media_report.md here -->

| Material | Type | Original (MB) | Optimised (MB) | Reduction | Method |
|---|---|---|---|---|---|
| *(run `node media_report.js`)* | | | | | |

## 5. What to write in the thesis

- The savings from `optimisedMedia` depend on these settings and on the original files. Report both, so readers can see that a large saving comes from, for example, converting a 1080p video to 720p at CRF 28.
- The `veryfast` preset was chosen for encoding speed. At the same CRF it gives somewhat larger files than slower presets, so the reported savings are conservative for this CRF. That trade-off happens once, on the server, and does not affect the phone.
- These settings lower the visual quality. The usability evaluation should check that videos and images are still good enough to learn from in Eco Mode.
