# Setup

## 1. Install the client

**Windows:** run `PX_Open_Installer_1.1.1.exe`. The installer includes Qt 6.12.1 runtime, FFmpeg 9.1 DLLs, and `ffmpeg.exe`.

**Linux:** install the `.deb`:
```bash
sudo dpkg -i px-open_1.1.1_amd64.deb
sudo apt-get install -f -y
/opt/px-open/bin/px-open
```
The package bundles Qt 6.12.x and FFmpeg 9.1 libraries.

## 2. Start the server module

The Frigate integration module runs alongside Frigate/go2rtc and provides camera config, ONVIF, and export APIs on port **8001**.

**Windows:**
```cmd
cd C:\frigate
python -m PyInstaller --onefile --clean --name PX_Frigate_Server_1.1.1 frigate_server.py
set PX_OPEN_VERSION=1.1.1
dist\PX_Frigate_Server_1.1.1.exe
```

**Linux:**
```bash
cd ~/Frigate
python3 -m PyInstaller --onefile --clean --name PX_Frigate_Server_1.1.1 frigate_server.py
export PX_OPEN_VERSION=1.1.1
./dist/PX_Frigate_Server_1.1.1
```
Required Python packages: `psutil`, `PyYAML`, `pyinstaller`, `cryptography` (optional HTTPS), and `requests` (ONVIF scanning). The module reads/writes `config.json` beside the executable; keep the binary and config together.

If Frigate's API is on a non-default port, the module auto-detects `http://127.0.0.1:5000` and `https://127.0.0.1:8971`. Set `FRIGATE_API_BASE` explicitly if needed, plus `FRIGATE_API_USER` / `FRIGATE_API_PASSWORD` when the API requires login.

## 3. Configure go2rtc streams

PX Open plays go2rtc restreams:
```
rtsp://<server-ip>:8554/<camera-name>
rtsp://<server-ip>:8554/<camera-name>_main
```
Add streams in `go2rtc.yaml` (path configured by `go2rtc_config_path` in the module's `config.json`). The Add Camera dialog can also write them through the module API.

## 4. Connect the client

- **Discovery:** pick the server card. This connects without credentials.
- **Manual:** Add Manual Server → enter IP, module port (default **8001**), Frigate API port (often **5000** internally, or **8971** for authenticated HTTPS), check **Use HTTPS for Frigate API** when appropriate, and enter username/password.

The manual server dialog also has Test Main / Test Sub buttons; they run the local `ffmpeg` CLI. The installers bundle it. For source builds set `PX_FFMPEG=/path/to/ffmpeg` or put `ffmpeg` beside the app.

## 5. Authentication notes

- Port **5000** is Frigate's internal unauthenticated API. Credentials are not needed and are not sent.
- Port **8971** is the authenticated UI/API and uses JWT/Bearer tokens from `POST /api/login`, not HTTP Basic. Basic auth support in PX Open applies to reverse proxies that challenge with `401`.
- Discovered servers do not store credentials; use manual entry when you need them.

## 6. Hardware decoding

HW decode is attempted automatically per camera: D3D12VA → D3D11VA → DXVA2 → CUDA → QSV → Vulkan (Windows), VAAPI → CUDA → Vulkan (Linux), then software. Each tile shows a HW/SW badge; the Camera Health window shows the exact device.

If hardware frames cannot be copied to CPU memory, that camera automatically retries in software and is remembered across restarts. Set `PX_HWDEC=software` to force software decoding globally.

Known limit: 4256×1888 H.264 streams exceed the decoder width limit and fall back to software. H.265 works at that resolution.
