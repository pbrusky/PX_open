# Setup guide

PX Open has two parts:

| Part | Runs on | Role |
|------|---------|------|
| **PX Open Client** | Your Windows or Linux PC | Live view, grid, fullscreen, timeline, playback, config editor |
| **Frigate Server Module** | The LAN host running Frigate (or a host that can reach Frigate's API, Docker, and config files) | Discovery, add/remove cameras, config editing, ONVIF |

Both parts must be able to reach each other over the LAN.

---

## 1. Network requirements

| Service | Default port | Notes |
|---------|--------------|-------|
| Frigate API | 5000 | Typical Docker compose mapping; used by the client for cameras, events, recordings |
| go2rtc RTSP | 8554 | Live streams used by the client |
| Server module HTTP | 8001 | Configurable in `config.json` |
| Server module HTTPS | 8002 | Optional; self-signed certificate generated on first run |
| Client discovery | UDP 3666 | Client listens; server module broadcasts |

Allow TCP 8001/8002 and UDP 3666 through the server host firewall. Auto-discovery
requires both machines on the same LAN/subnet; across VLANs or NAT, use manual
server entry. WSL NAT commonly blocks broadcast traffic — test on real Windows
or Linux, or enter the server IP manually.

---

## 2. Install the Server Module

The module runs next to Frigate and go2rtc. It does not need a copy of the
client, but it must be able to reach Docker, Frigate's API, and the Frigate /
go2rtc config files.

### Windows

1. Install Python 3.10+ and make sure it is on `PATH`.
2. Install Docker Desktop if Frigate/go2rtc run in Docker.
3. In the server module folder, install dependencies:

   ```bat
   cd path\to\PX_open\server_module\Frigate
   pip install pyyaml psutil requests cryptography
   ```

4. On first run the module creates `config.json`. Review these keys:

   | Key | Purpose |
   |-----|---------|
   | `http_port` / `https_port` | Module API port (default 8001 / 8002) |
   | `system_name` | Name shown in client discovery |
   | `frigate_container_name` | Docker container name for Frigate |
   | `go2rtc_container_name` | Docker container name for go2rtc |
   | `frigate_config_path` | Path to Frigate `config.yml` |
   | `go2rtc_config_path` | Path to go2rtc config |
   | `frigate_media_path` / `frigate_cache_path` | Media and cache paths |

   `config.example.json` in the same folder is a useful reference. Ports can
   also be overridden with the `HTTP_PORT` and `HTTPS_PORT` environment variables.

5. Start the module:

   ```bat
   python frigate_server.py
   ```

   You should see discovery broadcasts and `http://<LAN-IP>:8001`.

A self-signed `cert.pem` / `key.pem` pair is generated next to the script on
first run for HTTPS. These files are not part of the repository. A packaged
`PX_Frigate_Server*.exe` can be used instead of the `.py` file — put
`config.json` beside the executable.

### Linux

```bash
sudo apt update
sudo apt install -y python3 python3-pip python3-venv python3-yaml python3-psutil python3-requests
# if Frigate runs in Docker:
sudo apt install -y docker.io

cd /path/to/PX_open/server_module/Frigate
python3 -m venv .venv
source .venv/bin/activate
pip install pyyaml psutil requests cryptography
python3 frigate_server.py
```

Verify the generated `config.json` uses paths that exist on this host and that
the Docker container names match `docker ps`. Open
`http://<server-lan-ip>:8001/` from another machine to confirm the module is
reachable.

---

## 3. Install the Client

### Windows — release build (recommended)

1. Download the Windows build from the
   [releases page](https://github.com/pbrusky/PX_open/releases).
2. Unzip if needed and run `px_open.exe`.
3. Select a discovered system or add one manually (see below).

A normal release package includes the required Qt runtimes.

### Windows — build from source

Requires Visual Studio with C++, CMake, Qt 6.5.3 (or 6.12 for the newer
workflow), and FFmpeg. See [BUILDING.md](BUILDING.md).

### Linux — .deb package (recommended)

```bash
sudo dpkg -i px-open_*.deb
sudo apt-get install -f -y
```

Start from the PX Open menu or `/opt/px-open/bin/px-open`. Remove with
`sudo apt remove px-open`. If the window is black on a weak GPU:

```bash
QT_QUICK_BACKEND=software /opt/px-open/bin/px-open
```

To check missing libraries:

```bash
LD_LIBRARY_PATH=/opt/px-open/lib ldd /opt/px-open/bin/px_open | grep "not found"
```

---

## 4. Connect to a server

### Discovered server

Start the Server Module, then start the client. The system should appear in the
startup list with the `system_name` from the module's `config.json`. Click it to
connect.

> 📷 Screenshot: startup page with a discovered server (add to `docs/images/`).

### Manual server entry

Use **Manual Add Server** when discovery is unavailable (different subnet, WSL,
firewall, or a server without broadcasts). Enter:

- **Address** — LAN IP or hostname of the Frigate host
- **Module port** — the module's `http_port`, normally **8001**. The client's
  manual dialog currently pre-fills `7001`; change it to match your
  `config.json`.
- **Username / Password (optional)** — see [Authentication](#5-authentication)

> 📷 Screenshot: manual add server dialog with address, port, and credentials
> fields (add to `docs/images/`).

The client derives the Frigate API URL from the address using port 5000 and the
module URL from the address and port you enter.

---

## 5. Authentication

The client can send HTTP Basic credentials to the server module. Enter them in
the **Manual Add Server** dialog; they are applied to camera, timeline,
playback, ONVIF, and clip-export requests.

Important limitations in 1.1.0:

- Credentials are kept in memory for the session and cleared on disconnect;
  they are not stored on disk.
- Clicking a **discovered** server connects without credentials. Use manual
  entry if the endpoint requires authentication.
- Frigate's built-in authentication protects its web UI; API access remains
  open unless you put a reverse proxy with auth in front of it.
- Camera RTSP usernames/passwords in **Add Camera** / **Edit Camera** are
  separate from the HTTP login and are embedded in the stream URL.

> 📷 Screenshot: manual server dialog showing optional username/password
> (add to `docs/images/`).

---

## 6. First-run checklist

1. Start Frigate (and go2rtc if separate).
2. Start the Server Module on the Frigate host; confirm `http://<IP>:8001/` loads.
3. Start the client and select or add the server.
4. Confirm the camera list populates from the sidebar.
5. Open a camera in grid and fullscreen; check live streams.
6. Open the timeline, play back a recording, and try exporting a clip.
7. If needed, enable **Settings → Logging** for diagnostics.

See [FEATURES_1.1.0.md](FEATURES_1.1.0.md) for the new controls and
[TROUBLESHOOTING.md](TROUBLESHOOTING.md) if something does not work.
