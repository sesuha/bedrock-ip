#!/usr/bin/env python3
"""Send random bytes to echo_top and check that they come back.

Usage: echo_test.py PORT [COUNT]      e.g. echo_test.py COM5 10000
Needs pyserial: pip install pyserial
"""

import random
import sys

import serial

CHUNK = 256


def main():
    port = sys.argv[1]
    count = int(sys.argv[2]) if len(sys.argv) > 2 else 10_000
    data = random.randbytes(count)
    with serial.Serial(port, 115_200, timeout=2) as link:
        link.reset_input_buffer()
        for start in range(0, count, CHUNK):
            sent = data[start:start + CHUNK]
            link.write(sent)
            got = link.read(len(sent))
            if got != sent:
                sys.exit(f"mismatch near byte {start}: sent {sent.hex()}, got {got.hex()}")
    print(f"{count} bytes echoed correctly")


if __name__ == "__main__":
    main()
