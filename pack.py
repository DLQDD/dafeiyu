#!/usr/bin/env python3
"""把编译好的 .deb（只有 dylib）和 17MB 网页素材合并成一个完整 deb。
不依赖 dpkg-deb / ar，直接按 deb 格式（ar + tar.xz）拼。"""
import io, lzma, os, sys, tarfile, hashlib

BASE = os.path.dirname(os.path.abspath(__file__))
CORE = os.environ.get('PETDFY_CORE', os.path.join(BASE, 'petdfy-core.deb'))
WEB = os.environ.get('PETDFY_WEB', '/var/mobile/Containers/Shared/AppGroup/B9288F04-B646-4F5A-9BFA-215868217139/Documents/scripts/PetDFY/web')
WEB_DEST = 'Library/PetDFY/web'
ROOTLESS = '--rootless' in sys.argv
PREFIX = 'var/jb/' if ROOTLESS else ''
SKIP_DIRS = '--no-dirs' in sys.argv
DUP_INJECT = '--dup-inject' in sys.argv
OUT = os.path.join(BASE, 'DaFeiYu_%s_%s.deb' % ('1.0.3' if '--v103' in sys.argv else '1.0.2', 'rootless' if ROOTLESS else 'iphoneos-arm64'))


def read_ar(path):
    f = open(path, 'rb')
    assert f.read(8) == b'!<arch>\n'
    members = {}
    while True:
        h = f.read(60)
        if len(h) < 60:
            break
        name = h[:16].decode().strip().rstrip('/')
        size = int(h[48:58].decode().strip())
        members[name] = f.read(size)
        if size % 2:
            f.read(1)
    return members


def tar_bytes(entries, mt=1700000000):
    """entries: list of (arcname, mode, bytes|None)"""
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode='w', format=tarfile.GNU_FORMAT) as t:
        for name, mode, data, isdir in entries:
            ti = tarfile.TarInfo(name)
            ti.mode = mode
            ti.mtime = mt
            ti.uid = ti.gid = 0
            ti.uname = ti.gname = 'root'
            if isdir:
                ti.type = tarfile.DIRTYPE
                t.addfile(ti)
            else:
                ti.size = len(data)
                t.addfile(ti, io.BytesIO(data))
    return buf.getvalue()


def ar_wrap(members):
    out = io.BytesIO()
    out.write(b'!<arch>\n')
    for name, data in members:
        head = "{:<16}{:<12}{:<6}{:<6}{:<8}{:<10}".format(
            name, '1700000000', '0', '0', '100644', str(len(data)))
        out.write(head.encode('ascii'))
        out.write(b'`\n')
        out.write(data)
        if len(data) % 2:
            out.write(b'\n')
    return out.getvalue()


def collect_payload(root):
    entries = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames.sort()
        rel = os.path.relpath(dirpath, root)
        if rel != '.':
            entries.append(('./' + PREFIX + rel.replace(os.sep, '/'), 0o755, None, True))
        for fn in sorted(filenames):
            p = os.path.join(dirpath, fn)
            relp = os.path.relpath(p, root).replace(os.sep, '/')
            data = open(p, 'rb').read()
            mode = 0o755 if fn.endswith('.dylib') else 0o644
            entries.append(('./' + PREFIX + relp, mode, data, False))
    if SKIP_DIRS:
        entries = [e for e in entries if not e[3]]
    entries.sort(key=lambda e: e[0])
    return entries


def main():
    core = read_ar(CORE)
    control_tar = lzma.decompress(core['control.tar.xz'])
    data_tar = lzma.decompress(core['data.tar.xz'])
    staging = os.path.join(BASE, 'build-stage')
    if os.path.isdir(staging):
        import shutil
        shutil.rmtree(staging)
    ctl_dir = os.path.join(staging, 'DEBIAN')
    os.makedirs(ctl_dir, exist_ok=True)
    with tarfile.open(fileobj=io.BytesIO(control_tar)) as t:
        t.extractall(ctl_dir)
    with tarfile.open(fileobj=io.BytesIO(data_tar)) as t:
        t.extractall(staging)

    dest = os.path.join(staging, WEB_DEST)
    os.makedirs(dest, exist_ok=True)
    for dirpath, _dirs, files in os.walk(WEB):
        rel = os.path.relpath(dirpath, WEB)
        target = os.path.join(dest, rel) if rel != '.' else dest
        os.makedirs(target, exist_ok=True)
        for fn in files:
            src = os.path.join(dirpath, fn)
            with open(src, 'rb') as f:
                open(os.path.join(target, fn), 'wb').write(f.read())

    # Bootstrap/roothide 系的注入目录也放一份（哪个目录被扫到都能加载）
    if DUP_INJECT:
        import shutil
        src = os.path.join(staging, 'Library/MobileSubstrate/DynamicLibraries')
        dst = os.path.join(staging, 'usr/lib/TweakInject')
        os.makedirs(dst, exist_ok=True)
        for fn in ('DaFeiYu.dylib', 'DaFeiYu.plist'):
            p = os.path.join(src, fn)
            if os.path.exists(p):
                shutil.copy2(p, os.path.join(dst, fn))
    payload = collect_payload(staging)
    data = tar_bytes([e for e in payload if not e[0].startswith('./DEBIAN') and not e[0].startswith('./' + PREFIX + 'DEBIAN')])

    # control
    control = open(os.path.join(ctl_dir, 'control'), 'rb').read()
    if '--bump' in sys.argv:
        control = control.replace(b'Version: 1.0.0', b'Version: 1.0.1')
    if '--v103' in sys.argv:
        control = control.replace(b'Version: 1.0.2', b'Version: 1.0.3')
    files = [e for e in payload if e[0].startswith('./' + PREFIX + 'Library/') and not e[3]]
    md5lines = ''.join(
        '%s  %s\n' % (hashlib.md5(e[2]).hexdigest(), e[0][2:]) for e in files)
    ctl_entries = [
        ('./control', 0o644, control, False),
        ('./md5sums', 0o644, md5lines.encode(), False),
    ]
    for extra in ('postinst', 'prerm', 'postrm', 'preinst'):
        p = os.path.join(ctl_dir, extra)
        if os.path.exists(p):
            ctl_entries.append(('./' + extra, 0o755, open(p, 'rb').read(), False))
    ctl_entries.sort(key=lambda e: e[0])
    ctl_tar = tar_bytes(ctl_entries)

    deb = ar_wrap([
        ('debian-binary', b'2.0\n'),
        ('control.tar.xz', lzma.compress(ctl_tar, preset=6)),
        ('data.tar.xz', lzma.compress(data, preset=6)),
    ])
    open(OUT, 'wb').write(deb)
    print('wrote', OUT, len(deb), 'bytes')
    print('payload entries', len(files))


if __name__ == '__main__':
    main()
