"""Measure a 3.3 V clock on GP20 using MicroPython on an RP2040 Pico.

GP20 is physical header pin 26. Connect the source ground to Pico GND.
Run on the Pico through its USB REPL.
"""

import os
import time

from machine import Pin, mem32


CLOCKS = 0x40008000
CLK_REF_CTRL = CLOCKS + 0x30
CLK_REF_DIV = CLOCKS + 0x34
FC0_REF_KHZ = CLOCKS + 0x80
FC0_MIN_KHZ = CLOCKS + 0x84
FC0_MAX_KHZ = CLOCKS + 0x88
FC0_INTERVAL = CLOCKS + 0x90
FC0_SRC = CLOCKS + 0x94
FC0_STATUS = CLOCKS + 0x98
FC0_RESULT = CLOCKS + 0x9C
FC0_DONE = 1 << 4
FC0_RUNNING = 1 << 8
FC0_DIED = 1 << 28
SRC_XOSC = 5
SRC_GPIN0 = 6
GPIO20_CTRL = 0x400140A4
GPIO_FUNC_CLOCK = 8


def measure_khz(source):
    deadline = time.ticks_add(time.ticks_ms(), 100)
    while mem32[FC0_STATUS] & FC0_RUNNING:
        if time.ticks_diff(deadline, time.ticks_ms()) <= 0:
            raise RuntimeError("Pico frequency counter is busy")
        time.sleep_ms(1)

    mem32[FC0_REF_KHZ] = 12000
    mem32[FC0_INTERVAL] = 10
    mem32[FC0_MIN_KHZ] = 0
    mem32[FC0_MAX_KHZ] = 0x1FFFFFF
    mem32[FC0_SRC] = source
    try:
        deadline = time.ticks_add(time.ticks_ms(), 100)
        while time.ticks_diff(deadline, time.ticks_ms()) > 0:
            status = mem32[FC0_STATUS]
            if status & FC0_DIED:
                return None
            if status & FC0_DONE:
                # The result contains kHz with five fractional bits.
                return (mem32[FC0_RESULT] & 0x3FFFFFFF) / 32
            time.sleep_ms(1)
        return None
    finally:
        mem32[FC0_SRC] = 0


def main():
    if "RP2040" not in os.uname().machine:
        raise RuntimeError("Use this script on an RP2040 Pico or Pico W")
    if (mem32[CLK_REF_CTRL] & 3) != 2 or ((mem32[CLK_REF_DIV] >> 8) & 3) != 1:
        raise RuntimeError("Expected the Pico's undivided 12 MHz crystal as clk_ref")

    crystal_khz = measure_khz(SRC_XOSC)
    if crystal_khz is None or not 11900 <= crystal_khz <= 12100:
        raise RuntimeError("Pico frequency counter self-test failed: %s kHz" % crystal_khz)
    print("Pico reference: %.3f MHz" % (crystal_khz / 1000))

    # The weak pull-down keeps an unplugged input from floating.
    clock_input = Pin(20, Pin.IN, Pin.PULL_DOWN)
    mem32[GPIO20_CTRL] = GPIO_FUNC_CLOCK
    try:
        for _ in range(3):
            measured = measure_khz(SRC_GPIN0)
            if measured is None or measured == 0:
                print("GP20: no clock detected")
            else:
                print("GP20: %.3f MHz" % (measured / 1000))
            time.sleep_ms(200)
    finally:
        clock_input.init(Pin.IN, Pin.PULL_DOWN)


main()
