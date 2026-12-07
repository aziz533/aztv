#!/usr/bin/env python3
"""Packages ../web as an LG webOS app: dist/com.aztv.app_<version>_all.ipk

An .ipk is an `ar` archive holding debian-binary, control.tar.gz and data.tar.gz, the same layout
LG's ares-package produces, so no Node / webOS CLI is needed to build it.
"""
import io, json, os, re, shutil, subprocess, tarfile, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
WEB = os.path.join(ROOT, 'web')
APP_ID = 'com.aztv.app'
VERSION = re.search(r"AZ\.version = '([^']+)'", open(os.path.join(WEB, 'js', 'main.js'), encoding='utf-8').read()).group(1)


def sips(src, size, dst):
    subprocess.run(['sips', '-z', str(size), str(size), src, '--out', dst], check=True, capture_output=True)


def tar_gz(entries):
    """entries: list of (arcname, bytes or None for a directory)."""
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode='w:gz', format=tarfile.GNU_FORMAT) as tf:
        now = int(time.time())
        for name, data in entries:
            info = tarfile.TarInfo(name)
            info.mtime = now
            info.uid = info.gid = 0
            info.uname = info.gname = 'root'
            if data is None:
                info.type = tarfile.DIRTYPE
                info.mode = 0o755
                tf.addfile(info)
            else:
                info.size = len(data)
                info.mode = 0o644
                tf.addfile(info, io.BytesIO(data))
    return buf.getvalue()


def ar(members):
    out = io.BytesIO()
    out.write(b'!<arch>\n')
    now = int(time.time())
    for name, data in members:
        header = (name.ljust(16) + str(now).ljust(12) + '0'.ljust(6) + '0'.ljust(6) + '100644'.ljust(8)
                  + str(len(data)).ljust(10) + '`\n').encode()
        assert len(header) == 60
        out.write(header)
        out.write(data)
        if len(data) % 2:
            out.write(b'\n')
    return out.getvalue()


def main():
    stage = tempfile.mkdtemp()
    try:
        app = os.path.join(stage, 'app')
        shutil.copytree(WEB, app)
        sips(os.path.join(WEB, 'img', 'icon.png'), 80, os.path.join(app, 'icon.png'))
        sips(os.path.join(WEB, 'img', 'icon.png'), 130, os.path.join(app, 'largeIcon.png'))
        appinfo = {
            'id': APP_ID, 'version': VERSION, 'vendor': 'AZ TV', 'type': 'web', 'main': 'index.html',
            'title': 'AZ TV', 'icon': 'icon.png', 'largeIcon': 'largeIcon.png', 'iconColor': '#2942db',
            'resolution': '1920x1080', 'disableBackHistoryAPI': True, 'transparent': False,
            'requiredPermissions': ['time.query']
        }
        with open(os.path.join(app, 'appinfo.json'), 'w', encoding='utf-8') as f:
            json.dump(appinfo, f, ensure_ascii=False, indent=2)

        base = './usr/palm/applications/' + APP_ID
        entries = [('./', None), ('./usr', None), ('./usr/palm', None), ('./usr/palm/applications', None), (base, None)]
        size = 0
        for dirpath, dirnames, filenames in os.walk(app):
            dirnames.sort()
            rel = os.path.relpath(dirpath, app)
            if rel != '.':
                entries.append((base + '/' + rel, None))
            for fn in sorted(filenames):
                if fn.startswith('.'):
                    continue
                data = open(os.path.join(dirpath, fn), 'rb').read()
                size += len(data)
                entries.append((base + '/' + (fn if rel == '.' else rel + '/' + fn), data))
        pkginfo = {'app': APP_ID, 'id': APP_ID, 'loc_name': 'AZ TV', 'package_format_version': 2, 'vendor': 'AZ TV', 'version': VERSION}
        entries += [('./usr/palm/packages', None), ('./usr/palm/packages/' + APP_ID, None),
                    ('./usr/palm/packages/' + APP_ID + '/packageinfo.json', json.dumps(pkginfo, indent=2).encode())]

        control = ('Package: %s\nVersion: %s\nSection: misc\nPriority: optional\nArchitecture: all\n'
                   'Installed-Size: %d\nMaintainer: AZ TV\nDescription: AZ TV player\n'
                   'webOS-Package-Format-Version: 2\nwebOS-Packager-Version: 3.0.0\n') % (APP_ID, VERSION, size // 1024 + 1)
        ipk = ar([('debian-binary', b'2.0\n'),
                  ('control.tar.gz', tar_gz([('./', None), ('./control', control.encode())])),
                  ('data.tar.gz', tar_gz(entries))])
        os.makedirs(os.path.join(ROOT, 'dist'), exist_ok=True)
        out = os.path.join(ROOT, 'dist', '%s_%s_all.ipk' % (APP_ID, VERSION))
        open(out, 'wb').write(ipk)
        print('built', out, len(ipk), 'bytes')
    finally:
        shutil.rmtree(stage, ignore_errors=True)


if __name__ == '__main__':
    main()
