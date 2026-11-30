"""Durasi video MP4, MOV, dan WebM tanpa ffmpeg.

File dibaca dari disk dengan seek, tidak pernah dimuat utuh ke memori.

* MP4 dan MOV (ISO BMFF / QuickTime): kotak `moov` > `mvhd` berisi skala
  waktu dan durasi. Kotak `moov` boleh ada di akhir file (umum di rekaman HP).
* WebM (Matroska): `Segment` > `Info` > `Duration` dan `TimecodeScale`.
  Rekaman browser (MediaRecorder) sering tanpa `Duration`, jadi kalau tidak
  ada, durasinya dihitung dari cap waktu blok terakhir di `Cluster`.

Mengembalikan detik (float), atau `None` kalau tidak bisa dibaca.
"""

import struct
from pathlib import Path

# ---- MP4 / MOV


def _read_box_header(handle, end):
    """(tipe, posisi isi, posisi akhir) kotak berikutnya, atau None."""
    start = handle.tell()
    if start + 8 > end:
        return None
    header = handle.read(8)
    if len(header) < 8:
        return None
    size, kind = struct.unpack(">I4s", header)
    body = start + 8
    if size == 1:
        large = handle.read(8)
        if len(large) < 8:
            return None
        size = struct.unpack(">Q", large)[0]
        body += 8
    elif size == 0:
        size = end - start
    if size < body - start:
        return None
    return kind, body, start + size


def _find_box(handle, start, end, kind):
    handle.seek(start)
    while True:
        box = _read_box_header(handle, end)
        if box is None:
            return None
        found, body, box_end = box
        if found == kind:
            return body, box_end
        if box_end > end:
            return None
        handle.seek(box_end)


def mp4_duration(path: Path) -> float | None:
    with open(path, "rb") as handle:
        handle.seek(0, 2)
        size = handle.tell()
        moov = _find_box(handle, 0, size, b"moov")
        if moov is None:
            return None
        mvhd = _find_box(handle, moov[0], moov[1], b"mvhd")
        if mvhd is None:
            return None
        handle.seek(mvhd[0])
        version = handle.read(4)[:1]
        if version == b"\x01":
            data = handle.read(28)
            if len(data) < 28:
                return None
            timescale, duration = struct.unpack(">16xIQ", data)
        else:
            data = handle.read(16)
            if len(data) < 16:
                return None
            timescale, duration = struct.unpack(">8xII", data)
    if not timescale or duration in (0, 0xFFFFFFFF, 0xFFFFFFFFFFFFFFFF):
        return None
    return duration / timescale


# ---- WebM

EBML = 0x1A45DFA3
DOCTYPE = 0x4282
SEGMENT = 0x18538067
INFO = 0x1549A966
TIMECODE_SCALE = 0x2AD7B1
DURATION = 0x4489
CLUSTER = 0x1F43B675
CLUSTER_TIMECODE = 0xE7
SIMPLE_BLOCK = 0xA3
BLOCK_GROUP = 0xA0
BLOCK = 0xA1
# Elemen yang isinya ditelusuri, bukan dilompati.
_MASTERS = {SEGMENT, INFO, CLUSTER, BLOCK_GROUP}


def _vint(handle, keep_marker):
    """Bilangan panjang variabel EBML. (nilai, tidak diketahui) atau None."""
    first = handle.read(1)
    if not first:
        return None
    byte = first[0]
    length = 1
    mask = 0x80
    while length <= 8 and not byte & mask:
        mask >>= 1
        length += 1
    if length > 8:
        return None
    rest = handle.read(length - 1)
    if len(rest) < length - 1:
        return None
    value = byte if keep_marker else byte & (mask - 1)
    all_ones = (byte & (mask - 1)) == mask - 1
    for extra in rest:
        value = (value << 8) | extra
        all_ones = all_ones and extra == 0xFF
    return value, (not keep_marker and all_ones)


def _uint(data: bytes) -> int:
    return int.from_bytes(data, "big") if data else 0


def webm_duration(path: Path) -> float | None:
    scale = 1_000_000  # nanodetik per tick, bawaan Matroska
    declared = None
    cluster_time = 0
    last_tick = None
    with open(path, "rb") as handle:
        handle.seek(0, 2)
        size = handle.tell()
        handle.seek(0)
        header = _vint(handle, keep_marker=True)
        if header is None or header[0] != EBML:
            return None
        ebml_size = _vint(handle, keep_marker=False)
        if ebml_size is None or ebml_size[1]:
            return None
        ebml_end = handle.tell() + ebml_size[0]
        doc_type = b""
        while handle.tell() < ebml_end:
            element = _vint(handle, keep_marker=True)
            length = _vint(handle, keep_marker=False)
            if element is None or length is None:
                return None
            data = handle.read(length[0])
            if element[0] == DOCTYPE:
                doc_type = data
        if doc_type.rstrip(b"\x00") != b"webm":
            return None
        handle.seek(ebml_end)
        # Penelusuran datar: elemen induk dimasuki, sisanya dilompati.
        while handle.tell() < size:
            element = _vint(handle, keep_marker=True)
            length = _vint(handle, keep_marker=False)
            if element is None or length is None:
                break
            element_id = element[0]
            body = handle.tell()
            if element_id in _MASTERS:
                continue
            if length[1]:
                break  # ukuran tidak diketahui di elemen non-induk
            end = body + length[0]
            if element_id == TIMECODE_SCALE:
                scale = _uint(handle.read(length[0])) or scale
            elif element_id == DURATION:
                data = handle.read(length[0])
                if len(data) == 4:
                    declared = struct.unpack(">f", data)[0]
                elif len(data) == 8:
                    declared = struct.unpack(">d", data)[0]
            elif element_id == CLUSTER_TIMECODE:
                cluster_time = _uint(handle.read(length[0]))
            elif element_id in (SIMPLE_BLOCK, BLOCK):
                track = _vint(handle, keep_marker=False)
                relative = handle.read(2)
                if track is not None and len(relative) == 2:
                    tick = cluster_time + struct.unpack(">h", relative)[0]
                    last_tick = tick if last_tick is None else max(last_tick, tick)
            handle.seek(end)
    if declared:
        return declared * scale / 1e9
    if last_tick is not None and last_tick > 0:
        return last_tick * scale / 1e9
    return None


def video_duration(path: Path, extension: str) -> float | None:
    """Durasi video dalam detik menurut jenis wadahnya."""
    try:
        if extension == "webm":
            return webm_duration(path)
        return mp4_duration(path)
    except (OSError, struct.error, ValueError):
        return None
