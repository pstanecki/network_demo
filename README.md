Smart Network Interface Controller with SHA-256 acceleration

This is a project involving two separate piece of hardware. The Hash Accelerator performs the SHA-256 algorithm in accordance with NIST specifications. The SmartNIC performs other basic networking functions on UDP telemetry, streamed via ethernet.

We are using the open source core LiteEth for ethernet functionality on our SmartNIC. We are also using a LAN 8720 PHY module, which supplies a 50 MHz RMII reference clock, and the LiteEth core meets timing for a 40 MHz system clock, so this composes our current configuration.

## SmartNIC SHA and Merkle verification

The SmartNIC listens on UDP port 5005 at 192.168.50.2. The HX8K build uses
the bench RMII pin assignments in [echo-hx8k.pcf](smartnic/constraints/echo-hx8k.pcf).
The SHA commands use the byte-wide link to a `sha_link_target` on the accelerator
FPGA. The Pico image below uses the four-bit variant of that link.

Build with `bash smartnic/scripts/build_echo.sh` for echo and raw SHA. To enable
Merkle verification, set both `MERKLE_ROOT` (a trusted 64-digit hexadecimal root)
and `MERKLE_DEPTH` (0–20) when building. The bitstream holds the root and depth.

```sh
MERKLE_ROOT="$trusted_root" MERKLE_DEPTH=20 bash smartnic/scripts/build_echo.sh build/merkle
```

Every request starts with `NSHA`, version byte 1, an opcode byte, and a four-byte
request ID in network byte order. Each reply copies that header and sets bit 7
of the opcode.

| Opcode | Request body | Reply body |
| --- | --- | --- |
| `0x01` echo | Arbitrary bytes | The same bytes |
| `0x02` SHA-256 | One message, up to 1462 bytes | Status, completed SHA requests, processing cycles, 32-byte digest |
| `0x04` Merkle proof | Four-byte block index, 256-byte block, one 32-byte sibling per level from leaf to root | Same fields, with the reconstructed root in the digest field |

Hash each leaf as `SHA256(0x00 || block)` and each parent as
`SHA256(0x01 || left || right)`. At each level, use the corresponding bit of
the index, least-significant bit first, to choose the block's side.

The status and completed-request count are one byte each. Processing cycles
are a four-byte big-endian count at the SmartNIC clock from the final request
byte through the result, excluding UDP transmission. Status values are 0 for
success, 1 for root mismatch, 2 for an invalid proof layout or disabled Merkle
verification, and 3 for a SHA link timeout. Bad request framing and unknown
opcodes are dropped. Send one request at a time.

## Pico SHA-256 demo

See the [setup and troubleshooting guide](docs/pico-sha-demo.md) for the complete demo instructions.

The Raspberry Pi Pico connects directly to the hash accelerator on the iCE40HX8K-CT256 with the ECE270 rev 2 breakout. Connect the boards with a shared ground and use 3.3 V GPIO. Match the bus bits in order.

| Pico GPIO | Pico header pins | FPGA breakout signal |
| --- | --- | --- |
| GP0–GP3 | 1, 2, 4, 5 | `pb[0]`–`pb[3]` (message nibbles, high nibble first) |
| GP8–GP11 | 11, 12, 14, 15 | `left[0]`–`left[3]` (digest nibbles, high nibble first) |
| GP16 | 21 | `pb[8]` (`CS_N`) |
| GP17 | 22 | `pb[9]` (`REQ`) |
| GP18 | 24 | `right[0]` (`ACK`) |
| GND | 23 | GND |

The FPGA image compensates for the breakout's inverted `pb` inputs. Releasing chip select resets the SHA transaction.

From the repository root, use Yosys, nextpnr-ice40, and IceStorm to build and load the Pico-specific FPGA image into SRAM. Reload the image after cycling FPGA power.

```sh
bash stars_pio/build_fpga.sh
iceprog -S -d i:0x0403:0x6010 stars_pio/.pio/fpga/sha_pico_hx8k.bin
```

Upload the Pico firmware and open the monitor. Use the Pico's USB serial port if it enumerates under a different name.

```sh
pio run -d stars_pio -t upload
pio device monitor -d stars_pio -p /dev/ttyACM0 -b 115200
```

The startup self-test should report `ALL PASSED` for the empty message, `abc`, and a 300-byte message. You can also type `abc` and press Enter at `sha256>` to compare the FPGA and Pico digests.

If `len_hi` times out, check that Pico GP16 is low and GP17 is high during the request. At the FPGA the breakout inverts those levels. Then check whether `ACK` rises at `right[0]` and reaches Pico GP18. The timeout log reports the levels sampled at the Pico.
