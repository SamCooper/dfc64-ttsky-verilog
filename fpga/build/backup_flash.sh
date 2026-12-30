#!/usr/bin/env bash
# Copy the whole 4 MB external flash chip to a file. Do this once, before the first upload_disk.sh.
#   build/backup_flash.sh flash_backup.bin
set -euo pipefail

[ $# -eq 1 ] || { echo "usage: $0 file.bin" >&2; exit 1; }
[ ! -e "$1" ] || { echo "error: $1 already exists" >&2; exit 1; }

size=$((4 * 1024 * 1024))
sudo ~/tools/oss-cad-suite/bin/openFPGALoader -b tangnano9k --external-flash --dump-flash --file-size $size "$1"
[ -f "$1" ] && [ "$(stat -c %s "$1")" -eq $size ] || { echo "error: the backup is not complete" >&2; exit 1; }
sudo chown "$(id -u):$(id -g)" "$1"
sha256sum "$1"
