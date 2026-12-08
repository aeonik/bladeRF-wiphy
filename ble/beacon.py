"""Generate the channel 37 beacon ROM (packed signed 12-bit I and Q)."""

import math

SPS = 4
# ADV_NONCONN_IND, static random address C2:00:00:00:00:37, complete local name.
PAYLOAD = bytes.fromhex("37 00 00 00 00 c2 02 01 06 08 09") + b"bladeRF"
PDU = bytes([0x42, len(PAYLOAD)]) + PAYLOAD


def bits(data):
    return [(byte >> i) & 1 for byte in data for i in range(8)]


def air_bits(pdu):
    body = bits(pdu)
    crc = 0x555555
    for bit in body:
        feedback = (crc >> 23) ^ bit
        crc = (crc << 1) & 0xFFFFFF
        if feedback:
            crc ^= 0x65B
    body += [(crc >> i) & 1 for i in reversed(range(24))]
    whiten = 0x40 | 37
    for i in range(len(body)):
        output = whiten & 1
        body[i] ^= output
        whiten = (whiten >> 1) ^ (0x44 if output else 0)
    return bits(bytes.fromhex("aa d6 be 89 8e")) + body


def waveform(symbols):
    # Unit-area Gaussian impulse, BT=0.5, with 4 samples per 1-us symbol.
    taps = [
        math.exp(-2 * (math.pi * 0.5 * n / SPS) ** 2 / math.log(2))
        for n in range(-2 * SPS, 2 * SPS + 1)
    ]
    levels = [2 * bit - 1 for bit in symbols for _ in range(SPS)]
    padded = [levels[0]] * (2 * SPS) + levels + [levels[-1]] * (2 * SPS)
    phase = 0.0
    for i in range(len(levels)):
        shaped = sum(w * v for w, v in zip(taps, padded[i : i + len(taps)]))
        phase += math.pi / (2 * SPS) * shaped / sum(taps)  # 250 kHz deviation
        yield round(1500 * math.cos(phase)), round(1500 * math.sin(phase))


if __name__ == "__main__":
    print("library ieee; use ieee.std_logic_1164.all;")
    print("package ble_beacon_rom is")
    print("  type iq_rom is array (natural range <>) of std_logic_vector(23 downto 0);")
    words = [f'x"{i & 4095:03x}{q & 4095:03x}"' for i, q in waveform(air_bits(PDU))]
    print("  constant beacon : iq_rom := (")
    print(
        ",\n".join(
            "    " + ", ".join(words[i : i + 8]) for i in range(0, len(words), 8)
        )
    )
    print("  );\nend package;")
