#!/bin/bash
# 在容器里跑：docker exec -e HOME=/tmp -e TMPDIR=/tmp coo-abi24 bash /proj/tools/build.sh
set -e
export THEOS=/opt/theos
export HOME=/tmp
export TMPDIR=/tmp

# 真 ldid（libplist 从 theos 容器拷到 /opt/lib）
mkdir -p /opt/lib
if [ -f /opt/lib/libplist-2.0.so.3 ] && [ -x /root/ldid/ldid ]; then
  export LD_LIBRARY_PATH=/opt/lib
  mkdir -p /opt/xbin
  printf '#!/bin/sh\nexec /root/ldid/ldid "$@"\n' > /opt/xbin/ldid
  chmod 755 /opt/xbin/ldid
  export PATH=/opt/xbin:$PATH
  echo "using real ldid"
fi
cd /proj

make clean >/dev/null 2>&1 || true
if ! make stage >/tmp/build.log 2>&1; then
  echo "---- build failed ----"
  grep -n -i "error" /tmp/build.log | head -30
  exit 1
fi
tail -3 /tmp/build.log

# 设置面板（PreferenceBundle）
if [ -d prefs ]; then
  ( cd prefs && make clean >/dev/null 2>&1; make stage >/tmp/prefs.log 2>&1 ) || true
  if [ -d prefs/.theos/_/Library/PreferenceBundles ]; then
    mkdir -p .theos/_/Library/PreferenceBundles
    cp -R prefs/.theos/_/Library/PreferenceBundles/* .theos/_/Library/PreferenceBundles/
    echo "prefs bundle staged"
  else
    echo "prefs bundle MISSING"; tail -20 /tmp/prefs.log
  fi
fi

chmod -R g-s .theos/_ 2>/dev/null || true
mkdir -p .theos/_/DEBIAN
cp -f control .theos/_/DEBIAN/control
if [ -f postinst ]; then cp -f postinst .theos/_/DEBIAN/postinst; fi
chmod 755 .theos/_/DEBIAN 2>/dev/null || true
find .theos/_ -type d -exec chmod 755 {} + 2>/dev/null || true
find .theos/_ -type f -exec chmod 644 {} + 2>/dev/null || true
find .theos/_ -name '*.dylib' -exec chmod 755 {} + 2>/dev/null || true
find .theos/_ -path '*PreferenceBundles*' -type f -name 'DaFeiYuPrefs' -exec chmod 755 {} + 2>/dev/null || true

# 重签：Theos 用的可能是占位 ldid，这里用真的再签一遍
REAL_LDID=/root/ldid/ldid
if [ -x "$REAL_LDID" ] && [ -f /opt/lib/libplist-2.0.so.3 ]; then
  LD_LIBRARY_PATH=/opt/lib "$REAL_LDID" -S .theos/_/Library/MobileSubstrate/DynamicLibraries/DaFeiYu.dylib || true
  LD_LIBRARY_PATH=/opt/lib "$REAL_LDID" -S .theos/_/Library/PreferenceBundles/DaFeiYuPrefs.bundle/DaFeiYuPrefs || true
  echo 'signed'
fi

mkdir -p packages
PKG=$(grep -m1 '^Package:' control | awk '{print $2}')
VERSION=$(grep -m1 '^Version:' control | awk '{print $2}')
OUT=packages/${PKG}_${VERSION}_iphoneos-arm64.deb
dpkg-deb -Zxz -b .theos/_ "$OUT"
ls -l "$OUT"
dpkg-deb -c "$OUT" | sed -n '1,10p'
