"""Materi video MP4, MOV, dan WebM: deteksi, durasi, transkrip, pemutaran.

File video contoh disusun byte demi byte (kotak MP4 dan elemen EBML), jadi tes
tidak butuh ffmpeg. Gemini selalu tiruan.
"""

import struct
from types import SimpleNamespace

import pytest

import ai_media
import file_formats
import main
from file_formats import UnsupportedFile, detect
from media_duration import mp4_duration, webm_duration
from test_material_files import fake_client, halaman, kelas, selesai, unggah, write  # noqa: F401

# ---- File contoh


def box(kind: bytes, body: bytes) -> bytes:
    return struct.pack(">I", 8 + len(body)) + kind + body


def mp4_bytes(seconds=2.0, brand=b"isom", moov_last=True, version=0):
    timescale = 1000
    duration = int(seconds * timescale)
    if version == 1:
        mvhd = b"\x01\x00\x00\x00" + struct.pack(">QQIQ", 0, 0, timescale, duration)
    else:
        mvhd = b"\x00\x00\x00\x00" + struct.pack(">IIII", 0, 0, timescale, duration)
    mvhd += b"\x00" * 80
    moov = box(b"moov", box(b"mvhd", mvhd))
    ftyp = box(b"ftyp", brand + b"\x00\x00\x02\x00" + brand)
    mdat = box(b"mdat", b"\x00" * 256)
    return ftyp + (mdat + moov if moov_last else moov + mdat)


def ebml_id(value: int) -> bytes:
    length = (value.bit_length() + 7) // 8
    return value.to_bytes(length, "big")


def ebml_size(size: int) -> bytes:
    # Selalu 8 byte: penanda 0x01 lalu 7 byte ukuran.
    return b"\x01" + size.to_bytes(7, "big")


def element(value: int, body: bytes) -> bytes:
    return ebml_id(value) + ebml_size(len(body)) + body


UNKNOWN = b"\x01\xff\xff\xff\xff\xff\xff\xff"


def webm_bytes(seconds=3.0, declared=True, doc_type=b"webm"):
    header = element(0x1A45DFA3, element(0x4282, doc_type))
    info_body = element(0x2AD7B1, (1_000_000).to_bytes(3, "big"))
    if declared:
        info_body += element(0x4489, struct.pack(">d", seconds * 1000))
    info = element(0x1549A966, info_body)
    # Dua cluster berukuran tak diketahui, seperti rekaman MediaRecorder.
    last_ms = int(seconds * 1000)
    block = lambda rel: element(0xA3, b"\x81" + struct.pack(">h", rel) + b"\x80" + b"\x00" * 8)
    first = ebml_id(0x1F43B675) + UNKNOWN + element(0xE7, b"\x00") + block(0) + block(500)
    second = (
        ebml_id(0x1F43B675)
        + UNKNOWN
        + element(0xE7, (last_ms - 1000).to_bytes(4, "big"))
        + block(1000)
    )
    segment = ebml_id(0x18538067) + UNKNOWN + info + first + second
    return header + segment


# ---- Deteksi dan durasi


@pytest.mark.parametrize(
    ("data", "name", "content_type", "extension"),
    [
        (mp4_bytes(), "film.mp4", "video/mp4", "mp4"),
        (mp4_bytes(brand=b"mp42"), "film.mp4", "video/mp4", "mp4"),
        (mp4_bytes(brand=b"qt  "), "film.mov", "video/quicktime", "mov"),
        (webm_bytes(), "film.webm", "video/webm", "webm"),
    ],
    ids=["mp4", "mp42", "mov", "webm"],
)
def test_video_dikenali_dari_isi(write, data, name, content_type, extension):
    detected = detect(write(data, name), name)
    assert (detected.kind, detected.content_type, detected.extension) == (
        "video",
        content_type,
        extension,
    )


def test_m4a_tetap_audio(write):
    detected = detect(write(mp4_bytes(), "suara.m4a"), "suara.m4a")
    assert detected.kind == "audio"


def test_mkv_ditolak_dengan_pesan_jelas(write):
    with pytest.raises(UnsupportedFile, match="mkv tidak didukung"):
        detect(write(webm_bytes(doc_type=b"matroska"), "a.mkv"), "a.mkv")


@pytest.mark.parametrize("moov_last", [True, False])
@pytest.mark.parametrize("version", [0, 1])
def test_durasi_mp4(write, moov_last, version):
    path = write(mp4_bytes(125.5, moov_last=moov_last, version=version), "a.mp4")
    assert mp4_duration(path) == pytest.approx(125.5)


