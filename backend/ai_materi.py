"""Materi baru dari Capaian Pembelajaran (CP), disusun Gemini.

Gemini menjawab JSON (GeneratedMaterial) berisi halaman dan blok isi. JSON
itu divalidasi, lalu diubah ke format `content` yang sama seperti hasil PDF
(lihat pdf_sections.py dan converters.PageBuilder), sehingga editor guru,
layar baca siswa, dan AI soal tidak perlu tahu materinya dibuat AI.

Pengguna utama APREVO adalah siswa tunanetra, jadi materi tidak boleh
bergantung pada gambar atau warna. Gemini dipanggil tanpa pencarian web dan
tanpa teks buku apa pun, hanya dengan deskripsi CP, supaya isinya disusun
sendiri dan tidak menyalin sumber lain.
"""

import re
from typing import Literal

from pydantic import BaseModel, Field, ValidationError

from ai_client import MATH_FORMAT_RULES, gemini_client, gemini_model
from converters import ConversionError, Converted, PageBuilder, require_content
from curriculum import CP

# Panjang materi: (halaman minimal, halaman maksimal), termasuk ringkasan.
LENGTHS = {
    "singkat": (2, 3),
    "sedang": (4, 6),
    "lengkap": (7, 10),
}
Length = Literal["singkat", "sedang", "lengkap"]

# Bahasa disesuaikan dengan usia murid tiap fase.
AUDIENCE = {
    "A": "murid kelas 1 dan 2 SD (sekitar 6 sampai 8 tahun). Kalimat sangat "
    "pendek dan sederhana, kata sehari-hari, satu gagasan per kalimat",
    "B": "murid kelas 3 dan 4 SD (sekitar 8 sampai 10 tahun). Kalimat pendek "
    "dan jelas, istilah baru selalu dijelaskan",
    "C": "murid kelas 5 dan 6 SD (sekitar 10 sampai 12 tahun). Kalimat jelas, "
    "istilah baru dijelaskan dengan contoh",
    "D": "murid SMP kelas 7 sampai 9 (sekitar 12 sampai 15 tahun). Bahasa "
    "baku yang lugas, istilah pelajaran dijelaskan",
    "E": "murid SMA kelas 10 (sekitar 15 sampai 16 tahun). Bahasa baku, "
    "boleh memakai istilah pelajaran yang tepat",
    "F": "murid SMA kelas 11 dan 12 (sekitar 16 sampai 18 tahun). Bahasa baku "
    "akademis yang tetap mudah diikuti",
}

SUMMARY_TITLE = "Ringkasan"

# Frasa yang mengandaikan siswa melihat. Kalau muncul, hasilnya ditolak.
VISUAL_PHRASES = re.compile(
    r"\b(lihat(lah)? (gambar|diagram|grafik|ilustrasi|foto)|perhatikan (gambar|"
    r"diagram|grafik|ilustrasi|foto)|gambar (di )?(atas|bawah|berikut)|"
    r"seperti (pada|di) gambar|amati gambar|warna (merah|biru|hijau|kuning) "
    r"(menunjukkan|menandakan|berarti))\b",
    re.IGNORECASE,
)

MAX_TOPIC_LENGTH = 200


class Block(BaseModel):
    type: Literal["paragraph", "subheading", "list", "example", "table"]
    text: str = ""
    items: list[str] = Field(default_factory=list)
    title: str = ""
    columns: list[str] = Field(default_factory=list)
    rows: list[list[str]] = Field(default_factory=list)


class Page(BaseModel):
    title: str
    blocks: list[Block]


class GeneratedMaterial(BaseModel):
    title: str
    pages: list[Page]


OUTPUT_SHAPE = """{
  "title": "judul materi, singkat",
  "pages": [
    {
      "title": "judul halaman",
      "blocks": [
        {"type": "paragraph", "text": "satu paragraf"},
        {"type": "subheading", "text": "subjudul"},
        {"type": "list", "items": ["butir pertama", "butir kedua"]},
        {"type": "example", "title": "Contoh 1", "text": "contoh soal atau keadaan, lalu penyelesaiannya"},
        {"type": "table", "title": "judul tabel", "columns": ["Kolom 1", "Kolom 2"], "rows": [["isi", "isi"]]}
      ]
    }
  ]
}"""


