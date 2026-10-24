#!/usr/bin/env bash
# 本 fork 的 TV 包构建脚本：固定工具链与版本号，避免每次手敲参数漂移。
# 可覆盖：VERSION / BUILD_NUMBER / PLAYLIST_PATH / FLUTTER
set -euo pipefail
cd "$(dirname "$0")/.."

export JAVA_HOME="${JAVA_HOME:-$HOME/.jenv/versions/17}"
export ANDROID_HOME="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"
export FLUTTER_STORAGE_BASE_URL="${FLUTTER_STORAGE_BASE_URL:-https://storage.flutter-io.cn}"
FLUTTER="${FLUTTER:-$HOME/mydev/tools/flutter-3.32.8/bin/flutter}"

VERSION="${VERSION:-2.4.7}"
BUILD_NUMBER="${BUILD_NUMBER:-20408}"
PLAYLIST_PATH="${PLAYLIST_PATH:-/storage/emulated/0/Download/livetv/verified.m3u}"

"$FLUTTER" build apk --release \
  --target=lib/main_tv.dart \
  --flavor=tv \
  --split-per-abi \
  --target-platform=android-arm,android-arm64 \
  --build-name="$VERSION" \
  --build-number="$BUILD_NUMBER" \
  --dart-define=BUILD_VERSION="$VERSION" \
  --dart-define=BUILD_DATE="$(date +%F)" \
  --dart-define=DEFAULT_PLAYLIST_PATH="$PLAYLIST_PATH"

echo
echo "产物："
ls -1 build/app/outputs/flutter-apk/app-*-tv-release.apk
