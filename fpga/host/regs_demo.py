#!/usr/bin/env python3
"""Exercise the registers in regs_top.

Usage: regs_demo.py PORT              e.g. regs_demo.py COM5
Needs pyserial: pip install pyserial
"""

import random
import sys
import time

import demo_regs as reg
import serial
from bedrock_host import BusError, RegisterPort


def main():
    with serial.Serial(sys.argv[1], 115_200, timeout=1) as link:
        link.reset_input_buffer()
        regs = RegisterPort(link)

        for _ in range(100):
            value = random.getrandbits(32)
            regs.write(reg.DEMO_SCRATCH_OFFSET, value)
            assert regs.read(reg.DEMO_SCRATCH_OFFSET) == value
        print("100 random values written to SCRATCH and read back")

        try:
            regs.read(0xFC)
            sys.exit("reading a missing register should have failed")
        except BusError as error:
            print(f"missing register refused, as it should be ({error})")

        print("walking the LEDs")
        for i in range(24):
            regs.write(reg.DEMO_LED_OFFSET, 1 << i % 6)
            time.sleep(0.08)

        regs.write(reg.DEMO_IRQ_OFFSET, reg.DEMO_IRQ_DONE_MASK)
        print("press the button within 5 seconds")
        for _ in range(50):
            if regs.read(reg.DEMO_IRQ_OFFSET) & reg.DEMO_IRQ_DONE_MASK:
                print("press seen in IRQ.done")
                break
            time.sleep(0.1)
        else:
            print("no press seen")


if __name__ == "__main__":
    main()
