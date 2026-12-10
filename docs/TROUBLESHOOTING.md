# Troubleshooting & FAQ

## Dialogs

**I clicked a menu item but no dialog appeared.**

Dialogs open as separate desktop windows, not as overlays in the main window.
Check behind the main window, on the taskbar, or on another monitor. Each
window has its own title bar and Close button; the title-bar X works too.

---

## Users tab

**User list or add/delete fails with 403 or an error message.**

User management calls Frigate's `/api/users` endpoint without a JWT login. It
works on Frigate's internal unauthenticated port (usually 5000). If PX Open is
connected to the authenticated port (8971) with auth enabled, Frigate requires
an admin token and will refuse the request. Connect via port 5000 on a trusted
LAN, or manage users in Frigate's own UI. The built-in `admin` user cannot be
deleted from the Users tab.

---

## Event notifications

**No notification popups appear.**

- Notifications are off by default — enable **Settings → General → Event notifications**.
- Check the label filter and minimum score; both must match for a popup to show.
- Only events received after the client starts are shown, and each event ID appears once.
- Popups are frameless windows at the bottom-right of the desktop; check that corner, and that another always-on-top window isn't covering them.

---

## Discovery

**No servers appear in the discovery list.**

- Is the Server Module running? Open `http://<server-IP>:8001/` from the client PC.
- Are both machines on the same LAN/subnet? UDP broadcasts do not cross routers.
- Check the server firewall: allow UDP 3666 and TCP 8001/8002.
- WSL NAT usually blocks broadcasts — use manual server entry or test on real
  Windows/Linux.
- If discovery works but the name is generic, check `system_name` in the
  module's `config.json`.

**Discovered server connects but requests fail with 401.**

Clicking a discovered server currently connects without credentials. Add the
server manually and enter the username/password in the manual dialog.

---

## Connecting and authentication

**Where do I enter credentials?**

In **Manual Add Server** → Username / Password (optional). They are used for
HTTP Basic auth on camera, timeline, playback, ONVIF, and export requests.

**Are credentials saved?**

No. They are kept in memory for the session and cleared on disconnect.

**Does Frigate's own login protect the API?**

Frigate's built-in authentication protects its web UI; API access remains open
unless you place an authenticated reverse proxy in front of it. To require a
login for the API, configure that proxy and enter its credentials in the
client.

**Camera streams still ask for credentials.**

RTSP credentials are separate from the HTTP login. Set them in **Add Camera**
or **Edit Camera** (username/password fields), which embed them in the stream
URL. ONVIF discovery also has its own optional username/password fields.

**Manual connection fails immediately.**

The client pre-fills module port `7001`, but the server module defaults to
`8001`. Enter the value of `http_port` from the module's `config.json`.

---

## Video and streams

**Live view is black or empty.**

- Check that go2rtc is running and the camera stream URL is valid.
- On weak GPUs: `QT_QUICK_BACKEND=software /opt/px-open/bin/px-open` (Linux).
- Check hardware-decoding behavior below.

**A camera keeps switching to software decoding.**

Since 1.1.0, a camera that fails a hardware frame transfer is restarted in
software and remembered across restarts. To force software everywhere, launch
with `PX_HWDEC=software`.

**H.264 4256×1888 uses software decoding.**

That width exceeds current hardware decoders' limits. Use H.265 or a lower
resolution if hardware decoding is required.

**"RTSP Test Failed: Invalid username or password"**

The username/password in the camera editor are wrong, or the camera requires a
different auth method. FFmpeg must be installed and on `PATH` for this feature.

---

## Timeline, playback, and export

**Playback controls are missing.**

Hover over the expanded timeline to reveal the status bar. It provides
backward-skip (`−10s`, `−1s`), pause/play, and speed buttons (`1×`–`16×`).
Returning to live is done with **L** or the fullscreen top bar.

**The video briefly pauses during playback.**

Long recordings are played as hourly clips. While the next clip is downloaded
and prepared, the video holds on its last frame for a few seconds. The playhead
also holds during that gap, so it resumes at the same position as the video
rather than running ahead of it. Speed and pause settings carry over to the new
clip.

**The playhead does not move.**

The playhead advances only while recorded frames are being presented. If the
video is stalled, paused, or still loading, the playhead stays put by design.

**Export shows `est.` and never reaches 100%.**

That is expected when the server sends no `Content-Length`. The estimate bar
caps short of 100% until the download finishes, at which point it shows
`Saved`. The estimate uses real recording segment sizes when available,
otherwise the camera bitrate.

**Export is slow or fails.**

Check the transfer rate shown in the status text and the server's access to the
recording segments. Confirm the selected time range contains recordings. Use
**Cancel** to abort and retry.

---

## Server module

**Add/remove camera fails.**

The module must reach Docker and have the correct Frigate and go2rtc config
paths and container names. Check the module console and `config.json`.

**HTTPS does not start.**

Install `cryptography` (`pip install cryptography`). The module generates a
self-signed `cert.pem` / `key.pem` on first run; browsers will warn about the
certificate.

**ONVIF scan shows no devices.**

Check `scan_subnet` in `config.json`, the ONVIF username/password, and that the
camera supports ONVIF. The scan runs in the background; progress is polled by
the client.

---

## Linux package

**`.deb` dependency errors.**

```bash
sudo dpkg -i px-open_*.deb
sudo apt-get install -f -y
```

**Missing `.so` libraries.**

Most libraries ship inside the `.deb`. Check with:

```bash
LD_LIBRARY_PATH=/opt/px-open/lib ldd /opt/px-open/bin/px_open | grep "not found"
```

---

## Build and version

**About shows "unknown" version.**

Place `version.txt` next to the executable (it should contain `1.1.1`). The
server module reads the same file for discovery and About reporting.

**Installer output has the wrong version.**

`px_open_installer.iss` has a `MyAppVersion` define used for `AppVersion` and
the output filename. Keep it in sync with `client/version.txt`.

**Linux source build fails on Qt 6.5.3.**

See the source-workaround notes in [BUILDING.md](BUILDING.md); the release
build scripts currently patch two lines with `sed` after cloning.
