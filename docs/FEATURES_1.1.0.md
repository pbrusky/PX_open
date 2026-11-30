# What's new in 1.1.0

This guide describes the features in the `PX_Open_1.1.0` branch. For the full
change list, see [RELEASE_NOTES.md](../RELEASE_NOTES.md).

---

## Playback controls

While playing back a recording, the timeline status bar provides transport
controls:

| Control | Action |
|---------|--------|
| `−10s` / `+10s` | Skip ten seconds back or forward |
| `−1m` / `+1m` | Skip one minute back or forward |
| `❚❚` / `▶` | Pause or resume |
| `◀◀` | Reverse playback (stepping backward; toggles off again) |
| `1× / 2× / 4×` | Playback speed |

Speed and pause changes are applied in the decode worker, with pacing
re-anchored on each change. Returning to live resets pause, speed, and reverse
state.

> 📷 Screenshot: timeline status bar during playback with controls visible
> (add to `docs/images/`).

---

## Clip export with progress and ETA

Exporting a clip from the fullscreen timeline now shows a determinate progress
bar with a percentage and estimated time remaining.

- Progress is estimated from **Frigate's real recording segment sizes**, summed
  across overlapping merged segments — not a flat bitrate guess.
- If recording-size data is unavailable, the client falls back to the camera's
  reported bitrate (or 4096 kbps).
- When the server does not send `Content-Length`, the bar is marked `est.` and
  stops short of 100%. It only reaches `100%` / `Saved` when the download
  actually finishes.
- Status text shows transferred size, transfer rate, and time left; **Cancel**
  is available while exporting.

> 📷 Screenshot: export in progress with percentage bar and ETA
> (add to `docs/images/`).

---

## Hardware decoding

Each camera tries hardware decode paths in priority order before falling back
to software:

- **Windows:** D3D12VA → D3D11VA → DXVA2 → CUDA/NVDEC → QSV → Vulkan
- **Linux:** VAAPI → CUDA/NVDEC → Vulkan

New in this version: if a hardware frame cannot be transferred to CPU memory,
that camera is restarted in software and remembered across restarts. The
environment variable `PX_HWDEC=software` forces software decoding globally.

Hardware vs software and the exact device in use (`D3D12VA`, `VAAPI`, …) are
shown on tile badges, in the compact info panels, and in the Camera Status
popup, with separate **Grid** and **Fullscreen** columns. Codecs display
friendly names such as **H.265/HEVC**.

> 📷 Screenshot: Camera Status popup with HW/SW columns
> (add to `docs/images/`).

Known limit: 4256×1888 H.264 streams exceed the hardware decoder's width limit
on current GPUs and use software decoding unless the camera outputs H.265 or a
lower resolution.

---

## UI changes

- Camera Status popup under the sidebar server menu (caret button).
- Compact camera info panel from the **i** button in grid and fullscreen, with
  brighter outlined text.
- Larger menus, menu items, and camera/group/layout names.
- Sidebar rebalanced: more space for cameras, Layouts lower down.
- Non-working camera search field removed.

> 📷 Screenshot: grid view with camera tree and sidebar server menu
> (add to `docs/images/`).

---

## Server module

- ONVIF discovery is asynchronous: the server returns a job ID immediately,
  scans in a background thread, and the client polls progress. The HTTP server
  is threaded so other requests are not blocked.
- ONVIF jobs are cleaned up and scan errors are surfaced more clearly.
- Version reporting comes from the shared `client/version.txt`.

---

## Authentication (current state)

HTTP Basic credentials can be supplied when adding a server manually. See
[SETUP.md — Authentication](SETUP.md#5-authentication) for the exact steps and
limitations. Note that discovered servers do not yet pass credentials, and
Frigate's built-in auth covers the web UI only — use a reverse proxy if the API
must be protected.

---

## Logging

**Settings → Logging** has a master switch and per-category toggles for
hardware decoding, stream events, statistics, and server discovery. When
enabled, a log file is written to the application's user AppData folder,
rotating at 1 MB; the current size is shown in Settings. Buttons are provided
to open and clear the log.

> 📷 Screenshot: Settings → Logging tab (add to `docs/images/`).

---

## Dependencies and build

- FFmpeg **9.1** full shared build (`C:\ffmpeg2`); About shows the FFmpeg version.
- The HTTP user agent follows `version.txt` automatically.
- Qt **6.12.0 LTS** has been validated with VS2022 (`build-612`), while the
  shipped build for this cycle remains Qt 6.5.3. See [BUILDING.md](BUILDING.md).
