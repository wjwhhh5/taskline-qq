#!/bin/bash
# Install or uninstall macOS LaunchAgent for silent background startup on login.
# Usage:
#   ./install_macos_launchd.sh             # install & start
#   ./install_macos_launchd.sh --uninstall # stop & remove

set -euo pipefail

LABEL="com.taskline.pc-collector"
PLIST_PATH="$HOME/Library/LaunchAgents/${LABEL}.plist"
COLLECTOR_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PYTHON_BIN="$(command -v python3)"
LOG_DIR="$COLLECTOR_DIR/runtime"

if [ "${1:-}" = "--uninstall" ]; then
  launchctl unload "$PLIST_PATH" 2>/dev/null || true
  rm -f "$PLIST_PATH"
  echo "已卸载 macOS 开机自启动服务：$LABEL"
  exit 0
fi

mkdir -p "$HOME/Library/LaunchAgents" "$LOG_DIR"

if [ ! -f "$COLLECTOR_DIR/config.json" ]; then
  "$PYTHON_BIN" "$COLLECTOR_DIR/collector.py" --init-config
fi

cat > "$PLIST_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${PYTHON_BIN}</string>
    <string>${COLLECTOR_DIR}/collector.py</string>
    <string>--serve</string>
  </array>
  <key>WorkingDirectory</key>
  <string>${COLLECTOR_DIR}</string>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${LOG_DIR}/launchd.out.log</string>
  <key>StandardErrorPath</key>
  <string>${LOG_DIR}/launchd.err.log</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:${HOME}/.local/bin</string>
  </dict>
</dict>
</plist>
EOF

launchctl unload "$PLIST_PATH" 2>/dev/null || true
launchctl load "$PLIST_PATH"
echo "已安装并启动 macOS 后台自启动服务！"
echo "日志位置：$LOG_DIR/launchd.out.log"
echo "如需卸载请运行：$0 --uninstall"
