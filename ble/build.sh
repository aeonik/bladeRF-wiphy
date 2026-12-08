#!/usr/bin/env bash
# Run inside a Quartus Lite Nios II command shell, as for the upstream build.
set -euo pipefail
if [[ $# != 1 ]]; then
    echo "Usage: $0 OUTPUT_DIRECTORY" >&2
    exit 2
fi
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$1"
out=$(cd "$1" && pwd)
work=$(mktemp -d "$out/build.XXXXXXXX")
echo "Building in $work"
git clone --no-checkout https://github.com/Nuand/bladeRF.git "$work/bladeRF"
cd "$work/bladeRF"
git checkout --detach 73ce750b117cff1f8025e0ca5ae0e06debeb62a5
git apply "$here/platform.patch"
rtl=hdl/fpga/platforms/bladerf-micro/vhdl/ble
mkdir -p "$rtl"
cp "$here"/ble_{lane,rx,tx}.vhd "$rtl/"
python3 "$here/beacon.py" > "$rtl/ble_beacon_rom.vhd"
cd hdl/quartus
./build_bladerf.sh -b bladeRF-micro -s A9 -r hosted -l full
cp work/bladerf-micro-A9-hosted/output_files/hosted.rbf "$out/ble37xA9.rbf"
echo "Image: $out/ble37xA9.rbf"
