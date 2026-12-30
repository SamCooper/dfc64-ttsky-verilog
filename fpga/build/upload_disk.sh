#!/usr/bin/env bash
# Build the flash disk and write it to the Tang Nano's external flash chip, replacing what is there.
#   build/upload_disk.sh                  # the programs in programs/disk.txt
#   build/upload_disk.sh my_disk.txt
# The CPU image isn't affected: upload.sh puts that in the FPGA's internal flash.
set -euo pipefail
here="$(dirname "$(realpath "$0")")"

python3 "$here/make_disk.py" "$@" -o "$here/out/disk.bin"
sudo ~/tools/oss-cad-suite/bin/openFPGALoader -b tangnano9k --external-flash --verify "$here/out/disk.bin"
