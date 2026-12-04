# What's new in PX Open 1.1.0

## Playback transport

The fullscreen timeline status bar now has transport controls during playback:

- `−10s`, `+10s`, `−1m`, `+1m` — jump by time
- Pause / Play (`❚❚` / `▶`)
- Speed: `1×`, `2×`, `4×`
- `◀◀` — stepped reverse playback: repeated backward seeks at the selected speed. The last recorded frame stays visible while each seek loads.

Speed and pause state reset when returning to live.

## Export progress

Clip export uses Frigate's own recording segment sizes (`segment_size`) to estimate the download. The status bar shows a determinate percentage directly on the progress bar, plus size, rate, and ETA. If segment sizes are unavailable, a bitrate-based fallback is used and the estimate is marked `est.`. 100% means the file actually finished.

## Hardware decoding

- Cascade of HW decoder paths, first working one wins (Windows: D3D12VA → D3D11VA → DXVA2 → CUDA → QSV → Vulkan; Linux: VAAPI → CUDA → Vulkan).
- Explicit HW/SW state from the decoder; the tile badge, info panel, and Camera Status popup reflect what actually decoded.
- Self-healing: if a hardware frame can't be transferred to CPU memory, that camera restarts in software and is remembered across restarts.
- `PX_HWDEC=software` forces software globally.
- Known limit: 4256×1888 H.264 is too wide for the hardware decoder; H.265 at that resolution works.

## Camera Status

Right-click the server name (or use the caret) → **Camera Status** opens a panel listing cameras, online/offline state, and the decode device for both Grid and Fullscreen streams.

## Logging

Settings → Logging has a master switch and categories: Hardware decoding, Stream events, Statistics, Server discovery. The log file rotates at 1 MB, shows its size, and can be opened or cleared from Settings. Startup console output is now just `PX Open starting...`.

## UI and camera list

- The compact camera info panel (`i` button) is shared by grid and fullscreen, with brighter outlined text.
- Menus are larger; the server menu opens from a caret; camera, group, and layout names are bigger.
- Removed the non-working camera search field and rebalanced the sidebar so cameras get more room.
- Codec names show friendly labels such as **H.265/HEVC**.

## Server module and platform

- Asynchronous ONVIF discovery with job IDs and progress polling; HTTP server is threaded.
- Version reporting comes from `client/version.txt`.
- HTTP Basic auth support for server/proxy challenges; credentials are in-memory only.
- Ships with **Qt 6.12.1 LTS** and **FFmpeg 9.1** on both Windows and Linux.
- About shows the client, Qt, and FFmpeg versions.

See [RELEASE_NOTES.md](../RELEASE_NOTES.md) for the full list and [SETUP.md](SETUP.md) for configuration.
