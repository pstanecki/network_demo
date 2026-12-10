# SmartNIC Merkle verification demo handoff

Continue from a working two-FPGA Ethernet demo. The next deliverable is a live side-by-side benchmark that shows how much less data a verifier must receive and hash to authenticate **one selected block** of a large, untrusted dataset when it already has a trusted Merkle root. The demonstration should make the difference visible with actual timings and byte counts, then show that changing one byte causes a hardware rejection.

The immediate path is **A: full-dataset SHA-256 on the host** and **B: hardware Merkle verification over Ethernet**. Add a software Merkle control to separate the algorithmic gain from the cost of using the FPGA. If both panels must run on the FPGAs, the full-dataset panel needs a new streaming SHA mode. The terminal versus GUI decision is still open. Linux verified boot is a later application.

## What the current hardware can receive

| Limit | Current value |
| --- | --- |
| Ethernet link | 100 Mb/s over the Waveshare LAN8720 PHY. RMII uses two bits per 50 MHz tick in each direction. |
| SmartNIC UDP application | Up to **1,472 bytes of UDP payload per datagram**, with one request in flight. |
| Raw SHA request over UDP | Up to **1,462 message bytes** after the ten-byte application header. Each request starts a fresh SHA-256 calculation. |
| Direct inter-FPGA SHA request | A 16-bit length encodes at most **65,535 message bytes** per transaction. The UDP application limit governs host requests. |
| Merkle verification | One **256-byte block** per request. At depth 20, the tree commits to **1,048,576 blocks or 256 MiB**, and the SmartNIC receives **910 UDP payload bytes** for one block. |

The 910 bytes are 256 bytes of block data, 640 bytes of sibling hashes, a four-byte block index, and a ten-byte application header. Verifying every block would require a larger workload. The present image can authenticate one chosen block of the 256 MiB dataset from its proof.

## Measured results and calculated workload

| Measurement | Result |
| --- | --- |
| Hardware Merkle depth-20 UDP round trip | **2.29 ms median**, 2.24–2.62 ms range, for 240 accepted proofs in the final 60 repeat runs. The host timer covers send to matched reply. |
| SmartNIC processing counter for those proofs | **83,446–83,494 cycles** at 39.75 MHz, about **2.10 ms**. It runs from receipt of the last request byte through the verdict and includes both inter-FPGA transactions and accelerator work. |
| Host full SHA-256 over 1 MiB in RAM | **0.232 ms median**. |
| Host full SHA-256 over 16 MiB in RAM | **4.021 ms median**. |
| Host full SHA-256 over 256 MiB in RAM | **63.704 ms median**, 63.076–67.439 ms range. |
| Host depth-20 proof calculation from a precomputed proof | **5.618 µs median** per proof. |

The host measurements used the same deterministic data as the hardware fixture on an Intel Core Ultra 9 288V with Python 3.14.10 and OpenSSL 3.5.10. The full-hash test ran nine timed repetitions per size after preparing the input and trusted flat digest. It timed SHA-256 and the digest comparison, with data resident in RAM. The software proof test ran nine batches of 2,000 root reconstructions and comparisons. Dataset generation, disk I/O, and proof creation were outside those timed intervals. A prior host run built the depth-20 tree and extracted three proofs in **1.422 s**, a separate setup measurement.

For a remote verifier on this 100 Mb/s link, transmitting the 256 MiB of dataset bytes alone has a **21.47 s theoretical lower bound** from bytes × 8 ÷ link rate. Ethernet framing, packet handling, and hashing add time. The current RTL has no measured full-dataset hardware runtime. The 63.704 ms figure is a measured local CPU baseline, and the 2.29 ms figure is a measured networked hardware operation. Label both paths explicitly in the demo.

| Work to authenticate one block from a 256 MiB dataset | Full-dataset SHA-256 | Depth-20 Merkle proof |
| --- | ---: | ---: |
| Dataset data and proof bytes needed by verifier | 268,435,456 | 896 |
| Bytes sent for the actual Merkle request, including index and application header | Depends on full-data transport framing | 910 |
| SHA-256 compression operations | 4,194,305 | 45 |
| Verification complexity in number of dataset blocks | O(N) | O(log N) |

The Merkle path makes 21 SHA-256 requests. The 257-byte leaf input takes five compression operations and each of the twenty 65-byte parent inputs takes two. The comparison yields about **93,207× fewer compression operations** and **99.99966% fewer bytes** when comparing the full dataset to the actual 910-byte proof request. These ratios describe work and request size. Use the observed wall-clock timings for performance claims.

