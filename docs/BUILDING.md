# Building from source

Target for 1.1.1: **Qt 6.12.1 LTS** and **FFmpeg 9.1**.

## Prerequisites

- Visual Studio 2022 with C++ (Windows) or GCC 11+ (Ubuntu 22.04 / WSL)
- CMake 3.16+ and Ninja
- Qt 6.12.1 kit with: Quick, QML, Quick Controls 2, WebEngine, Multimedia, WebChannel, Positioning, TaskTree
- FFmpeg 9.1 shared build with headers/import libs

Qt WebEngine is a separately versioned extension (6.140.x) since Qt 6.12 — make sure it is installed for the same kit and compiler.

## Windows

```cmd
call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
call C:\Qt\6.12.1\msvc2022_64\bin\qtenv2.bat

rmdir /s /q C:\PX\px_open\build-6121
cmake -S C:\PX\px_open -B C:\PX\px_open\build-6121 -G "Visual Studio 17 2022" -A x64 ^
  -DCMAKE_PREFIX_PATH=C:/Qt/6.12.1/msvc2022_64 ^
  -DFFMPEG_ROOT=C:/ffmpeg2
cmake --build C:\PX\px_open\build-6121 --config Debug
cmake --build C:\PX\px_open\build-6121 --config Release

set PATH=C:\ffmpeg2\bin;C:\Qt\6.12.1\msvc2022_64\bin;%PATH%
C:\PX\px_open\build-6121\client\Debug\px_open.exe
```

Package with `windeployqt` from the same Qt kit, then build `C:\PX\px_open_installer.iss` (Inno Setup). The installer expects release output under `C:\PX_Retail\px_open\build-6121\client\Release`.

## Linux / WSL

Install Qt 6.12.1 **Desktop gcc 64-bit** into `~/Qt/6.12.1/gcc_64`. Install FFmpeg 9.1 shared build (or use system FFmpeg with the version guards):

```bash
export FFMPEG_ROOT="$HOME/Downloads/ffmpeg-n9.1-latest-linux64-gpl-shared-9.1"
export PKG_CONFIG_LIBDIR="$FFMPEG_ROOT/lib/pkgconfig"

cd ~/PX_open/client
rm -rf build
cmake -S . -B build -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH="$HOME/Qt/6.12.1/gcc_64" \
  -DFFMPEG_ROOT="$FFMPEG_ROOT"
cmake --build build -j$(nproc)

export LD_LIBRARY_PATH="$FFMPEG_ROOT/lib:$LD_LIBRARY_PATH"
./build/px_open
```

Ninja is single-config, so always pass `-DCMAKE_BUILD_TYPE=Debug|Release`. Delete the build folder when changing Qt versions — CMake caches the prefix path.

## Server module (PyInstaller)

```bash
cd server_module/Frigate
python3 -m venv venv
source venv/bin/activate
pip install --upgrade pip
pip install psutil PyYAML pyinstaller cryptography requests
python3 -m PyInstaller --onefile --clean --name PX_Frigate_Server_1.1.1 frigate_server.py
export PX_OPEN_VERSION=1.1.1
./dist/PX_Frigate_Server_1.1.1
```

## Debian package

From the repo root with a Release binary:

```bash
export QT_ROOT="$HOME/Qt/6.12.1/gcc_64"
export SRC_BIN="$HOME/PX_open/client/build/px_open"
export VERSION="1.1.1"
export FFMPEG_ROOT="$HOME/Downloads/ffmpeg-n9.1-latest-linux64-gpl-shared-9.1"
export PKG_CONFIG_LIBDIR="$FFMPEG_ROOT/lib/pkgconfig"
bash packaging/package_deb.sh
```

The script bundles Qt, FFmpeg libraries, and the `ffmpeg` CLI. See [TROUBLESHOOTING.md](TROUBLESHOOTING.md) if the app fails to start from the package.
