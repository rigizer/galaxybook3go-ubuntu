#!/usr/bin/env python3
"""Set a Bluetooth controller's public address over the raw mgmt socket.

Why this exists instead of one btmgmt call
------------------------------------------
A wcn6750 with no address in NVM comes up HCI_UNCONFIGURED. The kernel
announces that controller with MGMT_EV_UNCONF_INDEX_ADDED (0x001d), NOT
MGMT_EV_INDEX_ADDED (0x0004) -- see net/bluetooth/hci_sync.c, where
HCI_UNCONFIGURED also sets HCI_RAW, which is the "RAW" hciconfig prints.

bluez's `btmgmt --index N` reads the CONFIGURED index list, does not find the
controller, prints "Waiting for index N to appear" and blocks on epoll_wait
for an event that will never arrive. Every subcommand hung the same way --
including `power off`, which has nothing to do with being unconfigured. Three
calls x a 10 s timeout was 30 s of the boot, and the address was never set.

The irony is that MGMT_OP_SET_PUBLIC_ADDRESS is explicitly flagged
HCI_MGMT_UNCONFIGURED in net/bluetooth/mgmt.c -- the kernel was always willing.
Only the client-side index gate stood in the way. So talk to the kernel
directly; there is no index list to get wrong.

On success the kernel clears HCI_UNCONFIGURED, sets HCI_CONFIG and queues a
power-on itself, so we do not need to power-cycle around this.
"""

import ctypes
import ctypes.util
import os
import socket
import struct
import sys
import time

AF_BLUETOOTH = 31
BTPROTO_HCI = 1
HCI_DEV_NONE = 0xFFFF
HCI_CHANNEL_CONTROL = 3

# 0x0036, verified against include/net/bluetooth/mgmt.h:488. This was
# 0x0015 -- which is MGMT_OP_GET_CONNECTIONS (mgmt.h:238). Sent with
# index 0xffff the kernel would have answered INVALID_INDEX, the index
# list would have come back empty every iteration, and the script would
# have spun 30 seconds and reported "no unconfigured controller" --
# a second plausible-but-wrong failure queued up behind the first.
MGMT_OP_READ_UNCONF_INDEX_LIST = 0x0036
MGMT_OP_SET_PUBLIC_ADDRESS = 0x0039
MGMT_EV_CMD_COMPLETE = 0x0001
MGMT_EV_CMD_STATUS = 0x0002

MGMT_STATUS = {
    0x00: "success", 0x01: "unknown command", 0x02: "not connected",
    0x03: "failed", 0x04: "connect failed", 0x05: "authentication failed",
    0x06: "not paired", 0x07: "no resources", 0x08: "timeout",
    0x09: "already connected", 0x0A: "busy", 0x0B: "rejected",
    0x0C: "not supported", 0x0D: "invalid params", 0x0E: "disconnected",
    0x0F: "not powered", 0x10: "cancelled", 0x11: "invalid index",
}


def open_mgmt():
    """Open and bind the mgmt control socket.

    socket.bind() CANNOT be used here, and the failure is not obvious.
    CPython's socketmodule.c parses a BTPROTO_HCI address with

        PyArg_ParseTuple(args, "H", &dev)        /* <= 3.13 */
        PyArg_ParseTuple(args, "H|H", &dev, &ch) /* 3.14+   */

    so on 3.13 and earlier hci_channel is memset to 0 and cannot be set at
    all. Three ways to get this wrong, and I found the first one:

      * bytes            -> OSError("bind(): wrong format")   <- what happened
      * (dev, channel)   -> same error on <= 3.13
      * (dev,)           -> SUCCEEDS, binding HCI_CHANNEL_RAW instead of
                            HCI_CHANNEL_CONTROL. Silently the wrong socket.

    The last one is why this does not try socket.bind() first and fall back:
    a version-dependent path that can succeed incorrectly is worse than one
    that always takes the same road. bind(2) through ctypes is the same code
    on every Python, and the six bytes are ours.

    struct sockaddr_hci { sa_family_t hci_family; unsigned short hci_dev;
                          unsigned short hci_channel; }
    sa_family_t is unsigned short on Linux, so 3 x u16, no padding, on every
    ABI including ARM64.
    """
    s = socket.socket(AF_BLUETOOTH, socket.SOCK_RAW, BTPROTO_HCI)

    sa = struct.pack("<HHH", AF_BLUETOOTH, HCI_DEV_NONE, HCI_CHANNEL_CONTROL)
    libc = ctypes.CDLL(ctypes.util.find_library("c") or "libc.so.6",
                       use_errno=True)
    libc.bind.argtypes = (ctypes.c_int, ctypes.c_char_p, ctypes.c_uint32)
    libc.bind.restype = ctypes.c_int
    if libc.bind(s.fileno(), sa, len(sa)) != 0:
        err = ctypes.get_errno()
        s.close()
        raise OSError(err, "bind(AF_BLUETOOTH, HCI_CHANNEL_CONTROL): %s"
                           % os.strerror(err))

    s.settimeout(5.0)
    return s


