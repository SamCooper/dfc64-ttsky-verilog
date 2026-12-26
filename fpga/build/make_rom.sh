#!/usr/bin/env bash
# Assemble a 6502 program into build/out/rom.hex, which rom.v loads.
#   build/make_rom.sh programs/hello.asm
# Also writes build/out/rom.lst, showing the address and bytes of every line.
set -euo pipefail

[ $# -eq 1 ] && [ -f "$1" ] || { echo "usage: $0 program.asm" >&2; exit 1; }
src="$(realpath "$1")"
cd "$(dirname "$(realpath "$0")")/.."
vasm="${VASM:-../tools/vasm/vasm6502_oldstyle}"

mkdir -p build/out
rm -f build/out/rom.hex build/out/rom.bin       # never leave an old ROM behind on failure
"$vasm" -quiet -Fbin -dotdir -L build/out/rom.lst -o build/out/rom.bin "$src"

# The program must end with the vectors at $FFFA-$FFFF, so its size tells us
# where it starts. The ROM covers $8000-$FFFF.
size=$(stat -c %s build/out/rom.bin)
start=$((0x10000 - size))
reset=$(od -An -tu2 --endian=little -j $((size > 4 ? size - 4 : 0)) -N 2 build/out/rom.bin | tr -d ' ')
if [ "$size" -lt 6 ] || [ "$start" -lt $((0x8000)) ] || [ "$reset" -lt "$start" ]; then
    echo "error: $1 must start at \$8000 or above and end with three .word vectors at \$FFFA" >&2
    exit 1
fi

{
    printf '@%04x\n' $((start - 0x8000))
    od -An -v -tx1 -w1 build/out/rom.bin | tr -d ' '
} > build/out/rom.hex
printf 'build/out/rom.hex: %s, starts at $%04X, reset vector $%04X\n' "$1" "$start" "$reset"
