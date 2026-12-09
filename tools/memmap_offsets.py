#!/usr/bin/env python3
"""Turn DevilutionX test/fixtures/memory_map/*.txt into byte-offset tables.

Usage: memmap_offsets.py <memory_map_dir> <map_name> [hellfire|diablo]

Supports the R / M / C (fixed count) commands and the _DA / _HF suffixes.
Level-dependent (_DL) and counter-driven (LC / C <counter>) entries are not
needed for the hero, item, itemPack and player maps and are rejected.
"""
import os
import sys


def walk(map_dir, name, hellfire, base, prefix, out):
    off = base
    with open(os.path.join(map_dir, name + ".txt"), encoding="utf-8") as f:
        for raw in f:
            line = raw.strip()
            if not line:
                continue
            tok = line.split(" ")
            cmd = tok[0]
            if cmd.endswith("_HF"):
                if not hellfire:
                    continue
                cmd = cmd[:-3]
            if cmd.endswith("_DA"):
                if hellfire:
                    continue
                cmd = cmd[:-3]
            if cmd.endswith("_DL") or cmd in ("LT", "LC", "LC_LE"):
                raise SystemExit(f"{name}: unsupported command {tok[0]}")
            if cmd == "R":
                size = int(tok[1]) // 8
                out.append((off, size, 1, prefix + tok[2]))
                off += size
            elif cmd == "M":
                count, size = int(tok[1]), int(tok[2]) // 8
                out.append((off, size, count, prefix + tok[3]))
                off += size * count
            elif cmd == "C":
                count, sub = int(tok[1]), tok[2]
                label = tok[3] if len(tok) > 3 else sub
                start = off
                for i in range(count):
                    off = walk(map_dir, sub, hellfire, off, f"{prefix}{label}[{i}].", [] if i else out)
                out.append((start, (off - start) // count, count, f"{prefix}{label}[] ({sub})"))
            else:
                raise SystemExit(f"{name}: unknown command {tok[0]}")
    return off


def main():
    map_dir, name = sys.argv[1], sys.argv[2]
    hellfire = len(sys.argv) > 3 and sys.argv[3] == "hellfire"
    out = []
    total = walk(map_dir, name, hellfire, 0, "", out)
    print(f"# {name} ({'Hellfire' if hellfire else 'Diablo'}) total {total} bytes")
    print("| Offset | Size | Count | Field |")
    print("|---:|---:|---:|---|")
    for off, size, count, label in out:
        if ".".join(label.split(".")[:-1]).endswith("]") and "[0]." in label:
            continue  # sub-struct detail is printed by its own table
        print(f"| 0x{off:04X} ({off}) | {size} | {count} | {label} |")


if __name__ == "__main__":
    main()
