#!/bin/zsh
set -euo pipefail

export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export PATH="$HOME/dev/flutter/bin:$HOME/flutter/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"

SCRIPT_DIR="${0:A:h}"
SRC_DIR="$SCRIPT_DIR/taskline_app"
BUILD_ROOT="$HOME/Library/Caches/taskline_build_src"
APK_OUT_DIR="$SCRIPT_DIR/dist"

mkdir -p "$BUILD_ROOT" "$APK_OUT_DIR"

echo "==> Syncing source to non-iCloud build directory..."
rsync -a --delete \
  --exclude 'build' \
  --exclude '.dart_tool' \
  --exclude 'macos/Pods' \
  --exclude 'android/.gradle' \
  "$SRC_DIR/" "$BUILD_ROOT/"

cd "$BUILD_ROOT"
xattr -cr .

echo "==> Running flutter pub get & analyze..."
flutter pub get
flutter analyze

echo "==> Building Release Android APK (clean, no API key bundled)..."
flutter build apk --release --dart-define=SHARE_BUILD=true

cp "$BUILD_ROOT/build/app/outputs/flutter-apk/app-release.apk" "$APK_OUT_DIR/TaskLine-QQ.apk"
ls -lh "$APK_OUT_DIR/TaskLine-QQ.apk"
echo "✅ APK ready at: $APK_OUT_DIR/TaskLine-QQ.apk"
