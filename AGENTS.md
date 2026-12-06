# Repository instructions

# RULES
- DO NOT modify, edit, delete, or rewrite this file (AGENTS.md).
- Before ANY tool call that writes or edits a file: output a PLAN and WAIT for explicit user OK.   

## Cross-platform: Windows AND Linux

Every code change in this repository must work on **both Windows and Linux**.
The client ships for both, and the Python server module runs on whichever host runs Frigate.

Rules:

- Never hardcode `C:\...` or `/...` paths in shared code. Derive paths from
  `config.json` / `config.py` or use `pathlib` / `QStandardPaths`.
- Use `pathlib` / `os.path.join` rather than string concatenation with separators.
- Only branch on `os.name` / `sys.platform` / Qt platform macros when behavior
  genuinely differs; keep those branches small and handle both cases explicitly.
- Docker CLI discovery must work through `PATH` on Linux and the known Windows
  install locations on Windows.
- C++/QML code must not depend on Windows-only APIs.
- When adding anything path-related, check both layouts:
  `C:\frigate\config\config.yml` + `C:\frigate\go2rtc.yaml` (Windows) and
  `/config/config.yml` + `/config/go2rtc.yaml` (Linux).
- Do not assume a Windows drive-relative path (e.g. `\var\lib\...`) exists on Linux.

This applies to `client/` (C++/QML) and `server_module/Frigate/` (Python).

## Workflow

- Always ask the user before making major code changes. Describe what you plan
  to change and wait for confirmation. Small, clearly-scoped fixes and edits the
  user explicitly requested do not need a separate confirmation.
- This is to be like NX Witeness