"""Tests of the disk builder, fpga/build/make_disk.py.

Run with:  python3 -m pytest fpga/test/disk

The expected bytes are worked out here from the format in fpga/disk-and-menu.md, without using
the builder's own code.
"""

import random
import subprocess
import sys
from pathlib import Path

import pytest

FPGA = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(FPGA / "build"))
import make_disk as builder  # noqa: E402

LABEL = b"\x01\x00COOP128 DISK 1  " + b"\xFF" * 14


def run(*args):
    return subprocess.run([sys.executable, str(FPGA / "build/make_disk.py"), *map(str, args)],
                          capture_output=True, text=True)


def test_empty_disk_is_only_a_label():
    assert builder.make_disk([]) == LABEL + b"\xFF" * (4096 - 32)


def test_directory_entry():
    image = builder.make_disk([("hello", 0x0412, bytes([1, 2, 255]))])
    assert image[32:64] == (b"\x01\x01hello           " + b"\x12\x04" + b"\x12\x04" + b"\x03\x00\x00" + b"\x01\x00"
                            + crc16(bytes([1, 2, 255])).to_bytes(2, "little") + b"\xFF\xFF\xFF")
    assert image[64:4096] == b"\xFF" * (4096 - 64)
    assert image[4096:] == bytes([1, 2, 255]) + b"\xFF" * 4093


def test_files_start_on_blocks():
    rng = random.Random(1)
    sizes = [1, 4095, 4096, 4097, 0x7C00]       # the last fills $0400-$7FFF
    programs = [(f"p{size}", 0x0400, rng.randbytes(size)) for size in sizes]
    image = builder.make_disk(programs)
    block = 1
    for i, (_, _, data) in enumerate(programs):
        item = image[32 * (i + 1):32 * (i + 2)]
        assert int.from_bytes(item[25:27], "little") == block
        assert int.from_bytes(item[22:25], "little") == len(data)
        blocks = (len(data) + 4095) // 4096
        area = image[block * 4096:(block + blocks) * 4096]
        assert area == data + b"\xFF" * (blocks * 4096 - len(data))
        block += blocks
    assert len(image) == block * 4096


def crc16(data):
    """The checksum as disk-and-menu.md describes it, one bit at a time."""
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = (crc << 1 ^ (0x1021 if crc & 0x8000 else 0)) & 0xFFFF
    return crc


def test_checksum():
    assert builder.checksum(b"123456789") == b"\xB1\x29"       # the standard check value, $29B1
    data = random.Random(2).randbytes(3000)
    assert int.from_bytes(builder.checksum(data), "little") == crc16(data)


def test_checksum_catches_pages_in_the_wrong_order():
    a, b = bytes(range(256)), bytes(reversed(range(256)))
    assert builder.checksum(a + b) != builder.checksum(b + a)


@pytest.mark.parametrize("load, size, fits", [
    (0x0400, 1, True), (0x03FF, 1, False), (0x7FFF, 1, True), (0x7FFF, 2, False), (0x8000, 1, False),
    (0x0400, 0x7C00, True), (0x0400, 0x7C01, False)])
def test_program_area(load, size, fits):
    if fits:
        builder.make_disk([("p", load, bytes(size))])
    else:
        with pytest.raises(builder.DiskError, match=r"must be within \$0400-\$7FFF"):
            builder.make_disk([("p", load, bytes(size))])


@pytest.mark.parametrize("name, ok", [("a", True), ("sixteen_letters_", True), ("seventeen_letters", False),
                                      ("", False), ("two words", False), ("caf\u00e9", False), ("tab\t", False)])
def test_names(name, ok):
    if ok:
        assert builder.make_disk([(name, 0x0400, b"x")])[34:50] == name.encode().ljust(16)
    else:
        with pytest.raises(builder.DiskError):
            builder.make_disk([(name, 0x0400, b"x")])


def test_duplicate_names_and_empty_programs_are_refused():
    with pytest.raises(builder.DiskError, match="two programs"):
        builder.make_disk([("Hello", 0x0400, b"x"), ("hello", 0x0400, b"y")])
    with pytest.raises(builder.DiskError, match="empty"):
        builder.make_disk([("p", 0x0400, b"")])


def test_directory_and_disk_limits(monkeypatch):
    programs = [(f"p{i}", 0x0400, b"x") for i in range(127)]
    image = builder.make_disk(programs)
    assert image[127 * 32:127 * 32 + 6] == b"\x01\x01p126"
    with pytest.raises(builder.DiskError, match="127"):
        builder.make_disk(programs + [("last", 0x0400, b"x")])
    # 127 full-size programs still fit in 4 MB, so try a smaller disk
    monkeypatch.setattr(builder, "DISK_SIZE", 3 * 4096)
    builder.make_disk(programs[:2])
    with pytest.raises(builder.DiskError, match="flash holds"):
        builder.make_disk(programs[:3])


def test_building_from_a_list(tmp_path):
    (tmp_path / "sub").mkdir()
    (tmp_path / "sub/one.asm").write_text("  .org $0400\n  .include \"part.inc\"\n  rts\n")
    (tmp_path / "sub/part.inc").write_text("  lda #$42\n")
    (tmp_path / "two.asm").write_text("  .org $2000\n  nop\n  .org $2004\n  rts\n")
    (tmp_path / "disk.txt").write_text("; a comment\n\none  sub/one.asm  ; another\ntwo  two.asm\n")
    output = tmp_path / "new/disk.bin"
    result = run(tmp_path / "disk.txt", "-o", output)
    assert result.returncode == 0, result.stderr
    image = output.read_bytes()
    assert image[:32] == LABEL
    assert image[50:54] == b"\x00\x04\x00\x04" and image[4096:4099] == b"\xA9\x42\x60"
    assert image[82:86] == b"\x00\x20\x00\x20" and image[8192:8197] == b"\xEA\x00\x00\x00\x60"

    listing = run("--list", output)
    assert listing.returncode == 0 and "2 files" in listing.stdout
    broken = bytearray(image)
    broken[4097] ^= 1
    output.write_bytes(broken)
    listing = run("--list", output)
    assert listing.returncode == 1 and listing.stdout.count("BAD") == 1
    output.write_bytes(b"\xFF" * 8192)
    listing = run("--list", output)
    assert listing.returncode == 1 and "not a COOP128 disk" in listing.stderr


@pytest.mark.parametrize("text, message", [
    ("p\n", "line 1"), ("p a b\n", "line 1"), ("p missing.asm\n", "no such file"),
    ("p bad.asm\n", "doesn't assemble"), (f"p {FPGA}/programs/uart_a.asm\n", "must be within")])
def test_errors_leave_no_disk(tmp_path, text, message):
    (tmp_path / "bad.asm").write_text("  .org $0400\n  lda nothing\n")
    (tmp_path / "disk.txt").write_text(text)
    output = tmp_path / "disk.bin"
    output.write_bytes(b"old")
    result = run(tmp_path / "disk.txt", "-o", output)
    assert result.returncode == 1 and message in result.stderr
    assert not output.exists()


def test_the_repository_disk_builds(tmp_path):
    result = run("-o", tmp_path / "disk.bin")
    assert result.returncode == 0, result.stderr
