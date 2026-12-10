#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../.."
output_dir=${1:-}
merkle_parameters=
if [[ -v MERKLE_ROOT || -v MERKLE_DEPTH ]]; then
    if [[ ! ${MERKLE_ROOT:-} =~ ^[[:xdigit:]]{64}$ ||
          ! ${MERKLE_DEPTH:-} =~ ^([0-9]|1[0-9]|20)$ ]]; then
        echo 'Set MERKLE_ROOT to 64 hex digits and MERKLE_DEPTH to an integer from 0 to 20.' >&2
        exit 1
    fi
    merkle_parameters="hierarchy -top smartnic_echo_hx8k -chparam MERKLE_ENABLED 1 \
        -chparam MERKLE_DEPTH ${MERKLE_DEPTH} -chparam MERKLE_ROOT 256'h${MERKLE_ROOT};"
fi
if [[ -z "$output_dir" ]]; then
    output_dir=$(mktemp -d "${TMPDIR:-/tmp}/smartnic-hx8k-echo.XXXXXX")
fi
mkdir -p "$output_dir"
output_dir=$(cd "$output_dir" && pwd)

# Match the software timer frequency to the actual PLL output.
sed 's/^clk_freq:.*/clk_freq: 39750000/' smartnic/liteeth-fit.yaml > "$output_dir/liteeth.yaml"
.venv/bin/python smartnic/scripts/generate_liteeth.py "$output_dir/liteeth.yaml" \
    --output-dir "$output_dir/liteeth" --no-compile

yosys -p "read_verilog -sv \"$output_dir/liteeth/gateware/liteeth_core.v\" \
    smartnic/rtl/udp_sha_app.sv smartnic/rtl/sha_link_master.sv smartnic/rtl/smartnic_echo.sv \
    smartnic/rtl/smartnic_echo_hx8k.sv; \
    $merkle_parameters \
    synth_ice40 -top smartnic_echo_hx8k -json \"$output_dir/echo.json\""

nextpnr-ice40 --hx8k --package ct256 \
    --json "$output_dir/echo.json" --pcf smartnic/constraints/echo-hx8k.pcf \
    --pre-pack smartnic/constraints/echo-hx8k-clocks.py \
    --report "$output_dir/timing.json" --asc "$output_dir/echo.asc"

icepack "$output_dir/echo.asc" "$output_dir/echo.bin"
printf 'Echo bitstream: %s/echo.bin\n' "$output_dir"
