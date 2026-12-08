"""Run with Python 3 and GHDL on PATH. All build products go to a tempdir."""

import math
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from beacon import PDU, air_bits, bits, waveform


def record(pdu):
    words = [0x424C2500 | len(pdu)]
    words += [int.from_bytes(pdu[i : i + 4], "little") for i in range(0, len(pdu), 4)]
    return [
        f"{int(i == 0)}{int(i == len(words) - 1)} {word:08X}"
        for i, word in enumerate(words)
    ]


def fixtures(directory):
    # Bluetooth Core 5.4 Vol 6 Part C sections 4.1 and 4.2.1, adapted to
    # channel 37. Check the published CRC and whitening prefix independently.
    example = bytes.fromhex("42 09 a6 a5 a4 a3 a2 c1 01 02 03")
    plain = bits(example) + list(map(int, "101101010010110111010111"))
    white = [a ^ b for a, b in zip(plain, air_bits(example)[40:], strict=True)]
    prefix = "1011000101001011111010101000010110111100111001010110011000001101"
    assert white[:64] == list(map(int, prefix))
    assert white[7:] == [a ^ b for a, b in zip(white, white[4:])][: len(white) - 7]

    expected = record(PDU)  # actual FPGA transmitter is first in the testbench
    with (directory / "input.txt").open("w") as stream:

        def send(pdu, gap=40, error=False, space=1, offset=0, accepted=True):
            for _ in range(gap):
                print(0, 0, space, file=stream)
            air = air_bits(pdu)
            if error:
                air[-7] ^= 1
            for n, (i, q) in enumerate(waveform(air)):
                phase = 2 * math.pi * offset * n / 4_000_000
                print(
                    round(i * math.cos(phase) - q * math.sin(phase)),
                    round(i * math.sin(phase) + q * math.cos(phase)),
                    space,
                    file=stream,
                )
            for _ in range(12):
                print(0, 0, space, file=stream)
            if accepted:
                expected.extend(record(pdu))

        for phase in range(4):
            send(example, gap=40 + phase, offset=(-1) ** phase * 75000)
        send(PDU, error=True, accepted=False)
        send(PDU, space=0, accepted=False)
        send(bytes([0x42, 38]) + bytes(38), accepted=False)
        send(bytes([0x42, 6]) + bytes(range(6)))
        send(bytes([0x42, 37]) + bytes(range(37)))
        # Optional private captured samples for bench validation.
        if len(sys.argv) == 3:
            with open(sys.argv[1]) as source:
                for line in source:
                    print(line.strip(), 1, file=stream)
            for pdu in Path(sys.argv[2]).read_text().splitlines():
                expected.extend(record(bytes.fromhex(pdu)))
    return expected


def main():
    with tempfile.TemporaryDirectory() as temp:
        directory = Path(temp)
        expected = fixtures(directory)
        rom = directory / "ble_beacon_rom.vhd"
        with rom.open("w") as out:
            subprocess.run([sys.executable, ROOT / "beacon.py"], stdout=out, check=True)
        ghdl = os.environ.get("GHDL", "ghdl")
        sources = [
            rom,
            ROOT / "ble_tx.vhd",
            ROOT / "ble_lane.vhd",
            ROOT / "ble_rx.vhd",
            ROOT / "tests/ble37_tb.vhd",
        ]
        subprocess.run([ghdl, "-a", "--std=08", *sources], cwd=temp, check=True)
        subprocess.run(
            [
                ghdl,
                "--elab-run",
                "--std=08",
                "ble37_tb",
                "--assert-level=error",
                "--ieee-asserts=disable-at-0",
            ],
            cwd=temp,
            check=True,
        )
        actual = (directory / "output.txt").read_text().splitlines()
        assert actual == expected, (actual, expected)
        print(
            f"Matched {len(expected)} FIFO words including SOP, EOP, padding and CRC rejection."
        )


if __name__ == "__main__":
    main()
