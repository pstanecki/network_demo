Smart Network Interface Controller with SHA-256 acceleration for HMAC Authentication

This is a project involving two separate piece of hardware. The Hash Accelerator performs the SHA-256 algorithm in accordance with NIST specifications. The SmartNIC performs other basic networking functions on UDP telemetry, streamed via ethernet.

We are using the open source core LiteEth for ethernet functionality on our SmartNIC. We are also using a LAN 8720 PHY module, which supplies a 50 MHz RMII reference clock, and the LiteEth core meets timing for a 40 MHz system clock, so this composes our current configuration.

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
