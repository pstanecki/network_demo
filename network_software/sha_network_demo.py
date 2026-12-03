#!/usr/bin/env python3
"""PC tools for the two-FPGA packet authentication demo.
Python 3.9+, standard library only.

Planned hardware path:
    PC Ethernet -> LAN8720 -> networking FPGA -> byte-wide bus -> SHA FPGA
The networking FPGA buffers each packet, coordinates HMAC using the SHA
FPGA, and returns a diagnostic acceptance result over the same Ethernet link.

Run in two terminals:
    python3 sha_network_demo.py mock
    python3 sha_network_demo.py ping
    python3 sha_network_demo.py telemetry

Later, replace localhost with the networking FPGA's Ethernet address:
    python3 sha_network_demo.py ping --host 192.168.50.2

The mock receiver uses your PC's CPU. Its timings are simulator timings.
The binary UDP protocol below is a proposed demo protocol for future firmware
and RTL. The networking FPGA must implement this proposed packet format.
This script does not implement the existing byte-wide chip interface or
replay protection. The mock simulates both FPGAs on the PC.

WIRE FORMAT, VERSION 1
All protocol integers are unsigned big-endian. Each UDP datagram starts with
10 bytes: magic b'NSHA' (4), version 1 (1), opcode (1), request ID (4).
Replies echo the request ID and set bit 7 of the opcode. Port defaults to 5005.

PING, opcode 1: request and response bodies contain the same arbitrary bytes.
TELEMETRY, opcode 3: request body is payload[0..1400], tag[32]. Tag is
    HMAC-SHA256(key, entire_10_byte_header || payload). Response body:
    accepted u8 (0/1), payload_bytes u32. Rejected packets receive diagnostic
    acknowledgements here; this is a verification demo endpoint.

Payloads are random test bytes. Every Nth packet can have its tag corrupted
after signing to exercise rejection. Request IDs correlate diagnostic replies;
they are not anti-replay sequence numbers. Responses are not authenticated.
There are no automatic retries; a timeout ends this functional test.
One packet is sent and acknowledged at a time. This is a correctness and
round-trip latency test, not a saturation-throughput benchmark.
The default key is public demo data and must match receiver configuration.

References:
    https://www.rfc-editor.org/rfc/rfc4231.html
    https://docs.python.org/3/library/socket.html
"""

import argparse
import hmac
import math
import secrets
import socket
import struct
import sys
import time


HEADER = struct.Struct("!4sBBI")
TELEMETRY_REPLY = struct.Struct("!BI")
PING, TELEMETRY = 1, 3
MAX_PAYLOAD = 1400
DEMO_KEY = "0b" * 20


def decode_packet(packet):
    if len(packet) < HEADER.size:
        raise ValueError("datagram is shorter than the protocol header")
    magic, version, opcode, request_id = HEADER.unpack_from(packet)
    if magic != b"NSHA" or version != 1:
        raise ValueError("incorrect magic or unsupported protocol version")
    return opcode, request_id, packet[HEADER.size:]


def hex_bytes(value, name):
    try:
        result = bytes.fromhex(value)
    except ValueError as error:
        raise ValueError(f"{name} must be hexadecimal") from error
    return result


def simulate_request(packet, key):
    opcode, request_id, body = decode_packet(packet)
    if opcode == PING:
        response = body
    elif opcode == TELEMETRY:
        if not 32 <= len(body) <= MAX_PAYLOAD + 32:
            raise ValueError("telemetry body must be payload followed by a 32-byte tag")
        payload, tag = body[:-32], body[-32:]
        expected = hmac.digest(key, packet[:-32], "sha256")
        accepted = hmac.compare_digest(tag, expected)
        response = TELEMETRY_REPLY.pack(accepted, len(payload))
    else:
        raise ValueError("unsupported request opcode")
    return HEADER.pack(b"NSHA", 1, opcode | 0x80, request_id) + response


