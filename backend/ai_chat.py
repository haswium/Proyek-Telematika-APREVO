"""Chat AI siswa tentang satu materi, lewat teks atau suara.

Gemini menerima isi materi (semua halaman) dan beberapa pesan terakhir, dan
hanya boleh menjawab dari materi itu. Jawaban dibaca TalkBack, jadi berupa
teks biasa: pendek, tanpa markdown atau emoji, dengan aturan format
matematika yang sama dengan `mathSpeech` di aplikasi.

Pertanyaan suara dikirim ke Gemini sebagai audio. Gemini mengembalikan
transkrip pertanyaan dan jawabannya, supaya transkrip itu bisa diperiksa dan
disimpan di riwayat.

Kunci jawaban kuis yang tenggatnya belum lewat dijaga dua lapis: teks soal
yang masih berjalan ikut dikirim dengan larangan menjawabnya, lalu jawaban
diperiksa server (`leaks_answer`) sebelum dikirim ke siswa.
"""

import json
import re
import unicodedata
from dataclasses import dataclass, field

from ai_client import MATH_FORMAT_RULES, gemini_client, gemini_model

MAX_QUESTION_LENGTH = 500
MAX_SENTENCES = 5
MATERIAL_CHARS = 12000
HISTORY_MESSAGES = 10
HISTORY_CHARS = 400
# Kemiripan kata (Jaccard) pertanyaan siswa dengan soal kuis.
QUIZ_SIMILARITY = 0.5

OUT_OF_SCOPE = "Maaf, aku hanya bisa membantu tentang materi ini."
NOT_HEARD = "Maaf, aku belum mendengar pertanyaannya. Coba rekam lagi dengan suara lebih jelas."
BLOCKED_ANSWER = (
    "Pertanyaan ini mirip soal kuis yang masih berjalan, jadi aku belum boleh "
    "memberi jawabannya. Coba baca lagi materinya. Pembahasan lengkap terbuka "
    "setelah tenggat kuis lewat."
)
VOICE_PLACEHOLDER = "[Pertanyaan suara]"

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


@dataclass
class ChatResult:
    question: str
    answer: str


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
    jawaban AI memuat kunci jawabannya."""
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


def _history_text(history: list[dict]) -> str:
    lines = []
    for row in history[-HISTORY_MESSAGES:]:
        who = "Siswa" if row.get("role") == "user" else "Tutor"
        content = " ".join(str(row.get("content") or "").split())[:HISTORY_CHARS]
        if content and content != VOICE_PLACEHOLDER:
            lines.append(f"{who}: {content}")
    return "\n".join(lines) or "Belum ada"


def build_prompt(
    *,
    material_title: str,
    material_text: str,
    history: list[dict],
    open_questions: list[OpenQuestion],
    question: str | None,
) -> str:
    quiz_rule = ""
    if open_questions:
        listed = "\n".join(f"- {q.text}" for q in open_questions)
        quiz_rule = f"""
Soal kuis berikut masih berjalan. Kalau pertanyaan siswa sama atau mirip
salah satunya, jangan sebutkan jawabannya, pilihan yang benar, atau benar
salahnya. Jelaskan saja konsep di materi yang membantu siswa berpikir sendiri:
{listed}
"""
    if question is None:
        ask = f"""Siswa bertanya melalui audio yang dilampirkan. Dengarkan
pertanyaannya, lalu keluarkan JSON valid saja:
{{"pertanyaan": "transkrip pertanyaan siswa", "jawaban": "jawabanmu"}}
Kalau suaranya tidak jelas atau kosong, isi "pertanyaan" dengan "" dan
"jawaban" dengan "{NOT_HEARD}"."""
    else:
        ask = f"PERTANYAAN SISWA: {question}\n\nJAWABAN:"
    return f"""Kamu adalah tutor ramah dan sabar untuk siswa Sekolah Luar Biasa (SLB) tunanetra.
Kamu sedang membantu siswa memahami materi berjudul: "{material_title}"

MATERI YANG SEDANG DIPELAJARI:
{material_text[:MATERIAL_CHARS]}

RIWAYAT PERCAKAPAN SEBELUMNYA:
{_history_text(history)}

ATURAN MENJAWAB:
1. Jawab HANYA berdasarkan materi di atas. Jika pertanyaan di luar konteks, jawab: "{OUT_OF_SCOPE}"
2. LANGSUNG JAWAB PERTANYAAN. JANGAN awali dengan sapaan seperti "Halo", "Hai", "Tentu", "Oke", atau basa-basi lainnya.
3. Gunakan bahasa Indonesia yang sederhana, hangat, dan mudah dipahami siswa SLB tunanetra.
4. Gunakan analogi atau contoh kehidupan sehari-hari jika membantu.
5. Kalimat pendek-pendek, maksimal 3-4 kalimat.
6. JANGAN gunakan emoji, bullet points, atau format markdown.
7. Jawaban harus ramah saat dibacakan oleh screen reader. Jangan merujuk gambar atau warna.
{MATH_FORMAT_RULES}{quiz_rule}
{ask}"""


def ask_text(question: str, **context) -> ChatResult:
    response = gemini_client().models.generate_content(
        model=gemini_model(),
        contents=[build_prompt(question=question, **context)],
    )
    return ChatResult(question=question, answer=clean_answer(response.text or "") or OUT_OF_SCOPE)


def parse_voice(text: str) -> ChatResult:
    """Transkrip dan jawaban dari JSON Gemini. Kalau bukan JSON, seluruh teks
    dianggap jawaban."""
    raw = (text or "").strip()
    raw = re.sub(r"^```(json)?\s*|\s*```$", "", raw)
    try:
        data = json.loads(raw)
    except ValueError:
        return ChatResult(question="", answer=clean_answer(raw) or NOT_HEARD)
    if not isinstance(data, dict):
        return ChatResult(question="", answer=NOT_HEARD)
    question = " ".join(str(data.get("pertanyaan") or "").split())[:MAX_QUESTION_LENGTH]
    answer = clean_answer(str(data.get("jawaban") or ""))
    return ChatResult(question=question, answer=answer or NOT_HEARD)


def ask_voice(audio: bytes, mime_type: str, **context) -> ChatResult:
    from google.genai import types

    response = gemini_client().models.generate_content(
        model=gemini_model(),
        contents=[
            build_prompt(question=None, **context),
            types.Part.from_bytes(data=audio, mime_type=mime_type),
        ],
        config={"response_mime_type": "application/json"},
    )
    return parse_voice(response.text or "")
