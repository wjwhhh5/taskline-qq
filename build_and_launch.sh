#!/bin/zsh
set -euo pipefail

export PATH="$HOME/dev/flutter/bin:$HOME/flutter/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"

SCRIPT_DIR="${0:A:h}"
SRC_DIR="$SCRIPT_DIR/taskline_app"
BUILD_ROOT="$HOME/Library/Caches/taskline_build_src"
APP_DEST="$HOME/Applications/TaskLine.app"

mkdir -p "$BUILD_ROOT" "$HOME/Applications"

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

echo "==> Building TaskLine.app (Release)..."
flutter build macos --release

echo "==> Installing to $APP_DEST..."
rm -rf "$APP_DEST"
cp -R "$BUILD_ROOT/build/macos/Build/Products/Release/TaskLine.app" "$APP_DEST"

echo "==> Launching TaskLine.app..."
open "$APP_DEST"
echo "✅ Done! TaskLine.app is running."
