#include <Arduino.h>
#include "hardware/gpio.h"
#include <stdint.h>
#include <string.h>

// ============================================================================
// Pin map (Pico GP -> FPGA, see sha_pico_hx8k.pcf)
//   GP0..GP3   -> pb[3:0]    data to FPGA, high nibble first
//   GP8..GP11  <- left[3:0]  data from FPGA, high nibble first
//   GP16       -> pb[8]      CS_N   (active low)
//   GP17       -> pb[9]      REQ
//   GP18       <- right[0]   ACK
//   GND        -- FPGA board GND (must be shared). Both sides are 3.3 V.
// ============================================================================
static constexpr uint32_t TO_SHA_MASK   = 0x0000000Fu; // GP0..GP3
static constexpr uint32_t FROM_SHA_MASK = 0x00000F00u; // GP8..GP11
static constexpr uint32_t PIN_CS_N      = 16;
static constexpr uint32_t PIN_REQ       = 17;
static constexpr uint32_t PIN_ACK       = 18;

static constexpr uint32_t HANDSHAKE_TIMEOUT_US = 200000; // 200 ms

// ============================================================================
// Minimal Software SHA-256 (FIPS 180-4) for on-device verification
// ============================================================================
namespace sw_sha256 {

static constexpr uint32_t K[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
};

static inline uint32_t rotr(uint32_t x, uint32_t n) {
    return (x >> n) | (x << (32 - n));
}

static void compress(uint32_t state[8], const uint8_t block[64]) {
    uint32_t w[64];
    for (int i = 0; i < 16; ++i) {
        w[i] = (uint32_t(block[i * 4]) << 24) |
               (uint32_t(block[i * 4 + 1]) << 16) |
               (uint32_t(block[i * 4 + 2]) << 8) |
               uint32_t(block[i * 4 + 3]);
    }
    for (int i = 16; i < 64; ++i) {
        uint32_t s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
        uint32_t s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }

    uint32_t a = state[0], b = state[1], c = state[2], d = state[3];
    uint32_t e = state[4], f = state[5], g = state[6], h = state[7];

    for (int i = 0; i < 64; ++i) {
        uint32_t S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        uint32_t ch = (e & f) ^ ((~e) & g);
        uint32_t temp1 = h + S1 + ch + K[i] + w[i];
        uint32_t S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t temp2 = S0 + maj;

        h = g; g = f; f = e; e = d + temp1;
        d = c; c = b; b = a; a = temp1 + temp2;
    }

    state[0] += a; state[1] += b; state[2] += c; state[3] += d;
    state[4] += e; state[5] += f; state[6] += g; state[7] += h;
}

void compute(const uint8_t *data, size_t len, uint8_t out[32]) {
    uint32_t state[8] = {
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
    };

    uint8_t block[64];
    size_t offset = 0;
    while (len - offset >= 64) {
        compress(state, data + offset);
        offset += 64;
    }

    size_t rem = len - offset;
    if (rem) memcpy(block, data + offset, rem);
    block[rem++] = 0x80;

    if (rem > 56) {
        memset(block + rem, 0, 64 - rem);
        compress(state, block);
        rem = 0;
    }
    memset(block + rem, 0, 56 - rem);

    uint64_t bit_len = uint64_t(len) * 8ULL;
    for (int i = 0; i < 8; ++i) {
        block[56 + i] = uint8_t(bit_len >> (56 - 8 * i));
    }
    compress(state, block);

    for (int i = 0; i < 8; ++i) {
        out[i * 4 + 0] = uint8_t(state[i] >> 24);
        out[i * 4 + 1] = uint8_t(state[i] >> 16);
        out[i * 4 + 2] = uint8_t(state[i] >> 8);
        out[i * 4 + 3] = uint8_t(state[i]);
    }
}

} // namespace sw_sha256

// ============================================================================
// FPGA 4-phase REQ/ACK link driver
//   write nibble: data on GP0..3, REQ=1, wait ACK=1, REQ=0, wait ACK=0
//   read nibble : REQ=1, wait ACK=1, sample GP8..11, REQ=0, wait ACK=0
// ============================================================================
static void init_link_pins() {
    constexpr uint32_t output_mask = TO_SHA_MASK | (1u << PIN_CS_N) |
                                    (1u << PIN_REQ);
    gpio_init_mask(output_mask | FROM_SHA_MASK | (1u << PIN_ACK));
    // Keep the link deselected while enabling the outputs.
    gpio_put_masked(output_mask, 1u << PIN_CS_N);
    gpio_set_dir_out_masked(output_mask);

    // Inputs from the FPGA: pull down so a missing/unprogrammed FPGA reads as 0
    gpio_pull_down(PIN_ACK);
    for (uint32_t p = 8; p <= 11; ++p) gpio_pull_down(p);
}

// Releasing CS aborts a partial request and resets the hash core.
static void reset_link() {
    gpio_put(PIN_REQ, 0);
    gpio_put(PIN_CS_N, 1);
    delayMicroseconds(20);
}

static bool wait_ack(bool expected, const char *stage) {
    uint32_t start = micros();
    while (gpio_get(PIN_ACK) != expected) {
        if (uint32_t(micros() - start) >= HANDSHAKE_TIMEOUT_US) {
            const uint32_t pins = gpio_get_all();
            reset_link();
            Serial.printf("  [TIMEOUT] %s waiting for ACK=%u "
                          "(GP16 CS_N=%u, GP17 REQ=%u, GP18 ACK=%u)\n",
                          stage, unsigned(expected), unsigned((pins >> PIN_CS_N) & 1),
                          unsigned((pins >> PIN_REQ) & 1), unsigned((pins >> PIN_ACK) & 1));
            return false;
        }
    }
    return true;
}