def exchange(sock, opcode, body, timeout, key=None, corrupt=False):
    request_id = secrets.randbits(32)
    packet = HEADER.pack(b"NSHA", 1, opcode, request_id) + body
    if key is not None:
        tag = hmac.digest(key, packet, "sha256")
        if corrupt:
            tag = bytes([tag[0] ^ 1]) + tag[1:]
        packet += tag
    begin = time.perf_counter()
    deadline = begin + timeout
    sock.send(packet)
    while True:
        remaining = deadline - time.perf_counter()
        if remaining <= 0:
            raise TimeoutError("no matching reply; check address, port, and receiver")
        sock.settimeout(remaining)
        try:
            response = sock.recv(65535)
        except socket.timeout as error:
            raise TimeoutError("no matching reply; check address, port, and receiver") from error
        try:
            response_op, response_id, response_body = decode_packet(response)
        except ValueError:
            continue
        if response_op == opcode | 0x80 and response_id == request_id:
            return response_body, time.perf_counter() - begin


def run_mock(args):
    key = hex_bytes(args.key_hex, "key")
    if not key:
        raise ValueError("key must contain at least one byte")
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind((args.bind, args.port))
        print(f"CPU mock listening on {args.bind}:{args.port}. Ctrl+C to stop.", flush=True)
        while True:
            packet, peer = sock.recvfrom(65535)
            try:
                response = simulate_request(packet, key)
            except ValueError as error:
                print(f"Ignored malformed request from {peer}: {error}", flush=True)
                continue
            sock.sendto(response, peer)


def run_ping(args, sock):
    payload = b"sha demo link check"
    reply, elapsed = exchange(sock, PING, payload, args.timeout)
    if reply != payload:
        raise ValueError("ping response does not match")
    print(f"Ping OK, round trip {elapsed * 1000:.3f} ms")


def run_telemetry(args, sock):
    if not 1 <= args.count < 2**32:
        raise ValueError("packet count must be 1..4294967295")
    if not 0 <= args.size <= MAX_PAYLOAD or args.corrupt_every < 0:
        raise ValueError("size must be 0..1400 and corrupt-every must be nonnegative")
    key = hex_bytes(args.key_hex, "key")
    if not key:
        raise ValueError("key must contain at least one byte")
    accepted_count = 0
    rejected_count = 0
    begin = time.perf_counter()
    for index in range(1, args.count + 1):
        corrupt = args.corrupt_every > 0 and index % args.corrupt_every == 0
        payload = secrets.token_bytes(args.size)
        reply, elapsed = exchange(sock, TELEMETRY, payload, args.timeout, key, corrupt)
        if len(reply) != TELEMETRY_REPLY.size:
            raise ValueError("telemetry response has the wrong length")
        accepted, size = TELEMETRY_REPLY.unpack(reply)
        if accepted not in (0, 1) or size != len(payload):
            raise ValueError("invalid telemetry response")
        if bool(accepted) == corrupt:
            raise ValueError(f"packet {index}: unexpected tag verification result")
        if accepted:
            accepted_count += 1
        else:
            rejected_count += 1
        print(f"Packet {index}: {'accepted' if accepted else 'rejected'}, {elapsed * 1000:.3f} ms")
    elapsed = time.perf_counter() - begin
    print(f"PASS: {accepted_count} accepted, {rejected_count} rejected, {elapsed:.3f} s")
    print("Sequential functional test. Use a separate pipelined sender for saturation measurements.")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    mock = commands.add_parser("mock", help="simulate the receiver on a PC")
    mock.add_argument("--bind", default="127.0.0.1")
    mock.add_argument("--port", type=int, default=5005)
    mock.add_argument("--key-hex", default=DEMO_KEY)
    for name in ("ping", "telemetry"):
        command = commands.add_parser(name)
        command.add_argument("--host", default="127.0.0.1")
        command.add_argument("--port", type=int, default=5005)
        command.add_argument("--timeout", type=float, default=10.0)
        if name == "telemetry":
            command.add_argument("--key-hex", default=DEMO_KEY)
            command.add_argument("--count", type=int, default=20)
            command.add_argument("--size", type=int, default=1280)
            command.add_argument("--corrupt-every", type=int, default=5)
    args = parser.parse_args()
    try:
        if not 1 <= args.port <= 65535:
            raise ValueError("port must be between 1 and 65535")
        if args.command == "mock":
            run_mock(args)
        else:
            if not math.isfinite(args.timeout) or args.timeout <= 0:
                raise ValueError("timeout must be positive and finite")
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
                sock.connect((args.host, args.port))
                {"ping": run_ping, "telemetry": run_telemetry}[args.command](args, sock)
    except KeyboardInterrupt:
        return 130
    except (OSError, ValueError) as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
