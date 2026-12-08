#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
build_dir=stars_pio/.pio/fpga
mkdir -p "$build_dir"

yosys -Q -q -p "read_verilog -sv sha_accelerator/rtl/*.sv;
    synth_ice40 -top sha_pico_hx8k -json $build_dir/sha_pico_hx8k.json"
nextpnr-ice40 --hx8k --package ct256 --freq 12 \
    --json "$build_dir/sha_pico_hx8k.json" --pcf stars_pio/sha_pico_hx8k.pcf \
    --asc "$build_dir/sha_pico_hx8k.asc"
icepack "$build_dir/sha_pico_hx8k.asc" "$build_dir/sha_pico_hx8k.bin"
printf '\nPico SHA demo bitstream: %s/%s/sha_pico_hx8k.bin\n' "$PWD" "$build_dir"
