# Fixed-channel Bluetooth LE on the bladeRF 2.0 micro xA9

This FPGA image receives legacy LE 1M advertising-channel PDUs and transmits a non-connectable advertisement named `bladeRF`. Both directions use channel 37 (2402 MHz), RX1 or TX1, and 4 MS/s. RX and beacon transmission can be exercised separately. Each host command triggers one beacon. This prototype uses fixed symbol sampling phases and has no hopping, connection scheduler, or Bluetooth HCI.

## Run on hardware

Use a libbladeRF build with `BLADERF_FORMAT_PACKET_META`, its matching bladeRF-cli, and the BLE image. From the root of this repository, compile the host tool and identify your xA9.

```sh
cc -std=c11 -O2 -Wall -Wextra ble/ble37.c $(pkg-config --cflags --libs libbladeRF) -o /tmp/ble37
bladeRF-cli -p
```

Set the device selector to the serial printed for the xA9. Load the image into volatile FPGA memory and receive five CRC-verified packets. Each line contains the two-byte advertising PDU header followed by its payload, in wire octet order. A receive call times out after five seconds without a packet.

```sh
device='libusb:serial=YOUR_XA9_SERIAL'
bladeRF-cli -d "$device" -l ./ble37xA9.rbf
/tmp/ble37 "$device" rx 5
```

To exercise TX, listen on channel 37 with another BLE receiver, then send 20 beacons. Look for the local name `bladeRF`, static random address `C2:00:00:00:00:37`, and PDU type `ADV_NONCONN_IND`.

```sh
/tmp/ble37 "$device" beacon 20
```

The host spaces requests approximately 105 ms apart. Restore normal SDR operation by loading your previous xA9 image with the same `-l` option.

## Build and simulate

Run the build in the upstream bladeRF Nios II command shell with Quartus Prime Lite 20.1.1, Cyclone V device support, Git, and Python 3. The script checks out a pinned Nuand platform into a new build directory, applies the BLE top-level wiring, generates the transmit ROM, and writes the image to the output directory. The full Quartus reports are in the printed build directory. [Nuand HDL build instructions](https://github.com/Nuand/bladeRF/blob/73ce750b117cff1f8025e0ca5ae0e06debeb62a5/hdl/README.md)

```sh
ble/build.sh /tmp/ble37-build
```

Run the PHY tests with GHDL (VHDL-2008) and Python 3.10 or later.

```sh
python3 ble/tests/test_ble37.py
```

## Packet path

* **RX.** The sign of the cross product between complex samples one symbol apart estimates the transmitted bit. Four candidate sampling phases independently look for the advertising access address, dewhiten the PDU, and check its 24-bit CRC. The first valid result is emitted once. If the host FIFO cannot accept a complete packet at that point, it is dropped.
* **RX record.** The first 32-bit word is `0x424C2500 | pdu_size`, followed by the PDU, four octets per little-endian word. The last word uses zero padding. The access address and CRC are consumed in the FPGA.
* **TX.** A packet-mode USB command ending in `0x37454C42` plays one precomputed Gaussian FSK waveform. The ROM generator constructs the PDU, adds the CRC, whitens it for channel 37, and shapes the samples with BT = 0.5. The TX port returns to zero I/Q between commands.
