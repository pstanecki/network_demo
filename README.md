Smart Network Interface Controller with SHA-256 acceleration for HMAC Authentication

This is a project involving two separate piece of hardware. The Hash Accelerator performs the SHA-256 algorithm in accordance with NIST specifications. The SmartNIC performs other basic networking functions on UDP telemetry, streamed via ethernet.

We are using the open source core LiteEth for ethernet functionality on our SmartNIC. We are also using a LAN 8720 PHY module, which supplies a 50 MHz RMII reference clock, and the LiteEth core meets timing for a 40 MHz system clock, so this composes our current configuration.
