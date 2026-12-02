"""Tanya Odi: tutor AI untuk siswa, hanya dari isi satu materi.

Siswa bertanya tentang halaman yang sedang dibaca. Gemini menerima halaman
itu dan halaman lain dari materi yang sama sebagai konteks, dan hanya boleh
menjawab dari situ. Jawaban dibaca TalkBack, jadi berupa teks biasa:
pendek, tanpa markdown atau emoji, dengan aturan format matematika yang
sama dengan `mathSpeech` di aplikasi.

Kunci jawaban kuis yang tenggatnya belum lewat dijaga dua lapis: teks soal
yang masih berjalan ikut dikirim dengan larangan menjawabnya, lalu jawaban
Odi diperiksa server (`leaks_answer`) sebelum dikirim ke siswa.
"""

import re
import unicodedata
from dataclasses import dataclass, field

from ai_client import MATH_FORMAT_RULES, gemini_client, gemini_model
from ai_materi import AUDIENCE

MAX_QUESTION_LENGTH = 500
MAX_SENTENCES = 6
# Batas konteks supaya prompt tetap kecil dan murah.
CURRENT_PAGE_CHARS = 6000
OTHER_PAGES_CHARS = 8000
# Kemiripan kata (Jaccard) pertanyaan siswa dengan soal kuis.
QUIZ_SIMILARITY = 0.5

ASK_TEACHER = (
    "Odi tidak menemukan jawabannya di materi ini. Coba tanyakan ke gurumu, ya."
)
BLOCKED_ANSWER = (
    "Pertanyaan ini mirip soal kuis yang masih berjalan, jadi Odi belum boleh "
    "memberi jawabannya. Coba baca lagi halaman materinya. Pembahasan lengkap "
    "terbuka setelah tenggat kuis lewat."
)

STOPWORDS = {
    "yang", "dan", "atau", "dari", "untuk", "dengan", "pada", "adalah", "ini",
    "itu", "apa", "apakah", "bagaimana", "berapa", "mengapa", "kenapa", "jika",
    "kalau", "akan", "dalam", "oleh", "sebuah", "suatu", "para", "tidak",
}


@dataclass
class OpenQuestion:
    """Soal kuis yang tenggatnya belum lewat. `keys`: teks jawaban benar
    (pilihan benar atau isian), `true_false`: soal benar/salah."""

    text: str
    keys: list[str] = field(default_factory=list)
    true_false: bool = False


def normalize(text: str) -> str:
    text = unicodedata.normalize("NFKC", text or "").lower()
    return " ".join(re.sub(r"[^\w\s=+\-×÷/.,²³√%]", " ", text).split())


def words(text: str) -> set[str]:
    return {
        w for w in re.findall(r"\w+", normalize(text)) if len(w) >= 3 and w not in STOPWORDS
    }


def similarity(a: str, b: str) -> float:
    left, right = words(a), words(b)
    if not left or not right:
        return 0.0
    return len(left & right) / len(left | right)


def matching_questions(question: str, open_questions: list[OpenQuestion]):
    return [q for q in open_questions if similarity(question, q.text) >= QUIZ_SIMILARITY]


def _contains(answer: str, key: str) -> bool:
    key = normalize(key).strip(" .,")
    if not key:
        return False
    return re.search(rf"(?<![\w]){re.escape(key)}(?![\w])", normalize(answer)) is not None


TRUE_FALSE_VERDICT = re.compile(
    r"\b(jawaban(nya)?|pernyataan (ini|itu|tersebut))\s+(adalah\s+)?(benar|salah)\b"
)


def leaks_answer(question: str, answer: str, open_questions: list[OpenQuestion]) -> bool:
    """True kalau pertanyaan siswa mirip soal kuis yang masih berjalan dan
    jawaban Odi memuat kunci jawabannya."""
    for quiz in matching_questions(question, open_questions):
        if any(_contains(answer, key) for key in quiz.keys):
            return True
        if quiz.true_false and TRUE_FALSE_VERDICT.search(normalize(answer)):
            return True
    return False


def clean_answer(text: str) -> str:
    """Teks biasa untuk TalkBack: tanpa markdown, emoji, atau daftar, paling
    banyak MAX_SENTENCES kalimat."""
    lines = []
    for line in (text or "").replace("\r", "").split("\n"):
        line = re.sub(r"^\s*(#+|[-*•]|\d+[.)])\s+", "", line)
        line = line.replace("**", "").replace("__", "").replace("`", "")
        line = re.sub(r"(?<!\w)[*_](\S[^*_]*)[*_](?!\w)", r"\1", line)
        lines.append(line.strip())
    text = " ".join(line for line in lines if line)
    text = "".join(
        ch for ch in text
        if unicodedata.category(ch) not in ("So", "Cs", "Co") and ch not in "‍️"
    )
    text = " ".join(text.split())
    text = re.sub(r"\s+([.,!?;:])", r"\1", text)
    sentences = re.split(r"(?<=[.!?])\s+", text)
    return " ".join(sentences[:MAX_SENTENCES]).strip()


def build_prompt(
    *,
    material_title: str,
    page_number: int,
    page_title: str,
    page_text: str,
    other_pages: list[tuple[int, str, str]],
    question: str,
    open_questions: list[OpenQuestion],
    fase: str | None = None,
) -> str:
    audience = AUDIENCE.get(fase or "", "murid sekolah. Kalimat pendek dan jelas")
    others, used = [], 0
    for number, title, text in other_pages:
        piece = f"Halaman {number}: {title}\n{text}"
        if used + len(piece) > OTHER_PAGES_CHARS:
            break
        others.append(piece)
        used += len(piece)
    quiz_rule = ""
    if open_questions:
        listed = "\n".join(f"- {q.text}" for q in open_questions)
        quiz_rule = f"""
Soal kuis berikut masih berjalan. Kalau pertanyaan murid sama atau mirip
salah satunya, jangan sebutkan jawabannya, pilihan yang benar, atau benar
salahnya. Jelaskan saja konsep di materi yang membantu murid berpikir sendiri:
{listed}
"""
    return f"""Kamu Odi, maskot APREVO yang membantu murid tunanetra belajar.
Murid membaca dengan screen reader, jadi jawabanmu akan dibacakan.

Pembaca: {audience}.

Aturan menjawab:
- Jawab hanya berdasarkan isi materi di bawah. Jangan memakai pengetahuan
  lain di luar materi.
- Kalau jawabannya tidak ada di materi, katakan dengan jujur bahwa
  jawabannya tidak ada di materi ini dan sarankan murid bertanya ke guru.
- Paling banyak 5 kalimat, bahasa Indonesia sederhana dan ramah.
- Teks biasa saja: tanpa markdown, tanpa tanda bintang atau pagar, tanpa
  daftar berbutir, tanpa emoji.
- Jangan merujuk gambar atau warna, misalnya "lihat gambar".
{MATH_FORMAT_RULES}{quiz_rule}
Materi: {material_title}

Halaman yang sedang dibaca (halaman {page_number}: {page_title}):
{page_text[:CURRENT_PAGE_CHARS]}

Halaman lain dari materi yang sama:
{chr(10).join(others) if others else "(tidak ada)"}

Pertanyaan murid: {question}
"""


def ask(**kwargs) -> str:
    response = gemini_client().models.generate_content(
        model=gemini_model(),
        contents=build_prompt(**kwargs),
        config={"response_mime_type": "text/plain"},
    )
    answer = clean_answer(response.text or "")
    return answer or ASK_TEACHER
