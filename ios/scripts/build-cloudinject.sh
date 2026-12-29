#!/usr/bin/env bash
# 构建 CloudInject.dylib 并复制为注入器内置资源 Resources/CloudInject.dylib.bin
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ -z "${THEOS:-}" ]; then
  if [ -d "$HOME/theos" ]; then
    export THEOS="$HOME/theos"
  else
    echo "未找到 Theos。请先安装 Theos 并设置 THEOS 环境变量：https://theos.dev/docs/installation" >&2
    exit 1
  fi
fi

cd "$ROOT/CloudInject"
make clean >/dev/null 2>&1 || true
make FINALPACKAGE=1

DYLIB="$(find .theos/obj -type f -name 'CloudInject.dylib' | head -n 1 || true)"
if [ -z "$DYLIB" ]; then
  echo "未找到构建产物 CloudInject.dylib" >&2
  exit 1
fi

cp "$DYLIB" "$ROOT/Resources/CloudInject.dylib.bin"
echo "已复制 $DYLIB -> Resources/CloudInject.dylib.bin"
