#!/usr/bin/env python3
"""Build a flash disk from 6502 programs, or list what is on one.

    build/make_disk.py                          # programs/disk.txt -> build/out/disk.bin
    build/make_disk.py my_disk.txt -o my.bin
    build/make_disk.py --list build/out/disk.bin

Each line of the disk list is a name (up to 16 characters, no spaces) and an assembly file,
relative to the list. ';' starts a comment. A program runs from its first byte, so it must
begin with code. The format is described in fpga/disk-and-menu.md.
"""

import argparse
import binascii
import os
import subprocess
import sys
import tempfile
from pathlib import Path

FPGA = Path(__file__).resolve().parent.parent
VASM = os.environ.get("VASM", str(FPGA.parent / "tools/vasm/vasm6502_oldstyle"))

BLOCK = 4096
DISK_SIZE = 4 * 1024 * 1024
ENTRY_SIZE, ENTRIES = 32, 128
IN_USE, DELETED, NEVER_USED = 0x01, 0x00, 0xFF
LABEL, PROGRAM, DATA = 0x00, 0x01, 0x02
LABEL_NAME = "COOP128 DISK 1"
FIRST_ADDRESS, LAST_ADDRESS = 0x0400, 0x7FFF


class DiskError(Exception):
    """Something the user has to fix. The message says what."""


def checksum(data):
    """CRC-16/CCITT-FALSE, low byte first."""
    return binascii.crc_hqx(data, 0xFFFF).to_bytes(2, "little")


def entry(kind, name, load=0xFFFF, run=0xFFFF, length=0xFFFFFF, block=0xFFFF, check=b"\xFF\xFF"):
    return (bytes([IN_USE, kind]) + name.encode("ascii").ljust(16) + load.to_bytes(2, "little")
            + run.to_bytes(2, "little") + length.to_bytes(3, "little") + block.to_bytes(2, "little")
            + check + b"\xFF" * 3)


def make_disk(programs):
    """The disk image holding `programs`, a list of (name, load address, bytes). It ends
    after the last file, at a whole number of blocks."""
    if len(programs) > ENTRIES - 1:
        raise DiskError(f"{len(programs)} programs, but the directory holds {ENTRIES - 1}")
    directory, files, seen = entry(LABEL, LABEL_NAME), b"", set()
    for name, load, data in programs:
        if not 1 <= len(name) <= 16 or not all("!" <= c <= "~" for c in name):
            raise DiskError(f"{name!r}: a name is 1 to 16 plain characters without spaces")
        if name.lower() in seen:
            raise DiskError(f"{name}: there are two programs with this name")
        seen.add(name.lower())
        if not data:
            raise DiskError(f"{name}: the program is empty")
        end = load + len(data) - 1
        if load < FIRST_ADDRESS or end > LAST_ADDRESS:
            raise DiskError(f"{name}: it occupies ${load:04X}-${end:04X}, but programs must be within "
                            f"${FIRST_ADDRESS:04X}-${LAST_ADDRESS:04X}")
        block = 1 + len(files) // BLOCK
        directory += entry(PROGRAM, name, load, load, len(data), block, checksum(data))
        files += data.ljust(-(-len(data) // BLOCK) * BLOCK, b"\xFF")
    image = directory.ljust(BLOCK, b"\xFF") + files
    if len(image) > DISK_SIZE:
        raise DiskError(f"the disk needs {len(image)} bytes, but the flash holds {DISK_SIZE}")
    return image


def assemble(source):
    """Assemble a file. Returns its load address and its bytes."""
    if not source.is_file():
        raise DiskError(f"{source}: no such file")
    with tempfile.TemporaryDirectory() as folder:
        output = Path(folder) / "program.prg"
        # -cbm-prg puts the load address in the first two bytes. Run in the source's own folder,
        # so that its .include paths work
        result = subprocess.run([VASM, "-quiet", "-Fbin", "-cbm-prg", "-dotdir", "-o", str(output), source.name],
                                cwd=source.parent, capture_output=True, text=True)
        if result.returncode != 0:
            raise DiskError(f"{source}: it doesn't assemble\n{(result.stdout + result.stderr).strip()}")
        data = output.read_bytes()
    return int.from_bytes(data[:2], "little"), data[2:]


def read_list(path):
    """Assemble every program in a disk list."""
    if not path.is_file():
        raise DiskError(f"{path}: no such file")
    programs = []
    for number, line in enumerate(path.read_text().splitlines(), 1):
        words = line.split(";")[0].split()
        if not words:
            continue
        if len(words) != 2:
            raise DiskError(f"{path}, line {number}: expected a name and an assembly file")
        programs.append((words[0], *assemble(path.resolve().parent / words[1])))
    return programs


def list_disk(image):
    """Print what is on a disk. Returns whether every file is good."""
    if image[:ENTRY_SIZE] != entry(LABEL, LABEL_NAME):
        raise DiskError("not a COOP128 disk: the disk label is missing")
    good, count = True, 0
    for start in range(ENTRY_SIZE, BLOCK, ENTRY_SIZE):
        item = image[start:start + ENTRY_SIZE]
        if item[0] == NEVER_USED:
            break
        if item[0] == DELETED:
            continue
        load, run, length, block = (int.from_bytes(item[a:b], "little")
                                    for a, b in ((18, 20), (20, 22), (22, 25), (25, 27)))
        data = image[block * BLOCK:block * BLOCK + length]
        ok = item[0] == IN_USE and len(data) == length and checksum(data) == item[27:29]
        good &= ok
        count += 1
        kind = {PROGRAM: "program", DATA: "data"}.get(item[1], "unknown")
        name = item[2:18].decode("ascii", "replace").rstrip()
        print(f"{name:<16}  {kind:<7}  load ${load:04X}  run ${run:04X}  {length:>5} bytes  "
              f"block {block:<4}  {'ok' if ok else 'BAD'}")
    print(f"{count} file{'' if count == 1 else 's'}, {len(image)} bytes")
    return good


def main():
    parser = argparse.ArgumentParser(description="Build a flash disk from 6502 programs, or list one.")
    parser.add_argument("source", nargs="?", type=Path, default=FPGA / "programs/disk.txt",
                        help="disk list (default: programs/disk.txt)")
    parser.add_argument("-o", "--output", type=Path, default=FPGA / "build/out/disk.bin",
                        help="disk image to write (default: build/out/disk.bin)")
    parser.add_argument("--list", type=Path, metavar="IMAGE", help="list a disk image instead of building one")
    args = parser.parse_args()
    try:
        if args.list:
            if not args.list.is_file():
                raise DiskError(f"{args.list}: no such file")
            return 0 if list_disk(args.list.read_bytes()) else 1
        args.output.unlink(missing_ok=True)     # never leave an old disk behind on failure
        image = make_disk(read_list(args.source))
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_bytes(image)
        print(f"{args.output}:")
        list_disk(image)
        return 0
    except DiskError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
