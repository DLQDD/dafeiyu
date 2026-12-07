"""把 Mach-O 头的 cpusubtype 改成 arm64e。

两种写法：
  2          = CPU_SUBTYPE_ARM64E（非 PAC ABI，dyld 按普通 arm64 指针解析）
  0x80000002 = arm64e + PTRAUTH ABI（会按 PAC 指针格式解析 chained fixups）

我们用 2：代码是 arm64e 目标（clang 产出），但指针格式保持普通，dyld 不会解析错。
签名必须在改动之后做。
"""
import struct
import sys

ARM64E = 2


def patch(path, sub=ARM64E):
    d = bytearray(open(path, 'rb').read())
    magic = struct.unpack('<I', d[:4])[0]
    if magic != 0xfeedfacf:
        print('%s: 不是 thin arm64 Mach-O（magic %08x），跳过' % (path, magic))
        return
    ct, cs, ft = struct.unpack('<iii', d[4:16])
    if cs & 0xffffffff == sub:
        print('%s: 已是 cpusub %08x' % (path, sub))
        return
    struct.pack_into('<I', d, 8, sub)
    open(path, 'wb').write(d)
    print('%s: cpusub %08x -> %08x' % (path, cs & 0xffffffff, sub))


for p in sys.argv[1:]:
    patch(p)
