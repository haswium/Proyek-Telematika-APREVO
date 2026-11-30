"""Gemini untuk foto (membaca teks dan mendeskripsikan gambar), audio, dan
video (transkrip suaranya). Modelnya sama dengan fitur AI lain
(`gemini_model`).

Audio dan video tidak pernah dimuat utuh ke memori atau dikirim inline: file
diunggah dari disk lewat Files API Gemini, dirujuk di prompt, lalu dihapus
dari Gemini setelah selesai (berhasil maupun gagal).
"""

import json
import logging
import time
from dataclasses import dataclass
from io import BytesIO
from pathlib import Path

from PIL import Image

from ai_client import MATH_FORMAT_RULES, gemini_client, gemini_model

logger = logging.getLogger(__name__)

# Gemini memproses file audio dan video dulu sebelum bisa dirujuk. Video
# 15 menit bisa butuh beberapa menit.
FILE_READY_TIMEOUT_SECONDS = 180
VIDEO_READY_TIMEOUT_SECONDS = 600
FILE_POLL_SECONDS = 2

# Jenis MIME yang dikenali Gemini, kalau berbeda dari yang disimpan di Storage.
GEMINI_MIME = {"video/quicktime": "video/mov"}

PHOTO_PROMPT = """Ini foto materi pelajaran, misalnya halaman buku, lembar kerja, atau
papan tulis. Hasilnya dibacakan screen reader untuk siswa tunanetra.

Kembalikan JSON dengan kunci:
- "title": judul yang tertulis di foto, atau judul singkat yang menggambarkan isinya
  (maksimal 8 kata).
- "lines": daftar baris teks yang tertulis di foto, urut seperti dibaca (atas ke bawah,
  kiri ke kanan). Satu paragraf satu baris. Subjudul diawali "## ". Butir daftar diawali
  "- ". Tulis persis seperti di foto, perbaiki hanya huruf yang jelas salah baca.
  Kosongkan kalau tidak ada tulisan.
- "description": deskripsi bagian visual yang penting untuk pelajaran (gambar, diagram,
  grafik, tabel, rumus yang digambar), singkat dan jelas, dalam bahasa Indonesia, tanpa
  menyebut warna. Jangan mengulang teks yang sudah ada di "lines". Isi "" kalau fotonya
  hanya tulisan.
- Rumus di foto (tulisan tangan maupun cetak) ikut ditulis di "lines" dengan format
  di bawah, termasuk pangkat, pecahan, akar, kurung, dan operatornya.

""" + MATH_FORMAT_RULES

# Rumus yang diucapkan ditulis dengan simbol supaya konsisten dengan materi
# lain dan dibacakan TalkBack dengan benar (lihat MATH_FORMAT_RULES).
_SPOKEN_MATH = """
Angka dan rumus yang diucapkan ditulis dengan angka dan simbol, tanpa mengubah
maknanya. Misalnya "x kuadrat ditambah satu sama dengan sepuluh" ditulis
"x² + 1 = 10", dan "setengah" dalam hitungan ditulis "1/2".

"""

AUDIO_PROMPT = """Buat transkrip lengkap rekaman ini untuk siswa tunanetra yang
membacanya dengan screen reader.

- Tulis kata demi kata dalam bahasa aslinya. Jangan meringkas, jangan menerjemahkan.
- Pisahkan paragraf dengan satu baris kosong setiap kali topik atau pembicara berganti.
- Kalau ada lebih dari satu pembicara, awali paragraf dengan "Pembicara 1:",
  "Pembicara 2:", dan seterusnya. Kalau hanya satu, jangan diberi label.
- Tanpa cap waktu, tanpa catatan tambahan, tanpa judul.
- Bunyi penting yang bukan ucapan boleh ditulis dalam kurung, misalnya (tepuk tangan).
- Kalau rekamannya tidak berisi ucapan, tulis persis: (tidak ada ucapan)
""" + _SPOKEN_MATH + MATH_FORMAT_RULES