def test_durasi_webm_dari_info_dan_dari_cluster(write):
    assert webm_duration(write(webm_bytes(7.0), "a.webm")) == pytest.approx(7.0)
    # Tanpa Duration: dari cap waktu blok terakhir.
    assert webm_duration(write(webm_bytes(7.0, declared=False), "b.webm")) == pytest.approx(7.0)


def test_durasi_tidak_terbaca(write):
    assert mp4_duration(write(box(b"ftyp", b"isom"), "a.mp4")) is None
    assert webm_duration(write(b"bukan webm", "a.webm")) is None


# ---- Endpoint


def test_video_ditranskrip_dan_bisa_diputar(client, kelas, monkeypatch):
    seen = {}

    def fake_transcribe(path, mime_type):
        seen["mime"] = mime_type
        seen["exists"] = path.exists()
        return "Selamat pagi.\n\nHari ini kita belajar pecahan."

    monkeypatch.setattr(main, "transcribe_audio", fake_transcribe)
    material_id, status = selesai(client, unggah(client, kelas, "kelas.mp4", mp4_bytes(90)))
    assert status["status"] == "ready", status
    assert status["source_type"] == "video"
    assert seen == {"mime": "video/mp4", "exists": True}
    assert halaman(kelas, material_id) == [
        ("Transkrip", "Selamat pagi.\nHari ini kita belajar pecahan.")
    ]
    material = next(m for m in kelas.db["materials"] if m["id"] == material_id)
    assert material["audio_duration_seconds"] == 90
    assert material["source_path"].endswith("/source.mp4")
    # File asli di bucket material-files dengan jenis video.
    assert ("material-files", material["source_path"]) in kelas.storage.files

    sections = client.get(f"/materials/{material_id}/sections").json()["material"]
    assert sections["source_type"] == "video"
    assert sections["has_audio"] is True
    assert sections["media_type"] == "video"
    played = client.get(f"/materials/{material_id}/audio")
    assert played.status_code == 200, played.text
    assert played.json()["media_type"] == "video"
    assert played.json()["duration_seconds"] == 90


def test_video_tanpa_ucapan(client, kelas, monkeypatch):
    monkeypatch.setattr(main, "transcribe_audio", lambda *_: "(tidak ada ucapan)")
    material_id, _ = selesai(client, unggah(client, kelas, "a.webm", webm_bytes(4)))
    assert halaman(kelas, material_id) == [("Transkrip", "Video ini tidak berisi ucapan.")]


def test_video_lebih_dari_15_menit_ditolak(client, kelas):
    response = unggah(client, kelas, "panjang.mp4", mp4_bytes(16 * 60))
    assert response.status_code == 413
    assert "Video terlalu panjang (16 menit)" in response.json()["detail"]
    assert not [m for m in kelas.db["materials"] if m.get("source_type") == "video"]


def test_video_tanpa_durasi_ditolak(client, kelas):
    broken = box(b"ftyp", b"isom\x00\x00\x02\x00isom") + box(b"mdat", b"\x00" * 64)
    response = unggah(client, kelas, "rusak.mp4", broken)
    assert response.status_code == 400
    assert "Durasi video tidak bisa dibaca" in response.json()["detail"]


def test_video_terlalu_besar_ditolak(client, kelas, monkeypatch):
    monkeypatch.setitem(file_formats.MAX_BYTES, "video", 100)
    response = unggah(client, kelas, "besar.mp4", mp4_bytes())
    assert response.status_code == 413
    assert "Ukuran file video maksimal" in response.json()["detail"]


# ---- Gemini


def test_transkrip_video_lewat_files_api(tmp_path, monkeypatch):
    path = tmp_path / "a.mov"
    path.write_bytes(mp4_bytes(brand=b"qt  "))
    captured = {}

    def generate(model, contents, config=None):
        captured["contents"] = contents
        captured["config"] = config
        return SimpleNamespace(text="Halo kelas.")

    client, files = fake_client(["PROCESSING", "ACTIVE"], generate)
    monkeypatch.setattr(ai_media, "gemini_client", lambda: client)
    monkeypatch.setattr(ai_media, "FILE_POLL_SECONDS", 0)

    assert ai_media.transcribe_audio(path, "video/quicktime") == "Halo kelas."
    # MOV dikirim ke Gemini sebagai video/mov.
    assert files.uploaded == [
        (str(path), {"mime_type": "video/mov", "display_name": "aprevo-video"})
    ]
    assert captured["contents"][1] == ai_media.VIDEO_PROMPT
    assert captured["config"] == {"media_resolution": "MEDIA_RESOLUTION_LOW"}
    assert files.deleted == ["files/abc"]
