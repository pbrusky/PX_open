# PX Open documentation

User and developer documentation for PX Open, a desktop client for Frigate NVR
plus the Frigate Server Module that runs on the Frigate host.

| Guide | Contents |
|-------|----------|
| [Setup guide](SETUP.md) | Install the server module and client on Windows/Linux, connect, and verify. |
| [What's new in 1.1.0](FEATURES_1.1.0.md) | Playback controls, export progress/ETA, hardware decoding, UI, auth, server module. |
| [Troubleshooting & FAQ](TROUBLESHOOTING.md) | Discovery, auth, export, playback, hardware decoding, Linux, and build problems. |
| [Building from source](BUILDING.md) | Windows (Qt 6.5.3 and 6.12), Linux, packaging, and server module executables. |

Project overview, requirements, and quick links to releases are in the
[repository README](../README.md). Release history is in
[RELEASE_NOTES.md](../RELEASE_NOTES.md).

## Documentation status

- Written against branch `PX_Open_1.1.0` (client `version.txt` = `1.1.0`).
- Screenshots are marked with `> 📷 Screenshot:` placeholders; they still need
  to be captured from the running app and saved under `docs/images/`.
- The authentication section describes the HTTP Basic support currently in
  this branch. Per-server credential storage and credential prompts are still
  planned work (see `C:\PX\TASK_LIST.md`).