VIDEO_PROMPT = """Ini video pelajaran. Buat transkrip lengkap suara (ucapan) di video
ini untuk siswa tunanetra yang membacanya dengan screen reader.

- Tulis kata demi kata dalam bahasa aslinya. Jangan meringkas, jangan menerjemahkan.
- Pisahkan paragraf dengan satu baris kosong setiap kali topik atau pembicara berganti.
- Kalau ada lebih dari satu pembicara, awali paragraf dengan "Pembicara 1:",
  "Pembicara 2:", dan seterusnya. Kalau hanya satu, jangan diberi label.
- Tanpa cap waktu, tanpa catatan tambahan, tanpa judul.
- Bunyi penting yang bukan ucapan boleh ditulis dalam kurung, misalnya (tepuk tangan).
- Kalau videonya tidak berisi ucapan, tulis persis: (tidak ada ucapan)
""" + _SPOKEN_MATH + MATH_FORMAT_RULES


def is_video(mime_type: str) -> bool:
    return mime_type.startswith("video/")


@dataclass
class PhotoReading:
    title: str
    lines: list[str]
    description: str


def _image_for_gemini(image_bytes: bytes):
    with Image.open(BytesIO(image_bytes)) as image:
        image.load()
        copy = image.convert("RGB") if image.mode not in ("RGB", "L") else image.copy()
    copy.thumbnail((2000, 2000))
    return copy


def read_photo(image_bytes: bytes) -> PhotoReading:
    """Teks di foto dan deskripsi bagian visualnya."""
    response = gemini_client().models.generate_content(
        model=gemini_model(),
        contents=[PHOTO_PROMPT, _image_for_gemini(image_bytes)],
        config={"response_mime_type": "application/json"},
    )
    try:
        data = json.loads(response.text or "")
    except json.JSONDecodeError as error:
        raise ValueError("Jawaban Gemini untuk foto bukan JSON") from error
    if not isinstance(data, dict):
        raise ValueError("Jawaban Gemini untuk foto tidak sesuai format")
    lines = data.get("lines") or []
    if not isinstance(lines, list):
        lines = [str(lines)]
    return PhotoReading(
        title=str(data.get("title") or "").strip(),
        lines=[str(line).strip() for line in lines if str(line).strip()],
        description=str(data.get("description") or "").strip(),
    )


def _wait_until_active(client, uploaded, timeout=FILE_READY_TIMEOUT_SECONDS):
    deadline = time.monotonic() + timeout
    current = uploaded
    while True:
        state = getattr(getattr(current, "state", None), "name", None) or str(
            getattr(current, "state", "")
        )
        if state in ("ACTIVE", "", "None", "STATE_UNSPECIFIED"):
            return current
        if state == "FAILED":
            raise ValueError("Gemini gagal memproses file audio atau video")
        if time.monotonic() > deadline:
            raise TimeoutError("Gemini terlalu lama memproses file audio atau video")
        time.sleep(FILE_POLL_SECONDS)
        current = client.files.get(name=uploaded.name)


def transcribe_audio(path: Path, mime_type: str) -> str:
    """Transkrip suara audio atau video di [path]. File di Gemini selalu
    dihapus setelahnya."""
    client = gemini_client()
    video = is_video(mime_type)
    uploaded = client.files.upload(
        file=str(path),
        config={
            "mime_type": GEMINI_MIME.get(mime_type, mime_type),
            "display_name": "aprevo-video" if video else "aprevo-audio",
        },
    )
    try:
        if video:
            ready = _wait_until_active(client, uploaded, VIDEO_READY_TIMEOUT_SECONDS)
            # Yang dibutuhkan hanya suaranya: gambar resolusi rendah menghemat
            # token (video 15 menit tetap jauh di bawah batas konteks).
            response = client.models.generate_content(
                model=gemini_model(),
                contents=[ready, VIDEO_PROMPT],
                config={"media_resolution": "MEDIA_RESOLUTION_LOW"},
            )
        else:
            ready = _wait_until_active(client, uploaded)
            response = client.models.generate_content(
                model=gemini_model(),
                contents=[ready, AUDIO_PROMPT],
            )
        text = (response.text or "").strip()
        if not text:
            raise ValueError("Gemini tidak menghasilkan transkrip")
        return text
    finally:
        try:
            client.files.delete(name=uploaded.name)
        except Exception:
            # Gemini juga menghapus file sendiri setelah 48 jam.
            logger.warning("File %s gagal dihapus dari Gemini", uploaded.name)
