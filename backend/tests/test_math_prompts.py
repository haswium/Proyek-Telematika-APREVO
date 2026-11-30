"""Prompt Gemini memperhatikan format matematika, dan jawaban soal hitungan
buatan AI dihitung ulang. Gemini selalu tiruan; prompt yang dikirim dicatat."""

import io
import json
from types import SimpleNamespace

import pytest
from PIL import Image

import ai_image
import ai_media
import ai_quiz
from ai_client import MATH_FORMAT_RULES
from math_check import answer_value, check_arithmetic, evaluate, question_expression
from schemas.ai_output import AIOutput


def png_bytes():
    out = io.BytesIO()
    Image.new("RGB", (40, 40), "white").save(out, "PNG")
    return out.getvalue()


def recording_client(text):
    """Klien tiruan yang mencatat isi setiap panggilan generate_content."""
    calls = []

    def generate_content(model, contents, config=None):
        calls.append(contents)
        return SimpleNamespace(text=text)

    files = SimpleNamespace(
        upload=lambda file, config: SimpleNamespace(
            name="files/x", state=SimpleNamespace(name="ACTIVE")
        ),
        get=lambda name: SimpleNamespace(name=name, state=SimpleNamespace(name="ACTIVE")),
        delete=lambda name: None,
    )
    client = SimpleNamespace(
        models=SimpleNamespace(generate_content=generate_content), files=files
    )
    return client, calls


def prompt_text(contents) -> str:
    if isinstance(contents, str):
        return contents
    return "\n".join(part for part in contents if isinstance(part, str))


# ---- Aturan format


def test_aturan_format_mencakup_semua_bentuk_matematika():
    for part in [
        "Pertahankan setiap rumus",
        "Jangan dihilangkan",
        "bukan LaTeX",
        "×",
        "-5",
        "1/2",
        "(a + b)/2",
        "x²",
        "x^(n + 1)",
        "√(x + 1)",
        "π",
        "≠",
        "≤",
        "Kurung",
    ]:
        assert part in MATH_FORMAT_RULES, part


def test_contoh_di_aturan_bisa_dihitung():
    # Contoh di aturan memakai format yang juga dibaca math_check dan
    # mathSpeech di aplikasi.
    assert evaluate("2 + 3") == 5
    assert evaluate("3 × 4") == 12
    assert evaluate("12 ÷ 3") == 4
    assert evaluate("2^10") == 1024


# ---- Setiap prompt memuat aturan


def test_prompt_foto(monkeypatch):
    client, calls = recording_client('{"title": "T", "lines": ["x² + 1 = 5"], "description": ""}')
    monkeypatch.setattr(ai_media, "gemini_client", lambda: client)
    reading = ai_media.read_photo(png_bytes())
    assert reading.lines == ["x² + 1 = 5"]
    prompt = prompt_text(calls[0])
    assert MATH_FORMAT_RULES in prompt
    assert "Rumus di foto" in prompt


def test_prompt_deskripsi_gambar(monkeypatch):
    client, calls = recording_client("Persegi dengan sisi 5 cm, luasnya 5² = 25 cm².")
    monkeypatch.setattr(ai_image, "gemini_client", lambda: client)
    ai_image.describe_image(png_bytes())
    prompt = prompt_text(calls[0])
    assert MATH_FORMAT_RULES in prompt
    assert "rumus" in prompt


@pytest.mark.parametrize(
    ("mime", "expected"),
    [("audio/mpeg", ai_media.AUDIO_PROMPT), ("video/mp4", ai_media.VIDEO_PROMPT)],
)
def test_prompt_transkrip_audio_dan_video(tmp_path, monkeypatch, mime, expected):
    path = tmp_path / "a"
    path.write_bytes(b"x")
    client, calls = recording_client("x² + 1 = 10")
    monkeypatch.setattr(ai_media, "gemini_client", lambda: client)
    ai_media.transcribe_audio(path, mime)
    prompt = prompt_text(calls[0])
    assert prompt == expected
    assert MATH_FORMAT_RULES in prompt
    # Rumus yang diucapkan ditulis dengan simbol.
    assert '"x² + 1 = 10"' in prompt


def test_prompt_pembuatan_soal(monkeypatch):
    question = {
        "type": "multiple_choice",
        "question": "Berapa hasil 3² + 4²?",
        "explanation": "3² + 4² = 9 + 16 = 25.",
        "options": [
            {"text": "25", "is_correct": True},
            {"text": "49", "is_correct": False},
            {"text": "14", "is_correct": False},
        ],
    }
    client, calls = recording_client(json.dumps({"questions": [question]}))
    monkeypatch.setattr(ai_quiz, "gemini_client", lambda: client)
    ai_quiz.generate_quiz("Teorema Pythagoras", 1, "multiple_choice")
    prompt = prompt_text(calls[0])
    assert MATH_FORMAT_RULES in prompt
    assert ai_quiz.MATH_QUIZ_RULES in prompt
    assert "cek ulang" in prompt
    assert "langkah hitungnya" in prompt


