"""Chat AI siswa tentang satu materi, lewat teks atau suara.

Gemini menerima isi materi dan aturan menjawab lewat `system_instruction`,
lalu riwayat sebagai giliran `user`/`model` (paling banyak HISTORY_MESSAGES
pesan terakhir, diawali `user`, tanpa pesan kosong atau pertanyaan tanpa
jawaban), dan pertanyaan baru sebagai giliran `user` terakhir.

Cakupan jawaban: isi materi guru lebih dulu. Konsep dasar, prasyarat, dan
istilah yang dibutuhkan untuk memahami materi boleh dijelaskan dari
pengetahuan umum sesuai jenjang kelas, selama masih dalam mata pelajaran kelas
itu, diawali OUTSIDE_MATERIAL dan dikaitkan kembali ke materi. Pertanyaan yang
tidak berhubungan dengan pelajaran ditolak dengan OUT_OF_SCOPE. Jawaban dibaca
TalkBack, jadi berupa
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

OUT_OF_SCOPE = (
    "Maaf, aku hanya bisa membantu soal pelajaran. Yuk, tanyakan sesuatu "
    "tentang materi ini atau dasar-dasarnya."
)
# Pembuka jawaban yang tidak diambil dari materi guru.
OUTSIDE_MATERIAL = "Ini tidak ada di materimu, tapi ini dasar yang membantu:"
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


# Role di chat_history yang berarti jawaban AI. Selain itu dianggap siswa.
MODEL_ROLES = {"assistant", "model", "ai"}
# Tampilan pertanyaan suara tanpa transkrip (riwayat lama atau endpoint
# riwayat): bukan pertanyaan yang bisa dipahami Gemini.
VOICE_LABELS = {VOICE_PLACEHOLDER, "Pertanyaan suara"}


def history_turns(history: list[dict]) -> list[tuple[str, str]]:
    """Riwayat untuk Gemini sebagai (role, teks), role "user" atau "model".

    - Pesan kosong dibuang. Pertanyaan suara tanpa transkrip dibuang beserta
      jawabannya.
    - Pesan berurutan dengan role sama digabung.
    - Pertanyaan tanpa jawaban (gagal) dibuang, jadi riwayat selalu berakhir
      dengan "model" dan pertanyaan baru menjadi giliran "user" berikutnya.
    - Paling banyak HISTORY_MESSAGES pesan terakhir, dan selalu diawali
      "user"."""
    turns: list[list[str]] = []
    skip_answer = False
    for row in history:
        role = "model" if str(row.get("role") or "").lower() in MODEL_ROLES else "user"
        text = " ".join(str(row.get("content") or "").split())[:HISTORY_CHARS]
        if role == "user":
            skip_answer = text in VOICE_LABELS
            if not text or skip_answer:
                continue
        elif skip_answer or not text:
            continue
        if turns and turns[-1][0] == role:
            turns[-1][1] = f"{turns[-1][1]}\n{text}"
        else:
            turns.append([role, text])
    if turns and turns[-1][0] == "user":
        turns.pop()
    turns = turns[-HISTORY_MESSAGES:]
    while turns and turns[0][0] != "user":
        turns.pop(0)
    return [(role, text) for role, text in turns]


def system_instruction(
    *,
    material_title: str,
    material_text: str,
    open_questions: list[OpenQuestion],
    subject_name: str = "",
    voice: bool = False,
) -> str:
    """Aturan menjawab dan isi materi, dikirim lewat system_instruction."""
    quiz_rule = ""
    if open_questions:
        listed = "\n".join(f"- {q.text}" for q in open_questions)
        quiz_rule = f"""
Soal kuis berikut masih berjalan. Kalau pertanyaan siswa sama atau mirip
salah satunya, jangan sebutkan jawabannya, pilihan yang benar, atau benar
salahnya, juga lewat penjelasan konsep dasar. Jelaskan saja konsep yang
membantu siswa berpikir sendiri:
{listed}
"""
    voice_rule = ""
    if voice:
        voice_rule = f"""