def build_prompt(cp: CP, length: Length, topic: str = "") -> str:
    low, high = LENGTHS[length]
    topic = " ".join((topic or "").split())[:MAX_TOPIC_LENGTH]
    focus = (
        f"Fokus materi: {topic}. Tetap sesuai CP di atas."
        if topic
        else "Pilih bagian CP yang paling mendasar dan bahas dengan tuntas."
    )
    return f"""Kamu menyusun materi pelajaran baru untuk aplikasi belajar siswa
tunanetra yang membaca dengan screen reader (TalkBack atau NVDA).

Mata pelajaran: {cp.mapel_nama}
Fase {cp.fase}, kelas {", ".join(str(k) for k in cp.kelas)}
Elemen: {cp.elemen}
Capaian Pembelajaran (Kurikulum Merdeka, kode {cp.kode}):
{cp.deskripsi}

{focus}

Pembaca: {AUDIENCE[cp.fase]}.

Isi dan susunan:
- Tulis dalam bahasa Indonesia yang baik dan benar.
- Buat {low} sampai {high} halaman. Setiap halaman punya judul dan membahas
  satu gagasan: penjelasan, lalu contoh. Pakai daftar untuk langkah atau
  ciri-ciri, dan tabel hanya kalau benar-benar membantu (paling banyak 5 kolom).
- Halaman terakhir berjudul "{SUMMARY_TITLE}" dan berisi poin-poin penting
  seluruh materi.
- Setiap konsep baru diberi minimal satu contoh dari kehidupan sehari-hari
  murid Indonesia.

Ramah tunanetra:
- Jangan bergantung pada gambar, diagram, grafik, atau warna. Jangan menulis
  "lihat gambar", "perhatikan gambar berikut", atau "gambar di atas".
- Kalau konsepnya visual (bentuk, letak, peta, grafik, warna), jelaskan dengan
  kata-kata dan perumpamaan yang bisa dibayangkan lewat suara, sentuhan,
  gerak, atau benda di sekitar, misalnya permukaan meja untuk bidang datar
  atau ketukan untuk pola.
- Tabel ditulis lengkap sebagai teks, setiap sel berisi. Jangan memakai
  simbol hiasan, emoji, atau tanda panah.

Keaslian:
- Susun penjelasan, contoh, dan kalimat sendiri. Jangan menyalin atau
  meniru kalimat dari buku teks, situs web, atau sumber lain.
- Jangan mengarang data, kutipan, tanggal, atau nama tokoh yang tidak pasti
  benar. Kalau ragu, pakai contoh umum.

{MATH_FORMAT_RULES}
Untuk contoh hitungan, tulis langkah penyelesaiannya satu per satu dan
pastikan setiap hasil hitungan benar.

Keluarkan JSON valid saja, tanpa markdown, dengan bentuk:
{OUTPUT_SHAPE}
"""


def _texts(material: GeneratedMaterial):
    yield material.title
    for page in material.pages:
        yield page.title
        for block in page.blocks:
            yield block.text
            yield block.title
            yield from block.items
            yield from block.columns
            for row in block.rows:
                yield from row


def validate(material: GeneratedMaterial, length: Length) -> None:
    """Menolak jawaban Gemini yang tidak bisa dipakai, dengan pesan untuk guru."""
    low, high = LENGTHS[length]
    pages = material.pages
    if not material.title.strip():
        raise ConversionError("AI tidak memberi judul materi. Coba buat lagi.")
    if not low <= len(pages) <= high:
        raise ConversionError(
            f"AI membuat {len(pages)} halaman, padahal diminta {low} sampai "
            f"{high}. Coba buat lagi."
        )
    for number, page in enumerate(pages, start=1):
        if not page.title.strip() or not any(_block_has_text(b) for b in page.blocks):
            raise ConversionError(
                f"Halaman {number} dari AI kosong atau tanpa judul. Coba buat lagi."
            )
        for block in page.blocks:
            if block.type == "table":
                width = len(block.columns)
                if width == 0 or any(len(row) != width for row in block.rows):
                    raise ConversionError(
                        f"Tabel di halaman {number} tidak lengkap. Coba buat lagi."
                    )
    if SUMMARY_TITLE.lower() not in pages[-1].title.lower():
        raise ConversionError(
            "Halaman terakhir dari AI bukan ringkasan. Coba buat lagi."
        )
    for text in _texts(material):
        if VISUAL_PHRASES.search(text or ""):
            raise ConversionError(
                "Materi dari AI masih merujuk gambar, jadi tidak cocok untuk "
                "siswa tunanetra. Coba buat lagi."
            )


def _block_has_text(block: Block) -> bool:
    return bool(
        block.text.strip()
        or any(item.strip() for item in block.items)
        or block.rows
    )


def to_converted(material: GeneratedMaterial) -> Converted:
    builder = PageBuilder(material.title)
    for page in material.pages:
        builder.new_page(page.title)
        for block in page.blocks:
            if block.type == "paragraph":
                builder.paragraph(block.text)
            elif block.type == "subheading":
                builder.subheading(block.text)
            elif block.type == "list":
                for item in block.items:
                    builder.item(item)
            elif block.type == "example":
                builder.subheading(block.title.strip() or "Contoh")
                for line in block.text.split("\n"):
                    builder.paragraph(line)
            elif block.type == "table":
                builder.table([block.columns, *block.rows], block.title or None)
    return require_content(builder.build())


def generate_material(
    cp: CP, length: Length, topic: str = ""
) -> tuple[str, Converted]:
    """(judul, halaman) materi baru. Gagal dengan ConversionError yang
    pesannya bisa ditampilkan ke guru."""
    response = gemini_client().models.generate_content(
        model=gemini_model(),
        contents=build_prompt(cp, length, topic),
        config={"response_mime_type": "application/json"},
    )
    if not response.text:
        raise ConversionError("AI tidak menghasilkan materi. Coba buat lagi.")
    try:
        material = GeneratedMaterial.model_validate_json(response.text)
    except ValidationError as error:
        raise ConversionError(
            "Jawaban AI tidak sesuai format materi. Coba buat lagi."
        ) from error
    validate(material, length)
    return " ".join(material.title.split()), to_converted(material)
