#!/bin/bash
# 用真 arm64e 工具链（LLVM 20 优先）直接编译链接，覆盖 make stage 的 arm64 版本。
set -e
cd "$(dirname "$0")/.."

THEOS="${THEOS:-$HOME/theos}"
SDK=$(ls -d "$THEOS"/sdks/iPhoneOS*.sdk 2>/dev/null | head -n 1)
echo "SDK=$SDK"
[ -n "$SDK" ] || { echo "找不到 SDK"; exit 1; }

CC=clang-20; LD=ld64.lld-20
command -v $CC >/dev/null || CC=clang-18
command -v $LD >/dev/null || LD=ld64.lld-18
# 优先 Apple 链接器，其次更新的 lld（旧版 lld 不支持 arm64e）
for cand in /tmp/cctout/bin/aarch64-apple-darwin-ld64 /tmp/cctout/bin/ld64 \
            /tmp/cctout/bin/aarch64-apple-darwin-ld ld64.lld-22 ld64.lld-20; do
    if [ -x "$cand" ] || command -v $cand >/dev/null 2>&1; then LD=$cand; break; fi
done
echo "CC=$CC LD=$LD"
ls "$SDK/System/Library/Frameworks" 2>/dev/null | head -3

# cctools 的 ld 驱动会把 $SDK/System/... 改写成 /System/...（Apple 布局），
# 在 Linux 上把 SDK 挂到 /System 下就能正常找到 framework。
if command -v sudo >/dev/null 2>&1; then
    sudo mkdir -p /System/Library/Frameworks /System/Library/PrivateFrameworks 2>/dev/null || true
    sudo mount --bind "$SDK/System/Library/Frameworks" /System/Library/Frameworks 2>/dev/null || true
    sudo mount --bind "$SDK/System/Library/PrivateFrameworks" /System/Library/PrivateFrameworks 2>/dev/null || true
    ls /System/Library/Frameworks 2>/dev/null | head -3
fi

CF=(-target arm64e-apple-ios16.0 -arch arm64e -isysroot "$SDK" -O2 -fobjc-arc
    -I src -I "$THEOS/vendor/include" -Wno-deprecated-declarations)

rm -rf /tmp/obj && mkdir -p /tmp/obj
echo "ls SDK usr/lib:"; ls "$SDK/usr/lib" 2>/dev/null | head -10
# ld64 要求 dylib 必须链上 libSystem，SDK 里没 tbd 就造一个最小的
if [ ! -e "$SDK/usr/lib/libSystem.tbd" ] && [ ! -e "$SDK/usr/lib/libSystem.dylib" ]; then
cat > /tmp/libSystem.tbd <<'TBD'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64e-ios ]
install-name: '/usr/lib/libSystem.B.dylib'
current-version: 1311
exports:
  - targets: [ arm64e-ios ]
    symbols: [ dyld_stub_binder, _dyld_stub_binder ]
TBD
echo "已生成最小 libSystem.tbd"
fi
echo "== 编译 =="
$CC "${CF[@]}" -c PetDFY.m -o /tmp/obj/PetDFY.o
$CC "${CF[@]}" -c src/PetHost.m -o /tmp/obj/PetHost.o
$CC "${CF[@]}" -c src/HTTPServer.m -o /tmp/obj/HTTPServer.o
$CC "${CF[@]}" -I prefs -c prefs/DaFeiYuPrefs.m -o /tmp/obj/Prefs.o

LINK=(-arch arm64e -platform_version ios 15.0 16.5 -undefined dynamic_lookup
      -L "$SDK/usr/lib")
SYSLIB=$(ls "$SDK"/usr/lib/libSystem*.tbd 2>/dev/null | head -1)
echo "libSystem=$SYSLIB"
[ -n "$SYSLIB" ] && LINK+=("$SYSLIB")

echo "== 链接 dylib =="
$LD "${LINK[@]}" -dylib -o /tmp/DaFeiYu.arm64e.dylib \
    /tmp/obj/PetDFY.o /tmp/obj/PetHost.o /tmp/obj/HTTPServer.o \
    2> /tmp/ld.log || { cat /tmp/ld.log; exit 4; }
cat /tmp/ld.log
grep -q 'unsupported -arch' /tmp/ld.log && { echo '!! 链接器不支持 arm64e'; exit 3; }

echo "== 链接 bundle =="
$LD "${LINK[@]}" -bundle -o /tmp/DaFeiYuPrefs.arm64e \
    /tmp/obj/Prefs.o 2>> /tmp/ld.log || { cat /tmp/ld.log; exit 4; }

python3 - <<'PY'
import os, struct
bad = []
for p in ['/tmp/DaFeiYu.arm64e.dylib', '/tmp/DaFeiYuPrefs.arm64e']:
    if not os.path.exists(p):
        print(p, 'MISSING'); bad.append(p); continue
    d = open(p, 'rb').read()
    ct, cs, ft = struct.unpack('<iiI', d[4:16])
    sub = cs & 0xffffffff
    ok = sub in (2, 0x80000002)
    print(p, 'cpusub %08x' % sub, 'OK' if ok else 'WRONG')
    if not ok:
        bad.append(p)
open('/tmp/arch_bad', 'w').write('\n'.join(bad))
PY

if [ -s /tmp/arch_bad ]; then
    echo "!! 没拿到 arm64e，本次保留 Theos 的 arm64 版本（设置面板会加载失败）"
    exit 0
fi

DYLIB=$(find .theos/_ -name 'DaFeiYu.dylib' | head -n 1)
[ -n "$DYLIB" ] && cp -f /tmp/DaFeiYu.arm64e.dylib "$DYLIB" && echo "dylib -> $DYLIB"
PREFS=$(find .theos/_ -path '*DaFeiYuPrefs.bundle/DaFeiYuPrefs' | head -n 1)
[ -n "$PREFS" ] && cp -f /tmp/DaFeiYuPrefs.arm64e "$PREFS" && echo "prefs -> $PREFS"
echo "== 完成 =="
