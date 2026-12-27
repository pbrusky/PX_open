# PX Open documentation

PX Open 1.1.1 desktop client for Frigate. The documentation is split into four short guides:

- [Setup](SETUP.md) — install the client and server module, connect to Frigate, configure streams and credentials.
- [What's new in 1.1.1](FEATURES_1.1.1.md) — playback controls, export progress, hardware decoding, logging, and UI changes.
- [Troubleshooting & FAQ](TROUBLESHOOTING.md) — common problems: discovery, auth, streams, hardware decode, timeline/export, Linux packages.
- [Building from source](BUILDING.md) — Windows (Qt 6.12.1 / MSVC 2022) and Linux (Qt 6.12.1 / GCC), FFmpeg 9.1, and packaging.

Release notes are in the repository root: [RELEASE_NOTES.md](../RELEASE_NOTES.md).

Quick version summary for 1.1.1:
- Client version: `1.1.1` (`client/version.txt`)
- Qt: **6.12.1 LTS** (MSVC 2022 on Windows, GCC on Linux)
- FFmpeg: **9.1** shared build
- Server module: Python, packaged with PyInstaller, reports the client version
