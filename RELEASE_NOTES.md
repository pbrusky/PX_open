# PX Open Client — Release Notes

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
- The released build still targets Qt 6.5.3; Qt 6.12 is the tested migration target. A WebEngine extension for 6.12.1 was not available at release time.

### Upgrading from 1.0.8
- Replace both the client and server module.
- After first launch, enable **Settings → Logging** if you want diagnostics.
- No configuration migration is required.

Full commit history for this release: `git log v1.0.8..v1.0.9`.