# ---- Jawaban soal hitungan dihitung ulang


def generated(questions, monkeypatch):
    client, _ = recording_client(json.dumps({"questions": questions}))
    monkeypatch.setattr(ai_quiz, "gemini_client", lambda: client)
    return ai_quiz.generate_quiz("Materi", len(questions), questions[0]["type"])


def mc(question, options, correct):
    return {
        "type": "multiple_choice",
        "question": question,
        "explanation": "Langkah hitung.",
        "options": [{"text": text, "is_correct": i == correct} for i, text in enumerate(options)],
    }


def test_pilihan_ganda_kunci_salah_ditolak(monkeypatch):
    with pytest.raises(ValueError, match="3² \\+ 4² = 25"):
        generated([mc("Berapa hasil 3² + 4²?", ["14", "25", "49"], 0)], monkeypatch)


def test_pilihan_ganda_kunci_benar_diterima(monkeypatch):
    result = generated([mc("Hasil 1/2 + 1/4 adalah ...", ["1/6", "3/4", "2/6"], 1)], monkeypatch)
    assert result.questions[0].options[1].is_correct


def test_isian_kunci_salah_ditolak(monkeypatch):
    question = {
        "type": "text",
        "question": "Hitunglah 12 ÷ 3 × 2.",
        "explanation": "12 ÷ 3 = 4, lalu 4 × 2 = 8.",
        "answers": [{"answer": "2"}],
    }
    with pytest.raises(ValueError, match="12 ÷ 3 × 2 = 8"):
        generated([question], monkeypatch)
    question["answers"] = [{"answer": "8"}]
    assert generated([question], monkeypatch).questions[0].answers[0].answer == "8"


def test_benar_salah_kunci_salah_ditolak(monkeypatch):
    question = {
        "type": "true_false",
        "question": "Hasil 12 × 3 = 36.",
        "explanation": "12 × 3 = 36.",
        "correct_answer": False,
    }
    with pytest.raises(ValueError, match="Kunci soal benar/salah keliru"):
        generated([question], monkeypatch)
    question["correct_answer"] = True
    assert generated([question], monkeypatch).questions[0].correct_answer is True


@pytest.mark.parametrize(
    "question",
    [
        # Bervariabel, cerita, tanggal, dan jawaban bukan angka: dilewati.
        mc("Jika x = 3, berapa 2x + 1?", ["5", "6", "8"], 0),
        mc("Ani punya 5 apel lalu membeli 3 apel. Berapa apelnya?", ["2", "8", "15"], 0),
        mc("Proklamasi 17-08-1945 jatuh pada hari?", ["Jumat", "Senin", "Rabu"], 0),
        mc("Berapa 2 + 2? Pilih alasannya.", ["Karena genap", "Karena ganjil"], 0),
    ],
)
def test_soal_yang_tidak_bisa_dihitung_dilewati(question):
    parsed = AIOutput.model_validate({"questions": [question]}).questions[0]
    check_arithmetic(parsed)


# ---- Parser hitungan


@pytest.mark.parametrize(
    ("text", "value"),
    [
        ("2 + 3 × 4", 14),
        ("(2 + 3) × 4", 20),
        ("3² + 4²", 25),
        ("-3²", -9),
        ("(-3)²", 9),
        ("2^10", 1024),
        ("√81", 9),
        ("√(16 + 9)", 5),
        ("1/2 + 1/4", 0.75),
        ("50% × 200", 100),
        ("2,5 + 0,5", 3),
        ("10 - 2 - 3", 5),
        ("12 ÷ 3 × 2", 8),
        ("10⁻¹", 0.1),
    ],
)
def test_parser_hitungan(text, value):
    assert evaluate(text) == pytest.approx(value)


@pytest.mark.parametrize("text", ["2 +", "x + 1", "1 / 0", "√(-4)", "2^1000", "", "(1 + 2"])
def test_bukan_hitungan_atau_tidak_sah(text):
    assert evaluate(text) is None


def test_jawaban_dengan_satuan_dan_pembulatan():
    assert answer_value("25 cm²") == (25, 0)
    assert answer_value("3,33") == (3.33, 2)
    assert answer_value("Daun") is None
    assert question_expression("Berapa √81?") == "√81"
    assert question_expression("Jika 2 + 3 = 5, berapa 5 × 2?") is None
