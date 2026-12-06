#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SCRIPT_DIR"

if [ ! -f "$SCRIPT_DIR/config.json" ]; then
  python3 "$SCRIPT_DIR/collector.py" --init-config
fi

python3 "$SCRIPT_DIR/collector.py" --doctor
echo ""
echo "正在启动 TaskLine PC 采集器 + iPhone 网页预览服务（按 Ctrl+C 停止）..."
exec python3 "$SCRIPT_DIR/collector.py" --serve
