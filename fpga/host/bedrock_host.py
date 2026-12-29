"""Register access over a serial port, for the bedrock_uart_axil_bridge protocol.

encode_* and decode_* are plain functions with no I/O, so the simulation in
tb/test_regs_top.py runs exactly the code that talks to the board.
"""

STATUS = {0: "OKAY", 1: "EXOKAY", 2: "SLVERR", 3: "DECERR"}
WRITE_REPLY = 1  # bytes
READ_REPLY = 5


class BusError(Exception):
    """The register block refused the access."""


def encode_write(addr, data):
    return b"W" + bytes([addr]) + data.to_bytes(4, "little")


def encode_read(addr):
    return b"R" + bytes([addr])


def _check(reply, length, what):
    if len(reply) != length:
        raise TimeoutError(f"{what}: got {len(reply)} of {length} reply bytes")
    if reply[0]:
        raise BusError(f"{what}: {STATUS.get(reply[0], hex(reply[0]))}")


def decode_write(reply, addr):
    _check(reply, WRITE_REPLY, f"write to {addr:#04x}")


def decode_read(reply, addr):
    # A refused read still sends five bytes, so the two ends stay in step.
    _check(reply, READ_REPLY, f"read from {addr:#04x}")
    return int.from_bytes(reply[1:], "little")


class RegisterPort:
    """Registers behind any object with write(bytes) and read(count) -> bytes."""

    def __init__(self, serial):
        self.serial = serial

    def write(self, addr, data):
        self.serial.write(encode_write(addr, data))
        decode_write(self.serial.read(WRITE_REPLY), addr)

    def read(self, addr):
        self.serial.write(encode_read(addr))
        return decode_read(self.serial.read(READ_REPLY), addr)
