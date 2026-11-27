#!/usr/bin/env python3
"""改写 dylib 的 LC_LOAD_DYLIB 路径（用于修 libsubstrate 找不到）

用法:
    python3 patchdep.py 输入.dylib 输出.dylib "新的dylib路径"

路径长度上限 = 该 load command 的 cmdsize - 24 - 1 字节，超出会报错。
"""
import sys
import struct

MAGIC = bytes.fromhex("cffaedfe")
TARGET = b"libsubstrate.dylib"


def patch(src, dst, newpath):
    b = bytearray(open(src, "rb").read())
    assert b[:4] == MAGIC, "不是 arm64 Mach-O"
    ncmds = struct.unpack("<I", b[16:20])[0]
    off = 32
    hit = 0
    for _ in range(ncmds):
        cmd, size = struct.unpack("<II", b[off:off + 8])
        if cmd in (0xC, 0x8000001C, 0xD):          # LOAD_DYLIB / LOAD_WEAK_DYLIB / ID_DYLIB
            noff = struct.unpack("<I", b[off + 8:off + 12])[0]
            cur = b[off + noff:off + size].split(b"\0")[0]
            if TARGET in cur:
                cap = size - noff - 1
                new = newpath.encode()
                if len(new) > cap:
                    raise SystemExit("路径太长: %d > %d" % (len(new), cap))
                print("%-40s -> %-40s (cap %d)" % (cur.decode(), newpath, cap))
                blob = new + b"\0" * (size - noff - len(new))
                b[off + noff:off + size] = blob
                hit += 1
        off += size
    assert hit, "没找到 libsubstrate 的加载指令"
    open(dst, "wb").write(b)
    print("写出:", dst, len(b), "bytes")


if __name__ == "__main__":
    patch(sys.argv[1], sys.argv[2], sys.argv[3])
