#!/usr/bin/env python3
import gzip, hashlib, io, lzma, struct, sys, tarfile
from pathlib import Path

def ar_members(data):
    assert data[:8] == b'!<arch>\n'
    pos, out = 8, {}
    order = []
    while pos < len(data):
        hdr = data[pos:pos+60]
        if len(hdr) < 60:
            break
        name = hdr[0:16].decode().strip().rstrip('/')
        size = int(hdr[48:58].decode().strip())
        out[name] = data[pos+60:pos+60+size]
        order.append(name)
        pos += 60 + size + (size & 1)
    return order, out

def read_tar(raw, name):
    if name.endswith('.gz'):
        dec = gzip.decompress(raw)
    elif name.endswith('.lzma'):
        dec = lzma.decompress(raw, format=lzma.FORMAT_ALONE)
    elif name.endswith('.xz'):
        dec = lzma.decompress(raw, format=lzma.FORMAT_XZ)
    else:
        dec = raw
    tf = tarfile.open(fileobj=io.BytesIO(dec))
    rows = []
    for ti in tf.getmembers():
        body = tf.extractfile(ti).read() if ti.isfile() else None
        rows.append((ti, body))
    return rows

def normalize_control(rows):
    out = []
    for ti, body in rows:
        if ti.isfile() and ti.name.endswith('control') and body:
            lines = body.decode().splitlines()
            lines = lines
            body = ('\n'.join(lines) + '\n').encode()
        out.append((ti, body))
    return out

def write_tar(rows):
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode='w', format=tarfile.GNU_FORMAT) as tf:
        for ti, body in rows:
            info = tarfile.TarInfo(ti.name)
            if ti.isdir() or (ti.isfile() and ti.mode & 0o111):
                info.mode = 0o755
            else:
                info.mode = 0o644
            info.mtime = ti.mtime
            info.uid = 0
            info.gid = 20
            info.uname = 'root'
            info.gname = 'wheel'
            info.type = ti.type
            info.linkname = ti.linkname
            if ti.isfile():
                info.size = len(body)
                tf.addfile(info, io.BytesIO(body))
            else:
                info.size = 0
                tf.addfile(info)
    return buf.getvalue()

def ar_write(members):
    out = io.BytesIO()
    out.write(b'!<arch>\n')
    for name, body in members:
        hdr = f'{name + "/":<16}{0:<12}{0:<6}{0:<6}{0o100644:<8}{len(body):<10}`\n'
        assert len(hdr) == 60, hdr
        out.write(hdr.encode())
        out.write(body)
        if len(body) & 1:
            out.write(b'\n')
    return out.getvalue()

def main():
    src, dst = Path(sys.argv[1]), Path(sys.argv[2])
    order, members = ar_members(src.read_bytes())
    control_name = next(n for n in order if n.startswith('control.tar'))
    data_name = next(n for n in order if n.startswith('data.tar'))
    control_tar = write_tar(normalize_control(read_tar(members[control_name], control_name)))
    data_tar = write_tar(read_tar(members[data_name], data_name))
    deb = ar_write([
        ('debian-binary', b'2.0\n'),
        ('control.tar.gz', gzip.compress(control_tar, mtime=0)),
        ('data.tar.lzma', lzma.compress(data_tar, format=lzma.FORMAT_ALONE)),
    ])
    dst.write_bytes(deb)
    print(f'{dst}: {len(deb)} bytes sha256={hashlib.sha256(deb).hexdigest()}')

if __name__ == '__main__':
    main()