Pertanyaan terakhir siswa berupa audio. Dengarkan pertanyaannya, lalu
keluarkan JSON valid saja:
{{"pertanyaan": "transkrip pertanyaan siswa", "jawaban": "jawabanmu"}}
Kalau suaranya tidak jelas atau kosong, isi "pertanyaan" dengan "" dan
"jawaban" dengan "{NOT_HEARD}".
"""
    subject = " ".join((subject_name or "").split())
    class_line = (
        f'Kelasnya bernama "{subject}". Mata pelajaran dan jenjangnya bisa dilihat '
        "dari nama kelas dan isi materi.\n"
        if subject
        else "Mata pelajaran dan jenjangnya bisa dilihat dari isi materi.\n"
    )
    return f"""Kamu adalah Odi, tutor ramah dan sabar untuk siswa Sekolah Luar Biasa (SLB) tunanetra.
Kamu sedang membantu siswa memahami materi berjudul: "{material_title}"
{class_line}
MATERI YANG SEDANG DIPELAJARI:
{material_text[:MATERIAL_CHARS]}

CAKUPAN PERTANYAAN:
1. Utamakan isi materi di atas. Kalau jawabannya ada di materi, jawab dari materi.
2. Siswa juga boleh bertanya konsep dasar, materi prasyarat, atau istilah yang dibutuhkan untuk memahami materi ini, selama masih dalam mata pelajaran kelas ini. Contoh di materi "Bilangan Berpangkat": "apa itu perkalian berulang?" atau "apa itu bilangan negatif?".
3. Kalau jawabannya tidak ada di materi, jelaskan dari pengetahuan umum yang sesuai jenjang kelas, dan awali jawaban persis dengan: "{OUTSIDE_MATERIAL}" Kalau bisa, akhiri dengan satu kalimat yang mengaitkannya kembali ke materi.
4. Tolak dengan sopan pertanyaan yang tidak berhubungan dengan pelajaran, misalnya gosip, artis, game, atau hal pribadi. Jawab persis: "{OUT_OF_SCOPE}"

ATURAN MENJAWAB:
1. LANGSUNG JAWAB PERTANYAAN. JANGAN awali dengan sapaan seperti "Halo", "Hai", "Tentu", "Oke", atau basa-basi lainnya.
2. Gunakan bahasa Indonesia yang sederhana, hangat, dan mudah dipahami siswa SLB tunanetra sesuai usianya.
3. Gunakan analogi atau contoh kehidupan sehari-hari jika membantu.
4. Kalimat pendek-pendek, maksimal 3-4 kalimat.
5. JANGAN gunakan emoji, bullet points, atau format markdown.
6. Jawaban harus ramah saat dibacakan oleh screen reader. Jangan merujuk gambar atau warna.
{MATH_FORMAT_RULES}{quiz_rule}{voice_rule}"""


def build_request(
    *,
    material_title: str,
    material_text: str,
    history: list[dict],
    open_questions: list[OpenQuestion],
    question: str | None = None,
    audio: bytes | None = None,
    mime_type: str | None = None,
    subject_name: str = "",
):
    """(system_instruction, contents) untuk generate_content. Pertanyaan teks
    atau audio menjadi giliran "user" terakhir."""
    from google.genai import types

    voice = question is None
    contents = [
        types.Content(role=role, parts=[types.Part.from_text(text=text)])
        for role, text in history_turns(history)
    ]
    if voice:
        parts = [
            types.Part.from_bytes(data=audio or b"", mime_type=mime_type or "audio/wav"),
            types.Part.from_text(text="Ini pertanyaanku dalam bentuk suara."),
        ]
    else:
        parts = [types.Part.from_text(text=question)]
    contents.append(types.Content(role="user", parts=parts))
    system = system_instruction(
        material_title=material_title,
        material_text=material_text,
        open_questions=open_questions,
        subject_name=subject_name,
        voice=voice,
    )
    return system, contents


def ask_text(question: str, **context) -> ChatResult:
    system, contents = build_request(question=question, **context)
    response = gemini_client().models.generate_content(
        model=gemini_model(),
        contents=contents,
        config={"system_instruction": system},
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
    system, contents = build_request(audio=audio, mime_type=mime_type, **context)
    response = gemini_client().models.generate_content(
        model=gemini_model(),
        contents=contents,
        config={
            "system_instruction": system,
            "response_mime_type": "application/json",
        },
    )
    return parse_voice(response.text or "")
