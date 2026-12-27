# PX Open Client — Release Notes

## 1.1.1 (in development)

### Highlights

**Playback controls**
- Transport controls in the timeline status bar during playback: `−10s`, `−1s`, Pause/Play, and speed `1× / 2× / 4× / 8× / 16×`. Forward-skip and reverse buttons were dropped.
- Playback speed and pause are applied in the decode worker with pacing re-anchored on changes. The state is kept at the playback-session level and reapplied to each new worker, so it survives clip/hour rollovers. Seeking resets it to unpaused at `1×`.
- The playhead now advances from real frame presentation instead of a free-running timer. It freezes during buffering gaps and clip transitions and resumes with the video, keeping the timeline position in sync with the recorded frames.
- Fixed the timeline reveal loop: collapsed height now updates on `collapsed` changes, and the bottom hover strip stays active while expanded.

**Export**
- Export progress now uses Frigate's real recording segment sizes (summed across merged segments) instead of a bitrate guess.
- Determinate percentage bar with percentage text and ETA; `100%` only when the download actually finishes.
- Added a bitrate fallback when recording-size data is unavailable.

**Hardware decoding & reliability**
- Self-healing fallback: when a hardware frame cannot be transferred to CPU memory, that camera is restarted in software and remembered across restarts (`PX_HWDEC=software` forces software globally).
- Split grid/fullscreen stats caches, explicit HW/SW state, queue lifetime guards (`QPointer`, retirement tied to worker-thread finish), and late-callback checks.
- Discovery log deduplication and graceful-shutdown warning before terminating stuck decode threads.

**Dependencies & build**
- FFmpeg **9.1** full shared build (`C:\ffmpeg2`); About now shows the FFmpeg version and the HTTP user agent follows `version.txt` automatically.
- Qt **6.12.1 LTS** is the 1.1.1 shipping target on Windows (`msvc2022_64`) and Linux (`gcc_64`), with FFmpeg 9.1. Source fixes: guarded `windows.h` include and renamed Sidebar `palette` property.
- Removed unused Qt/source directories, D3D texture path, duplicate discovery code, old playback worker, and unused renderer files.

**UI**
- All dialogs now open as standalone windows with title bars: About, Settings, Camera Health, Configuration (Frigate config / go2rtc / Users), Add/Edit Camera, ONVIF Discovery, Keyboard Shortcuts, Remove Camera, and the Frigate restarting notice.
- The Configuration window gained a Users tab: list, add, and delete Frigate users via `/api/users` (internal unauthenticated port only).
- Saved layouts moved into the camera tree as a collapsible Layouts node (load, overwrite, delete, save-as); the separate sidebar layout list was removed.
- Camera snapshots: grid tiles briefly start the camera's main stream to save a JPG; fullscreen saves the visible main stream or the current playback frame.
- Event panel **Object type** filter is now multi-select checkboxes (all labels selected by default) populated from Frigate's `/api/labels` and loaded events. Event loading paginates Frigate's API and separates caches by time window, so long ranges are not truncated or overwritten by shorter polls.
- Optional event notifications with label/score filters and click-to-jump into the fullscreen timeline; label choices come from Frigate's `/api/labels` in both the event list and Settings.
- The compact camera info panel opens at the lower-left of the view with a 140 px box and nearly solid black background; the calendar week starts on Sunday.
- Removed the non-working camera search; rebalanced the sidebar so cameras get more room.
- Bigger menus and caret-driven server menu.
- Codec names display **H.265/HEVC** instead of `hevc`.

**Server module**
- UTF-8 stdio on startup prevents `UnicodeEncodeError` when output is redirected on a cp1252 console.
- Camera adds now generate a valid Frigate config (including `mqtt: enabled: false`) without discarding existing top-level keys.
- go2rtc path detection discovers the Frigate folder case-insensitively in the home directory, auto-repairs missing/invalid paths into `config.json`, and warns when the configured path is a directory.
- Asynchronous ONVIF discovery with job IDs, progress polling, and a threaded HTTP server.
- Version reporting driven by `client/version.txt`.
- HTTP Basic auth support added for server login; credentials are cleared on disconnect. Frigate's built-in auth currently protects the web UI only, so API access remains open unless a reverse proxy is configured.

