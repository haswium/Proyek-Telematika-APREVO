"""Insight AI untuk guru: ringkasan progres kelas atau satu siswa.

Data yang dikirim ke Gemini hanya angka dan teks pelajaran: nilai pre-test
dan post-test per materi, soal yang paling banyak salah, rekap presensi, dan
pertanyaan yang sering diajukan siswa ke chat AI. Siswa disebut dengan kode
(S1, S2, ...) dan nama depan saja, tanpa email.

Jawaban Gemini divalidasi skema (`InsightOutput`), lalu setiap rujukan
(kode siswa, nomor materi, halaman, nomor soal) dicocokkan dengan data
asli. Rujukan yang tidak ada dibuang, dan kenaikan nilai diambil dari data,
bukan dari Gemini.
"""

import json
from dataclasses import dataclass, field
from typing import Literal

from pydantic import BaseModel, Field, ValidationError

from ai_client import gemini_client, gemini_model


class InsightError(ValueError):
    """Jawaban AI tidak bisa dipakai. Pesannya ditampilkan ke guru."""


class QuestionRef(BaseModel):
    kuis: Literal["pre", "post"]
    nomor: int


class Reteach(BaseModel):
    materi: int
    topik: str
    alasan: str
    halaman: list[int] = Field(default_factory=list)
    soal: list[QuestionRef] = Field(default_factory=list)


class StudentNote(BaseModel):
    siswa: str
    alasan: str


class InsightOutput(BaseModel):
    ringkasan: str
    jelaskan_ulang: list[Reteach] = Field(default_factory=list)
    perlu_perhatian: list[StudentNote] = Field(default_factory=list)
    naik_terbanyak: list[StudentNote] = Field(default_factory=list)
    kekuatan: list[str] = Field(default_factory=list)
    saran: list[str]


@dataclass
class MaterialRef:
    number: int
    material_id: str
    title: str
    page_count: int
    # (kuis, nomor) -> teks soal
    questions: dict = field(default_factory=dict)


@dataclass
class StudentRef:
    code: str
    student_id: str
    name: str
    first_name: str
    average_gain: float | None = None


@dataclass
class InsightData:
    """Data yang dikirim (payload) dan peta rujukan untuk memeriksa jawaban."""

    scope: Literal["class", "student"]
    payload: dict
    materials: dict[int, MaterialRef]
    students: dict[str, StudentRef]


def first_names(names: list[str]) -> list[str]:
    """Nama depan; kalau sama, ditambah inisial nama berikutnya."""
    firsts = [(name.split() or ["Siswa"])[0] for name in names]
    result = []
    for name, first in zip(names, firsts):
        if firsts.count(first) > 1:
            parts = name.split()
            first = f"{first} {parts[1][0]}." if len(parts) > 1 else first
        result.append(first)
    return result


SCHEMA_TEXT = """{
  "ringkasan": "2 sampai 4 kalimat tentang keadaan kelas",
  "jelaskan_ulang": [
    {"materi": 1, "topik": "...", "alasan": "...", "halaman": [2], "soal": [{"kuis": "post", "nomor": 3}]}
  ],
  "perlu_perhatian": [{"siswa": "S2", "alasan": "..."}],
  "naik_terbanyak": [{"siswa": "S1", "alasan": "..."}],
  "kekuatan": ["..."],
  "saran": ["tindakan 1", "tindakan 2"]
}"""


