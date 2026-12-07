#!/bin/bash
# GitHub Actions (ubuntu-24.04)：clang-18 + ld64.lld-18 + ldid，出 xz 的 deb
set -e
cd "$(dirname "$0")/.."

export THEOS="${THEOS:-$HOME/theos}"
export HOME="${RUNNER_TEMP:-/tmp}/home"
mkdir -p "$HOME"

echo "== 工具 =="
mkdir -p /tmp/xbin
cat > /tmp/xbin/ld <<'SHIM'
#!/bin/bash
args=(); plat=""; sdkv="16.5"; skip=0
for a in "$@"; do
  if [ "$skip" = 1 ]; then plat="$a"; skip=0; continue; fi
  case "$a" in
    -iphoneos_version_min|-ios_version_min) skip=1; continue ;;
  esac
  args+=("$a")
done
if [ -n "$plat" ]; then args+=("-platform_version" "ios" "$plat" "$sdkv"); fi
exec /usr/bin/ld64.lld-18 "${args[@]}"
SHIM
chmod +x /tmp/xbin/ld

if [ ! -x /tmp/xbin/ldid ]; then
  git clone --depth 1 https://github.com/ProcursusTeam/ldid /tmp/ldid >/dev/null 2>&1 || true
  ( cd /tmp/ldid && make -j4 >/dev/null 2>&1 ) || true
  cp /tmp/ldid/ldid /tmp/xbin/ldid 2>/dev/null || true
  chmod +x /tmp/xbin/ldid 2>/dev/null || true
fi
export PATH=/tmp/xbin:$PATH
export LD_LIBRARY_PATH=/tmp/ldid

echo "== 编译 tweak =="
make clean >/dev/null 2>&1 || true
make stage

echo "== 编译设置面板 =="
if [ -d prefs ]; then
  ( cd prefs && make clean >/dev/null 2>&1; make stage ) || true
  if [ -d prefs/.theos/_/Library/PreferenceBundles ]; then
    mkdir -p .theos/_/Library/PreferenceBundles
    cp -R prefs/.theos/_/Library/PreferenceBundles/* .theos/_/Library/PreferenceBundles/
  fi
fi

echo "== 打包 =="
bash tools/build_arm64e_ci.sh
chmod -R g-s .theos/_ 2>/dev/null || true
mkdir -p .theos/_/DEBIAN
cp -f control .theos/_/DEBIAN/control
[ -f postinst ] && cp -f postinst .theos/_/DEBIAN/postinst && chmod 755 .theos/_/DEBIAN/postinst
chmod 755 .theos/_/DEBIAN
find .theos/_ -type d -exec chmod 755 {} +
find .theos/_ -type f -exec chmod 644 {} +
find .theos/_ -name '*.dylib' -exec chmod 755 {} +
find .theos/_ -path '*PreferenceBundles*' -type f -name 'DaFeiYuPrefs' -exec chmod 755 {} +
[ -f .theos/_/DEBIAN/postinst ] && chmod 755 .theos/_/DEBIAN/postinst

# 签名
LD_LIBRARY_PATH=/tmp/ldid /tmp/xbin/ldid -S .theos/_/Library/MobileSubstrate/DynamicLibraries/DaFeiYu.dylib || true
LD_LIBRARY_PATH=/tmp/ldid /tmp/xbin/ldid -S .theos/_/Library/PreferenceBundles/DaFeiYuPrefs.bundle/DaFeiYuPrefs || true

mkdir -p packages
PKG=$(grep -m1 '^Package:' control | awk '{print $2}')
VERSION=$(grep -m1 '^Version:' control | awk '{print $2}')
OUT=packages/${PKG}_${VERSION}_iphoneos-arm64.deb
dpkg-deb -Zxz -b .theos/_ "$OUT"
ls -l "$OUT"
