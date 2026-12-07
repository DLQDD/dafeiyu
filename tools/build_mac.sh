#!/bin/bash
# macOS / GitHub Actions 里的构建：Theos + Xcode 自带 clang，产物是 fat arm64+arm64e
set -e
export THEOS="${THEOS:-$HOME/theos}"
cd "$(dirname "$0")/.."

make clean >/dev/null 2>&1 || true
make package

# 设置面板
if [ -d prefs ]; then
  ( cd prefs && make clean >/dev/null 2>&1; make package ) || true
fi

ls -l packages/ || true
