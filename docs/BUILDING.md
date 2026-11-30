# Building from source

Prerequisites depend on the target. Version for this branch is `1.1.0`.
The shipped client build remains Qt 6.5.3; Qt 6.12.0 LTS has been validated as
the migration target.

---

## Windows — Qt 6.5.3 (shipped build)

Tools: Visual Studio with C++ (VS2019 Build Tools or newer), CMake, Ninja or
Visual Studio generator, Qt 6.5.3 (`msvc2019_64`), and FFmpeg.

From a Visual Studio developer prompt (or after `vcvars64.bat` / `vcvarsall.bat x64`):

```bat
set PATH=C:\Qt\6.5.3\msvc2019_64\bin;%PATH%

cd C:\PX\px_open
rmdir /s /q build
cmake -S . -B build -G "Visual Studio 16 2019" -A x64 ^
  -DCMAKE_PREFIX_PATH=C:/Qt/6.5.3/msvc2019_64 ^
  -DFFMPEG_ROOT=C:/ffmpeg2
cmake --build build --config Debug
```

Run the debug binary: `C:\PX\px_open\build\client\Debug\px_open.exe`.

Release build and deployment:

```bat
cmake --build build --config Release
"C:\Qt\6.5.3\msvc2019_64\bin\windeployqt.exe" --release ^
  --qmldir C:\PX\px_open\client\resources\qml ^
  C:\PX\px_open\build\client\Release\px_open.exe
```

Copy `version.txt` next to the executable so About shows the version.

---

## Windows — Qt 6.12.0 LTS (migration target)

Use the VS2022 toolchain and Qt 6.12 (`msvc2022_64`). A separate build folder,
`build-612`, is used so it does not disturb the 6.5.3 build.

```bat
call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
call C:\Qt\6.12.0\msvc2022_64\bin\qtenv2.bat

cd C:\PX\px_open
rmdir /s /q build
cmake -S . -B build -G "Visual Studio 17 2022" -A x64 ^
  -DCMAKE_PREFIX_PATH=C:/Qt/6.12.0/msvc2022_64 ^
  -DFFMPEG_ROOT=C:/ffmpeg2
cmake --build build --config Debug

set PATH=C:\ffmpeg2\bin;C:\Qt\6.12.0\msvc2022_64\bin;%PATH%
C:\PX\px_open\build\client\Debug\px_open.exe
```

Source fixes required for 6.12 (already in this branch): the guarded
`windows.h` include and the renamed Sidebar `palette` property. The WebEngine
extension for 6.12.1 was not available at the 1.0.9 release; check availability
before shipping a 6.12-based package.

---

## Linux — source build

```bash
cd ~/PX_open/client
rm -rf build
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH="$HOME/Qt/6.5.3/gcc_64"
cmake --build build -j$(nproc)
./build/px_open
```

WSL can compile the client, but UDP discovery often fails under WSL NAT — use
manual server entry or test on real Windows/Linux.

**Known source workaround:** the Linux release procedure in the repository's
`commands.txt` applies two `sed` patches after cloning (renaming
`fromLocal10Bit` to `fromLocal8Bit` and `pages`/`pageSize` to `physPages`/
`physPageSize` in `AboutInfo.cpp` and `main.cpp`). Fixing those lines in source
is still pending, so reproduce the patches if a build fails there.

---

## Linux — .deb package

```bash
export QT_ROOT="$HOME/Qt/6.5.3/gcc_64"
export SRC_BIN="$HOME/PX_open/client/build/px_open"
export VERSION="1.1.0"
chmod +x ~/PX_open/packaging/package_deb.sh
~/PX_open/packaging/package_deb.sh
```

Update `VERSION` to match `client/version.txt`.

---

## Server module executable (PyInstaller)

Windows:

```bat
cd C:\PX_Retail\PX_open\server_module\Frigate
pip install pyinstaller
pyinstaller --onefile --clean --noconsole ^
  --name PX_Frigate_Server_1.1.0 frigate_server.py
```

The output is in `dist\`. Put `config.json` beside the executable.

Linux:

```bash
cd ~/PX_open/server_module/Frigate
python3 -m venv venv
source venv/bin/activate
pip install --upgrade pip
pip install psutil PyYAML requests pyinstaller
python3 -m PyInstaller --onefile --clean --name PX_Frigate_Server_1.1.0 frigate_server.py
chmod +x dist/PX_Frigate_Server_1.1.0
```

---

## Version bookkeeping

- `client/version.txt` — client and shared module version (`1.1.0`).
- `px_open_installer.iss` — `MyAppVersion`, currently still `1.0.9`; must be
  updated before packaging a 1.1.0 installer.
- `RELEASE_NOTES.md` — release highlights and upgrade notes.
- `commands.txt` — accumulated Windows/Linux build notes; still contains some
  older version numbers.
