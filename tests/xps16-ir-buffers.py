#!/usr/bin/env python3
"""On the XPS: can another process reach the infrared camera's capture buffers while
ir-camera streams? The security review of 2026-11-25 left this open (CLAUDE.md, 10.1).

Opens every /dev/video* the user may open and, for some seconds, asks each for buffer 0
(VIDIOC_QUERYBUF), maps it, and writes 16 bytes into it. Run it as the user while the
reader streams, which the face check starts without root:

    tests/xps16-ir-buffers.py 9 &  sleep 0.5; PAM_USER=$USER /usr/libexec/katze/katze-face-check

Result on 2026-12-08: it can (docs/status/xps16-da16260.md)."""
import fcntl, glob, mmap, os, struct, sys, time

VIDIOC_QUERYBUF = 0xC0585609
CAPTURE, MMAP = 1, 1
seconds = float(sys.argv[1]) if len(sys.argv) > 1 else 8

fds = {}
for path in sorted(glob.glob("/dev/video*"), key=lambda p: int(p[10:])):
    try:
        fds[path] = os.open(path, os.O_RDWR | os.O_NONBLOCK)
    except OSError as e:
        print(f"{path}: cannot open: {e.strerror}")
print(f"opened {len(fds)} nodes")

seen = {}
end = time.monotonic() + seconds
while time.monotonic() < end:
    for path, fd in fds.items():
        if path in seen:
            continue
        buf = bytearray(88)
        struct.pack_into("II", buf, 0, 0, CAPTURE)
        struct.pack_into("I", buf, 60, MMAP)
        try:
            fcntl.ioctl(fd, VIDIOC_QUERYBUF, buf)
        except OSError:
            continue
        offset, = struct.unpack_from("I", buf, 64)
        length, = struct.unpack_from("I", buf, 72)
        result = [f"QUERYBUF ok: offset {offset}, length {length}"]
        for name, prot in (("read", mmap.PROT_READ), ("read+write", mmap.PROT_READ | mmap.PROT_WRITE)):
            try:
                m = mmap.mmap(fd, length, mmap.MAP_SHARED, prot, offset=offset)
            except OSError as e:
                result.append(f"mmap {name}: refused ({e.strerror})")
                continue
            result.append(f"mmap {name}: MAPPED")
            if prot & mmap.PROT_WRITE:
                time.sleep(0.3)  # let some frames through
                before = bytes(m[:16])
                m[:16] = b"\xff" * 16
                result.append(f"wrote 16 bytes; before {before.hex()}, after {bytes(m[:16]).hex()}")
                nonzero = sum(1 for b in m[:4096] if b)
                result.append(f"{nonzero} of the first 4096 bytes are not zero (frame data visible)")
            m.close()
        seen[path] = result
    time.sleep(0.02)

if not seen:
    print("no node answered VIDIOC_QUERYBUF: nothing was streaming, or the buffers are out of reach")
for path, result in seen.items():
    print(path)
    for line in result:
        print("   ", line)
