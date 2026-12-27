# What's new in PX Open 1.1.1

## Playback transport

The fullscreen timeline status bar has transport controls during playback:

- `−10s`, `−1s` — jump backward by time
- Pause / Play (`❚❚` / `▶`)
- Speed: `1×`, `2×`, `4×`, `8×`, `16×`

There are no forward-skip or reverse buttons: recorded playback only steps
backward, and returning to live is handled by **L** or the fullscreen top bar.
Seeking resets the transport to unpaused at `1×`. Pause and speed are stored at
the playback-session level, so they survive clip/hour rollovers instead of
reverting when a new decode worker starts.

The playhead is driven by real frame presentation rather than a free-running
clock. It advances by elapsed frame time at the selected speed, holds still
during buffering gaps or clip transitions, and resumes with the video — so the
timeline position stays in sync with what is on screen.

## Export progress

Clip export uses Frigate's own recording segment sizes (`segment_size`) to estimate the download. The status bar shows a determinate percentage directly on the progress bar, plus size, rate, and ETA. If segment sizes are unavailable, a bitrate-based fallback is used and the estimate is marked `est.`. 100% means the file actually finished.

## Hardware decoding

- Cascade of HW decoder paths, first working one wins (Windows: D3D12VA → D3D11VA → DXVA2 → CUDA → QSV → Vulkan; Linux: VAAPI → CUDA → Vulkan).
- Explicit HW/SW state from the decoder; the tile badge, info panel, and Camera Health window reflect what actually decoded.
- Self-healing: if a hardware frame can't be transferred to CPU memory, that camera restarts in software and is remembered across restarts.
- `PX_HWDEC=software` forces software globally.
- Known limit: 4256×1888 H.264 is too wide for the hardware decoder; H.265 at that resolution works.

## Camera Health

Right-click the server name (or use the caret) → **Camera Health** opens a window listing cameras with grid/fullscreen FPS, bitrate, decode device, last-frame age, and status (OK, Stalled, No stream, or Offline). It refreshes every 2 seconds.

## Configuration window and users

**Settings → Edit Frigate Config**, **Edit go2rtc Config**, and the new
**Users** item in the server menu open the same Configuration window with three
tabs: **Frigate config**, **go2rtc config**, and **Users**. The config tabs keep
the existing editor, validation, reload, save, and save-and-restart actions.

The Users tab lists Frigate usernames and roles, with Add User (username,
password of at least 12 characters, role `viewer` or `admin`) and Delete for
non-admin accounts. It calls Frigate's `/api/users` endpoints with the CSRF
header and works against the unauthenticated internal port (5000). If the
client is connected to an auth-enabled port (8971), Frigate will refuse these
requests and the status line reports the error — a JWT login flow is not
implemented.

## Camera snapshots

Each camera tile has a camera button in its top-right hover controls. Clicking
it briefly starts that camera's main stream, waits for the first frame, and
opens a Save dialog for a JPG (`<camera>_<timestamp>.jpg`). The main stream is
stopped again after the snapshot, so the grid continues using its usual sub
stream. A short status message on the tile shows success or failure.

In fullscreen, the top bar has the same camera button. It saves the visible
main stream while live, or the current recorded frame during playback, and
shows "Saved" / "Save failed" in the top bar.

## Event panel object type filters

The **Object type** filter in the event panel is now a wrapping list of
checkboxes populated from Frigate's `/api/labels` and labels found in loaded
events. All labels are selected by default (including labels discovered later);
uncheck individual labels to hide those events, or click **All** to select
everything again. Confidence and time-range chips remain unchanged.

## Event notifications

When enabled in Settings → General, PX Open polls Frigate for new events every
30 seconds and shows a small frameless window in the bottom-right corner of the
desktop. Each notification displays the camera, detected label, confidence, and
time for about 6 seconds; multiple events are queued. Clicking a notification
jumps fullscreen to that camera at the event timestamp, and × dismisses it.
Label choices come from Frigate's `/api/labels`, merged with labels found in
loaded events; the notification filter is an editable dropdown, so custom
labels still work. Notifications can also be filtered by minimum confidence score. Only
events newer than startup are shown, and each event ID is shown once.

## Standalone dialog windows

All dialogs now open as separate desktop windows with a normal title bar,
instead of dimming overlays inside the main window: **About**, **Settings**,
**Camera Health**, **Add Camera**, **Edit Camera**, **Config Editor**,
**ONVIF Discovery**, **Keyboard Shortcuts**, **Remove Camera**, and the
**Frigate restarting** notice. Each can be closed with its Close button or the
title-bar X. The ONVIF Discovery window is launched from Add/Edit Camera and
still fills the camera fields in the parent window.

## Logging

Settings → Logging has a master switch and categories: Hardware decoding, Stream events, Statistics, Server discovery. The log file rotates at 1 MB, shows its size, and can be opened or cleared from Settings. Startup console output is now just `PX Open starting...`.

## UI and camera list

- The compact camera info panel (`i` button) is shared by grid and fullscreen: it opens at the lower-left of the view (above the timeline in fullscreen), uses a nearly solid black background, and shows label/value rows in a 140 px box.
- Saved layouts now live inside the camera tree as a collapsible **Layouts** node, with left-click to load and right-click for Load / Overwrite / Delete. `+ layout` in the tree header opens Save layout as…
- The timeline calendar week starts on Sunday.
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