def request(sock, opcode, index, payload=b""):
    """Send one command and return (status, data) for its completion."""
    sock.send(struct.pack("<HHH", opcode, index, len(payload)) + payload)
    deadline = time.time() + 5.0
    while time.time() < deadline:
        try:
            pkt = sock.recv(1024)
        except socket.timeout:
            break
        if len(pkt) < 6:
            continue
        ev, _idx, plen = struct.unpack("<HHH", pkt[:6])
        body = pkt[6:6 + plen]
        # Unsolicited events (index added, class changed, ...) arrive on this
        # socket too. Only the completion whose opcode matches is ours.
        if ev == MGMT_EV_CMD_COMPLETE and len(body) >= 3:
            got_op, status = struct.unpack("<HB", body[:3])
            if got_op == opcode:
                return status, body[3:]
        elif ev == MGMT_EV_CMD_STATUS and len(body) >= 3:
            got_op, status = struct.unpack("<HB", body[:3])
            if got_op == opcode:
                return status, b""
    return None, b""


def unconfigured_indices(sock):
    status, data = request(sock, MGMT_OP_READ_UNCONF_INDEX_LIST, HCI_DEV_NONE)
    if status != 0x00 or len(data) < 2:
        return []
    (count,) = struct.unpack("<H", data[:2])
    return list(struct.unpack("<%dH" % count, data[2:2 + count * 2]))


def main():
    if len(sys.argv) != 2:
        print("usage: book3go-setaddr.py AA:BB:CC:DD:EE:FF", file=sys.stderr)
        return 2

    text = sys.argv[1].strip()
    parts = text.split(":")
    if len(parts) != 6:
        print("bad address: %r" % text, file=sys.stderr)
        return 2
    try:
        octets = [int(p, 16) for p in parts]
    except ValueError:
        print("bad address: %r" % text, file=sys.stderr)
        return 2
    if any(o < 0 or o > 255 for o in octets):
        print("bad address: %r" % text, file=sys.stderr)
        return 2
    # bdaddr_t is little-endian on the wire: XX:XX:XX:XX:XX:XX goes out as
    # XX XX XX XX XX XX. Getting this backwards yields a controller that comes
    # up "working" with a mirrored address, which is worse than failing.
    payload = bytes(reversed(octets))

    try:
        sock = open_mgmt()
    except OSError as e:
        print("cannot open mgmt socket: %s" % e, file=sys.stderr)
        return 1

    # The QCA firmware handshake finishes ~1.3 s after hci0 appears in sysfs.
    # Poll the unconfigured index list rather than racing it.
    index = None
    for _ in range(30):
        idx = unconfigured_indices(sock)
        if idx:
            index = idx[0]
            break
        time.sleep(1.0)

    if index is None:
        print("no unconfigured controller appeared", file=sys.stderr)
        return 1

    print("unconfigured controller: index %d" % index)
    status, _ = request(sock, MGMT_OP_SET_PUBLIC_ADDRESS, index, payload)
    if status == 0x00:
        print("set public address %s on index %d" % (text.upper(), index))
        return 0

    print("set_public_address failed: %s" %
          MGMT_STATUS.get(status, "status 0x%02x" % (status if status is not None else 0xFF)),
          file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
