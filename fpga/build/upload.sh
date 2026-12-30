#!/usr/bin/env bash
# Write the image to the board's flash, so that it survives a power cycle.
cd "$(dirname "$(realpath "$0")")"
sudo ~/tools/oss-cad-suite/bin/openFPGALoader -b tangnano9k -f out/coop128.fs