## Hardware and tests already completed

- The laptop sends UDP to the SmartNIC at `192.168.50.2:5005` from a dedicated Ethernet adapter configured as `192.168.50.1/24`. The Waveshare PHY runs at 100 Mb/s. The SmartNIC orchestrates SHA-256 on a second iCE40 HX8K FPGA and compares the resulting root in hardware.
- The SmartNIC boots its Merkle image in **FLASH** mode on a USB charger and powers the Waveshare. The SHA FPGA is in **CRAM** mode on laptop USB and needs an SRAM reload after unplugging. The Ethernet adapter uses the other laptop port. The boards share GPIO ground. Both USB programming interfaces enumerate with the same FTDI VID and PID, so identify the plugged-in board by the physical USB cable before programming it.
- Working RMII pins on the SmartNIC are `left[0]` R5 for REF_CLK, `left[4]` F14 for CRS_DV, `right[3]` K1 for RXD0, `right[4]` M2 for RXD1, `left[1]` R2 for TXD0, `left[2]` P15 for TXD1, and `left[3]` M16 for TX_EN. Short direct wires and shared ground were important during bring-up.
- The inter-FPGA link sends a byte per handshake. The two data buses each have eight bits and the link also has chip select, strobe, and acknowledgment. The earlier Pico demo uses a four-bit variant and a different image.
- Hardware accepted **307 valid proofs** across indices **0, 431766, and 1048575** and rejected **230 invalid proofs**. The invalid cases included 77 one-byte block mutations, 77 wrong-index requests, and 76 truncated proofs. The test also replayed a valid proof after the failures.
- The SmartNIC now filters the SHA acknowledgment to reject short pulses observed during investigation of duplicate digest bytes. After that change, **300 raw SHA requests matched Python**. One wrong-index stress case returned a reconstructed root that differed from Python and still gave the correct rejection. All 60 later repeat runs matched the expected roots and verdicts. RTL tests covered false acknowledgment rejection, multiblock hashing, timeout recovery, backpressure, and Merkle verdicts.
- The fitted depth-20 image used **5,658 of 7,680 logic cells** and **6 of 32 block RAMs**. It passed both the SmartNIC system-clock and 50 MHz RMII timing constraints.

## Suggested live comparison

1. **Prepare once.** Generate the dataset, its trusted flat SHA-256 digest, its Merkle tree, and a proof for a block picked by the operator. Provision the Merkle root independently of the untrusted request. Label preparation time separately from verification time.
2. **Panel A · Full dataset.** Read every chunk and feed it into a single incremental SHA-256 context. Compare the final digest to the trusted flat digest. Show bytes hashed against dataset size, elapsed time, and verdict. Remeasure this path with the same chunking and data source the demo uses.
3. **Panel B · Merkle proof.** Send the selected block and its proof over UDP. Show block index, request bytes, the returned hash count and cycle count, UDP round trip, and the hardware verdict. Resend after flipping one byte and leaving the proof and trusted root intact, then resend the original to show recovery.
4. **Compare measured results.** For each mode, record dataset size, actual bytes read or sent, min/median/p95 latency, sample count, and failures or retries. Use separate labels for LAN request bytes and locally hashed bytes. Measure the software proof control with the same trusted root. Plot latency and bytes versus dataset size, with a log scale if helpful.

A split terminal is a practical first version. Use a real progress counter on the full-data path and let the Merkle panel finish at its measured time. The current reply supplies only the total completed SHA request count and elapsed cycles. A per-level animation can be shown as an illustration after the result. Live FPGA traversal, SHA-core-only cycles, and separate Ethernet and GPIO timing would need additional instrumentation. A GUI can reuse the same host benchmark and event data.

Recommended sizes are **1 MiB, 16 MiB, and 256 MiB**, corresponding to Merkle depths **12, 16, and 20** with 256-byte blocks. The current RTL fixes both root and depth at build time, so each dataset uses its own SmartNIC image. Build and test each image ahead of the demo, or implement trusted root selection as separate work. The existing hardware measurement covers depth 20.

## Full-dataset SHA on the same hardware

A true hardware-to-hardware comparison needs one continuous SHA-256 context across multiple UDP datagrams. The current request protocol starts a new hash for each datagram, and releasing the inter-FPGA chip select resets the target transaction. Hashing chunks independently and concatenating their digest values produces a different commitment from one SHA-256 of the full dataset.