static bool write_nibble(uint8_t val, const char *stage) {
    gpio_put_masked(TO_SHA_MASK, val);
    delayMicroseconds(1);
    gpio_put(PIN_REQ, 1);
    if (!wait_ack(true, stage)) return false;
    gpio_put(PIN_REQ, 0);
    return wait_ack(false, stage);
}

static bool strobe_write(uint8_t val, const char *stage) {
    return write_nibble(val >> 4, stage) && write_nibble(val & 0x0F, stage);
}

static bool read_nibble(uint8_t &val, const char *stage) {
    gpio_put(PIN_REQ, 1);
    if (!wait_ack(true, stage)) return false;
    val = uint8_t((gpio_get_all() & FROM_SHA_MASK) >> 8);
    gpio_put(PIN_REQ, 0);
    return wait_ack(false, stage);
}

static bool strobe_read(uint8_t &val, const char *stage) {
    uint8_t high, low;
    if (!read_nibble(high, stage) || !read_nibble(low, stage)) return false;
    val = uint8_t((high << 4) | low);
    return true;
}

static bool fpga_sha256(const uint8_t *msg, uint16_t len, uint8_t digest[32]) {
    reset_link();
    if (!wait_ack(false, "idle-check")) return false;

    gpio_put(PIN_CS_N, 0);

    // 1. Big-endian 16-bit byte count
    if (!strobe_write(uint8_t(len >> 8), "len_hi")) return false;
    if (!strobe_write(uint8_t(len & 0xFF), "len_lo")) return false;

    // 2. Message payload bytes
    for (uint16_t i = 0; i < len; ++i) {
        if (!strobe_write(msg[i], "msg")) return false;
    }

    // 3. Read 32 digest bytes (MSB first). The first read waits for the hash.
    for (int i = 0; i < 32; ++i) {
        if (!strobe_read(digest[i], "digest")) return false;
    }

    gpio_put(PIN_REQ, 0);
    gpio_put(PIN_CS_N, 1);
    return true;
}

// ============================================================================
// Verification & Interactive Serial Console
// ============================================================================
static void print_hex(const uint8_t buf[32]) {
    for (int i = 0; i < 32; ++i) {
        Serial.printf("%02x", buf[i]);
    }
}

static bool run_test(const char *name, const uint8_t *payload, uint16_t len) {
    uint8_t hw[32] = {0};
    uint8_t sw[32] = {0};

    uint32_t t0 = micros();
    bool ok = fpga_sha256(payload, len, hw);
    uint32_t dt_us = micros() - t0;

    if (!ok) {
        Serial.printf("[ERR ] %-12s (%u B)\n", name, (unsigned)len);
        return false;
    }

    sw_sha256::compute(payload, len, sw);
    bool match = (memcmp(hw, sw, 32) == 0);
    Serial.printf("[%s] %-12s (%u B, %lu us)\n", match ? "PASS" : "FAIL", name,
                  (unsigned)len, (unsigned long)dt_us);
    if (!match) {
        Serial.print("  HW: "); print_hex(hw); Serial.println();
        Serial.print("  SW: "); print_hex(sw); Serial.println();
    }
    return match;
}

void setup() {
    init_link_pins();
    Serial.begin(115200);
    while (!Serial && millis() < 4000) {
        delay(10);
    }

    Serial.println("\n=== RP2040 <-> FPGA SHA-256 Demo (PlatformIO) ===");

    uint8_t seq300[300];
    for (int i = 0; i < 300; ++i) seq300[i] = uint8_t(i & 0xFF);

    bool all_ok = true;
    all_ok &= run_test("empty", nullptr, 0);
    all_ok &= run_test("abc", reinterpret_cast<const uint8_t *>("abc"), 3);
    all_ok &= run_test("300-bytes", seq300, 300);

    Serial.printf("Self-test summary: %s\n", all_ok ? "ALL PASSED" : "FAILED");
    Serial.println("\nType any text and press Enter to hash on FPGA:");
    Serial.print("sha256> ");
}

void loop() {
    static String line;
    while (Serial.available() > 0) {
        char c = static_cast<char>(Serial.read());
        if (c == '\r') continue;
        if (c == '\n') {
            uint8_t hw[32] = {0};
            uint8_t sw[32] = {0};
            const uint8_t *ptr = reinterpret_cast<const uint8_t *>(line.c_str());
            uint16_t len = static_cast<uint16_t>(line.length());

            uint32_t t0 = micros();
            bool ok = fpga_sha256(ptr, len, hw);
            uint32_t dt_us = micros() - t0;

            if (ok) {
                sw_sha256::compute(ptr, len, sw);
                bool match = (memcmp(hw, sw, 32) == 0);
                Serial.print("  FPGA: "); print_hex(hw); Serial.printf(" (%lu us)\n", (unsigned long)dt_us);
                Serial.print("  PICO: "); print_hex(sw); Serial.println();
                Serial.printf("  %s\n", match ? "MATCH" : "MISMATCH");
            }

            line = "";
            Serial.print("sha256> ");
        } else {
            line += c;
        }
    }
}