### Upgrading from 1.0.9
- Replace the client and server module; deployment scripts use `C:\ffmpeg2` and Qt `6.12.1/msvc2022_64` (Windows) or `~/Qt/6.12.1/gcc_64` (Linux).
- No configuration migration is required.

---

## 1.0.9 (2026-11-29)

### Highlights

**Hardware decoding**
- Every camera now tries all available hardware decode paths in priority order before falling back to software:
  - Windows: D3D12VA → D3D11VA → DXVA2 → CUDA/NVDEC → QSV → Vulkan
  - Linux: VAAPI → CUDA/NVDEC → Vulkan
- Added an explicit hardware/software state from the decoder instead of parsing the codec string.
- Hardware vs software is shown per camera on the tile badge, in the compact camera info panel, and in the Camera Status popup.
- The exact device in use (`D3D12VA`, `D3D11VA`, etc.) is shown in the info panels and Camera Status popup, with separate **Grid** and **Fullscreen** columns.
- Codec names display friendly labels such as **H.265/HEVC** instead of only `hevc`.
- Known limit: 4256×1888 H.264 streams exceed the hardware decoder's width limit on the current GPUs. Those streams use software decoding unless the camera outputs H.265 or a lower resolution.

**Troubleshooting log**
- New **Settings → Logging** tab with a master switch and per-category toggles:
  - Hardware decoding, Stream events, Statistics, Server discovery
- Log file is written only when enabled, rotates at 1 MB, and shows its current size in Settings.
- Added **Open log file** and **Clear log** buttons.
- Default log location is shown in Settings (under the application's user AppData folder).

**UI and camera list**
- Added a **Camera Status** popup under the sidebar server menu, opened by a new caret button.
- Camera info is now a compact panel opened by the top-right **i** button in both grid and fullscreen, with brighter, outlined text for readability.
- Larger menus and menu items; larger camera, group, and layout names.
- Rebalanced the sidebar so cameras get more space and Layouts sit lower.
- Removed the non-working camera search field.
- New NX-style look, camera tree with favorites/groups, and improved icons.

**Timeline and playback**
- Continuous playback, per-camera background timeline files, day/calendar navigation fixes, and better clip prefetching/loading indicators.
- Motion and event ticks are shared between the camera grid and fullscreen timeline.

**Server module**
- Version reporting now comes from the shared `client/version.txt` and reports **1.0.9** in discovery and About.
- ONVIF discovery is asynchronous: the server returns a job ID immediately, scans in a background thread, and the client polls progress. The HTTP server is now threaded so other requests are not blocked.
- Added ONVIF job cleanup and clearer surfacing of scan errors.
- Improved detection of local Docker config and full Frigate version reporting.

**Reliability and cleanup**
- Queue lifetime guards: `QPointer` in the video item, queue retirement tied to worker-thread completion, and fullscreen session checks to ignore late callbacks.
- Split grid/fullscreen stats caches so entering fullscreen no longer changes grid status.
- Discovery log entries are deduplicated; shutdown warns before terminating stuck decode threads.
- Removed the unused D3D texture path, duplicate discovery code, old playback worker, unused renderer files, and other dead code.
- Removed the old forced-software Qt rendering workaround for AMD GPUs.

**Qt 6.12 readiness**
- Added a separate `build-612` configuration for Qt **6.12.0 LTS** with MSVC 2022 and WebEngine 6.140.0.
- Source fixes for Qt 6.12: restored the guarded `windows.h` include and renamed the Sidebar `palette` property to avoid a QML override warning.
- Qt 6.12.1 is the shipping target; the WebEngine extension and its WebChannel/Positioning/TaskTree dependencies are required in the kit.

### Upgrading from 1.0.8
- Replace both the client and server module.
- After first launch, enable **Settings → Logging** if you want diagnostics.
- No configuration migration is required.

Full commit history for this release: `git log v1.0.8..v1.0.9`.