A streaming implementation needs start, ordered data, and finalize operations with a transfer identifier, a length that can represent the entire dataset, flow control, and handling for loss, duplication, timeout, and abort. The SHA link, byte endpoint, and preprocessor must retain the chaining state and total length across chunks and apply SHA padding once. Test empty input, SHA block boundaries, UDP chunk boundaries, and recovery from missing or duplicate chunks before timing 256 MiB. This is the main optional RTL extension after the host benchmark and dashboard.

## Repository and reproduction

The tested Merkle implementation is in `/home/pastan/network_demo` on `main` at commit `e52ec6e` (`merkle proof verification`). The SmartNIC application is in `smartnic/rtl/udp_sha_app.sv`. Its clocked board wrapper and RMII pins are in `smartnic/rtl/smartnic_echo_hx8k.sv` and `smartnic/constraints/echo-hx8k.pcf`. The byte link is in `smartnic/rtl/sha_link_master.sv` and `sha_accelerator/rtl/sha_link_target.sv`. Tests are in `smartnic/tb/udp_sha_app_tb.sv` and `smartnic/tb/sha_link_tb.sv`. `docs/smartnic_progress.md` and `network_software/sha_network_demo.py` describe earlier bring-up or HMAC work. Use the README and current RTL for the Merkle endpoint.

The tested depth-20 fixture generates block `i` as `hashlib.shake_256(b"smartnic-merkle-bench-v1" + i.to_bytes(4, "big")).digest(256)`. Siblings are sent leaf to root. Hash a leaf as `SHA256(0x00 || block)`, and a parent as `SHA256(0x01 || left || right)`. Consume index bits least significant first. The flat digest is a separate trusted commitment over the concatenated dataset bytes.

```text
Depth-20 trusted Merkle root
febc9cde88108fda8082c805472b6ab83c1f430ac8008f4a0741d6e442e7cbf0

Trusted flat SHA-256 digest of the same 256 MiB dataset
6db5e87fcaf866627ccbb9354a8ff86d8f2e2409098fe8ba45de50febb7b15bc
```

```bash
MERKLE_ROOT=febc9cde88108fda8082c805472b6ab83c1f430ac8008f4a0741d6e442e7cbf0 \
MERKLE_DEPTH=20 bash smartnic/scripts/build_echo.sh build/merkle
```

The UDP header is Python `struct.Struct("!4sBBI")` with magic `NSHA`, version 1, opcode, and request ID. Opcodes are `0x01` echo, `0x02` raw SHA, and `0x04` Merkle. A Merkle body contains the big-endian four-byte index, block bytes, and sibling bytes. The reply sets the opcode high bit and copies the request ID. SHA and Merkle replies use `struct.Struct("!BBI32s")` after the header for status, completed hash count, processing cycles, and digest. Status values are 0 success, 1 root mismatch, 2 malformed or disabled, and 3 SHA link timeout. Send one request at a time.

The original bench files are temporary and may be absent in a different environment. If they are available on this laptop, the proof generator and verifier are in `/tmp/smartnic-merkle-hardware.SXh3mS/check_merkle.py`, with `proofs.json` and `build-filtered/echo.bin` beside them. The SHA board wrapper, pin constraints, and built image are in `/tmp/sha-link-hx8k.hpR6LF/` as `sha_link_hx8k.sv`, `sha_link_hx8k.pcf`, and `sha_link_hx8k.bin`. The wrapper instantiates the default byte-wide target with its 12 MHz J3 clock and a two-cycle startup reset.

| Inter-FPGA direction | SmartNIC header | SHA FPGA header |
| --- | --- | --- |
| Request byte, bit 0 through bit 7 | `ss0[0:7]` | `pb[0:7]` |
| Digest byte, bit 0 through bit 7 | `pb[0:7]` | `ss0[0:7]` |
| Chip select and strobe from SmartNIC | `ss1[0]`, `ss1[1]` | `pb[8]`, `pb[9]` |
| Acknowledgment from SHA FPGA | `pb[8]` | `ss1[0]` |

The bench Ethernet adapter was disconnected when the host-only measurements above were collected. On the next hardware session, re-establish the bench address, verify UDP echo and a raw SHA vector, then run a known valid proof and the one-byte tamper case before collecting dashboard data.
