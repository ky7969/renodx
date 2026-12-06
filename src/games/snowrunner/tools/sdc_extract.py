#!/usr/bin/env python3
"""Extract DXBC blobs from SnowRunner (Saber engine) shader caches inside shader.pak.

Two .sdc layouts exist:

1. "Blocked" cache (common_pc_sm50_*.sdc), all little-endian u32:
     header : n_blocks, n_records_total, total_compressed_size, version(=1)
     n_blocks x { comp_size, n_records, n_records x {key_hash, record_size, 0} }
     n_blocks x zlib stream (comp_size bytes, inflates to ~64 KiB)
   Each inflated block is the concatenation of its records in table order
   (record_size bytes each). Records are either a raw DXBC blob, a 4-byte
   dword (index/reference) or a small metadata record (names etc).

2. Monolithic cache (shaders_cache_mr/shadercachedx11.sdc):
     header : u32 ?, u32 comp_size (= file_size - 12), u32 raw_size
     one zlib stream -> include-file table followed by serialized shaders with
     DXBC blobs embedded; blobs are located by scanning for the 'DXBC' magic and
     using the total-size field at offset 24 of the DXBC header.

Usage: sdc_extract.py [shader.pak] [outdir]
Writes <outdir>/<sdc basename>/0xCRC32.cso and prints per-file stats.
"""
import os
import struct
import sys
import zipfile
import zlib


def valid_dxbc(buf, i):
    if buf[i:i + 4] != b'DXBC' or i + 32 > len(buf):
        return 0
    ver, size, nchunks = struct.unpack_from('<3I', buf, i + 20)
    if ver != 1 or size < 32 or i + size > len(buf) or not 0 < nchunks < 64:
        return 0
    for k in range(nchunks):
        off = struct.unpack_from('<I', buf, i + 32 + 4 * k)[0]
        if off + 8 > size:
            return 0
    return size


def scan_dxbc(buf):
    i = 0
    while (i := buf.find(b'DXBC', i)) >= 0:
        size = valid_dxbc(buf, i)
        if size:
            yield bytes(buf[i:i + size])
            i += size
        else:
            i += 4


def parse_blocked(d):
    """Yield DXBC blobs from a blocked .sdc; None if layout does not fit."""
    if len(d) < 16:
        return None
    nb, ne, tot, ver = struct.unpack_from('<4I', d, 0)
    if ver != 1 or not 0 < nb < 100000:
        return None
    p, blocks = 16, []
    for _ in range(nb):
        cs, n = struct.unpack_from('<2I', d, p)
        p += 8
        recs = [struct.unpack_from('<3I', d, p + 12 * k) for k in range(n)]
        p += 12 * n
        blocks.append((cs, recs))
    if sum(len(r) for _, r in blocks) != ne or sum(c for c, _ in blocks) != tot \
            or p + tot != len(d):
        return None
    blobs = []
    for cs, recs in blocks:
        u = zlib.decompress(d[p:p + cs])
        p += cs
        assert sum(r[1] for r in recs) == len(u), 'record sizes != block size'
        q = 0
        for _key, rsz, _z in recs:
            if valid_dxbc(u, q) == rsz:
                blobs.append(u[q:q + rsz])
            q += rsz
    return blobs


def parse_monolithic(d):
    _a, cs, raw = struct.unpack_from('<3I', d, 0)
    if cs != len(d) - 12:
        return None
    u = zlib.decompress(d[12:])
    assert len(u) == raw
    return list(scan_dxbc(u))


def extract(pak, outdir):
    stats = {}
    with zipfile.ZipFile(pak) as z:
        for info in z.infolist():
            name = info.filename.replace('\\', '/')
            if not name.endswith('.sdc'):
                continue
            d = z.read(info)
            blobs = parse_blocked(d)
            fmt = 'blocked'
            if blobs is None:
                blobs, fmt = parse_monolithic(d), 'monolithic'
            if blobs is None:
                print('unknown layout:', name, file=sys.stderr)
                continue
            base = os.path.basename(name)
            od = os.path.join(outdir, base)
            os.makedirs(od, exist_ok=True)
            uniq = set()
            for b in blobs:
                h = zlib.crc32(b)
                if h not in uniq:
                    uniq.add(h)
                    with open(os.path.join(od, '0x%08X.cso' % h), 'wb') as f:
                        f.write(b)
            stats[base] = (fmt, len(blobs), len(uniq))
            print('%-34s %-10s blobs=%6d unique=%6d' % (base, fmt, len(blobs), len(uniq)))
    return stats


if __name__ == '__main__':
    here = os.path.dirname(os.path.abspath(__file__))
    pak = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, 'in', 'shader.pak')
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(here, 'out')
    extract(pak, out)
