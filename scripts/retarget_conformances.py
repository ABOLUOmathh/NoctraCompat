#!/usr/bin/env python3
"""链接后处理：把兼容结构体的 ToolbarContent 遵循描述符改为属于系统的 Optional / _ConditionalContent。

Swift 不允许对 SDK 中已声明（但标注 iOS 16+）的遵循再写一次，所以先为布局相同的兼容结构体生成遵循，
再等长改写描述符的类型引用（直接引用 -> 间接引用系统类型描述符）。改写后需要重新签名。
"""
import struct
import sys

JOBS = [
    ("CompatOptionalToolbarContent", "_$s12NoctraCompat0B22OptionalToolbarContentV", "_compat_optional_mn_ptr"),
    ("CompatConditionalToolbarContent", "_$s12NoctraCompat0B25ConditionalToolbarContentV", "_compat_conditional_mn_ptr"),
]

path = sys.argv[1]
d = bytearray(open(path, "rb").read())
assert struct.unpack_from("<I", d, 0)[0] == 0xFEEDFACF, "不是单架构 arm64 Mach-O"
segs, syms, off = [], {}, 32
for _ in range(struct.unpack_from("<I", d, 16)[0]):
    cmd, size = struct.unpack_from("<II", d, off)
    if cmd == 0x19:
        segs.append(struct.unpack_from("<QQQQ", d, off + 24))
    elif cmd == 2:
        so, n, st, _sz = struct.unpack_from("<IIII", d, off + 8)
        for i in range(n):
            strx, typ, _sect, _desc, val = struct.unpack_from("<IBBHQ", d, so + 16 * i)
            if typ & 0x0E == 0x0E and not typ & 0xE0:
                e = d.index(0, st + strx)
                syms[d[st + strx:e].decode()] = val
    off += size


def fo(va):
    for vm, vs, f, fs in segs:
        if vm <= va < vm + fs:
            return f + va - vm
    raise SystemExit(f"地址不在文件中: {va:#x}")


def s32(va):
    return struct.unpack_from("<i", d, fo(va))[0]


for label, prefix, slot in JOBS:
    mc = [v for k, v in syms.items() if k.startswith(prefix) and k.endswith("Mc") and "Customizable" not in k]
    if len(set(mc)) != 1 or slot not in syms:
        raise SystemExit(f"{label}: 找不到唯一的遵循描述符或指针槽 {mc}")
    mc = mc[0]
    flags = struct.unpack_from("<I", d, fo(mc + 12))[0]
    mn = syms.get(prefix + "Mn")
    if (flags >> 3) & 7 != 0 or mn is None or mc + 4 + s32(mc + 4) != mn:
        raise SystemExit(f"{label}: 描述符结构不符 flags={flags:#x}")
    struct.pack_into("<i", d, fo(mc + 4), syms[slot] - (mc + 4))
    struct.pack_into("<I", d, fo(mc + 12), flags | (1 << 3))
    print(f"{label}: 遵循描述符 {mc:#x} 已改指系统类型 (flags {flags:#x} -> {flags | 8:#x})")

open(path, "wb").write(d)