def build_prompt(data: InsightData) -> str:
    if data.scope == "class":
        focus = """Buat insight untuk satu KELAS:
- "ringkasan": keadaan kelas secara umum (nilai rata-rata, kenaikan, presensi).
- "jelaskan_ulang": materi atau soal yang perlu dijelaskan ulang, dengan nomor
  materi, halaman, dan nomor soal dari data.
- "perlu_perhatian": siswa yang nilainya rendah, turun, atau sering tidak hadir.
- "naik_terbanyak": siswa dengan kenaikan nilai terbesar.
- "kekuatan" boleh kosong."""
    else:
        focus = """Buat insight untuk SATU SISWA (kode S1):
- "ringkasan": perkembangan siswa ini.
- "jelaskan_ulang": materi atau soal yang perlu dijelaskan ulang ke siswa ini.
- "kekuatan": hal yang sudah dikuasai siswa ini.
- "perlu_perhatian" dan "naik_terbanyak" kosong."""
    return f"""Kamu membantu guru APREVO, aplikasi belajar untuk siswa tunanetra.
Baca data kelas berikut dan tulis insight singkat untuk guru.

{focus}

Aturan:
- Pakai hanya angka dan teks dari data. Jangan mengarang nilai, nama, halaman,
  atau nomor soal.
- Sebut siswa dengan kodenya ("S1") di kolom "siswa". Di teks boleh memakai
  nama depan dari data.
- "saran": 2 sampai 3 tindakan nyata untuk guru, ramah tunanetra (tanpa
  mengandalkan gambar atau warna).
- Bahasa Indonesia yang jelas, teks biasa tanpa markdown.
- Kalau datanya masih sedikit, katakan begitu di ringkasan.

Keluarkan JSON valid saja dengan bentuk:
{SCHEMA_TEXT}

Data:
{json.dumps(data.payload, ensure_ascii=False, indent=1)}
"""


def _text(value: str) -> str:
    return " ".join((value or "").replace("*", "").replace("#", "").split())


def resolve(output: InsightOutput, data: InsightData) -> dict:
    """Jawaban Gemini dengan rujukan yang sudah dicek dan nama lengkap untuk
    guru. Rujukan yang tidak ada di data dibuang."""
    reteach = []
    for item in output.jelaskan_ulang:
        material = data.materials.get(item.materi)
        if material is None:
            continue
        pages = sorted({p for p in item.halaman if 1 <= p <= material.page_count})
        questions = []
        for ref in item.soal:
            text = material.questions.get((ref.kuis, ref.nomor))
            if text is not None:
                questions.append({"kind": ref.kuis, "number": ref.nomor, "text": text})
        reteach.append(
            {
                "material_id": material.material_id,
                "material_title": material.title,
                "topic": _text(item.topik),
                "reason": _text(item.alasan),
                "pages": pages,
                "questions": questions,
            }
        )

    def students(notes, with_gain=False):
        result, seen = [], set()
        for note in notes:
            student = data.students.get(note.siswa.strip().upper())
            if student is None or student.code in seen:
                continue
            seen.add(student.code)
            entry = {
                "student_id": student.student_id,
                "name": student.name,
                "reason": _text(note.alasan),
            }
            if with_gain:
                entry["average_gain"] = student.average_gain
            result.append(entry)
        return result

    actions = [_text(a) for a in output.saran if _text(a)][:3]
    if len(actions) < 2:
        raise InsightError("AI belum memberi cukup saran tindakan. Coba buat ulang.")
    summary = _text(output.ringkasan)
    if not summary:
        raise InsightError("AI tidak memberi ringkasan. Coba buat ulang.")
    return {
        "scope": data.scope,
        "summary": summary,
        "reteach": reteach,
        "attention": students(output.perlu_perhatian) if data.scope == "class" else [],
        "top_improvers": (
            students(output.naik_terbanyak, with_gain=True) if data.scope == "class" else []
        ),
        "strengths": [_text(s) for s in output.kekuatan if _text(s)][:5],
        "actions": actions,
    }


def generate_insight(data: InsightData) -> dict:
    response = gemini_client().models.generate_content(
        model=gemini_model(),
        contents=build_prompt(data),
        config={"response_mime_type": "application/json"},
    )
    try:
        output = InsightOutput.model_validate_json(response.text or "")
    except ValidationError as error:
        raise InsightError("Jawaban AI tidak sesuai format insight. Coba buat ulang.") from error
    return resolve(output, data)
