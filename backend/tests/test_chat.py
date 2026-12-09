"""Chat AI siswa (teks dan suara) yang hanya menjawab dari isi materi."""

import array
import io
import json
import logging
import math
import wave
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

import pytest

import ai_chat
import main
from ai_client import MATH_FORMAT_RULES
from test_endpoints import setup_subject

NOW = datetime(2026, 12, 3, 3, 0, tzinfo=timezone.utc)  # 10.00 WIB


class FakeGemini:
    def __init__(self, answer="Fotosintesis terjadi di daun."):
        self.answer = answer
        self.prompts = []
        self.contents = []
        self.models_used = []
        self.configs = []
        self.models = self

    def generate_content(self, model, contents, config=None):
        self.models_used.append(model)
        self.configs.append(config or {})
        # Teks yang "dibaca" Gemini: instruksi sistem lalu tiap giliran.
        self.prompts.append(
            (config or {}).get("system_instruction", "")
            + "\n"
            + "\n".join(
                f"{c.role}: {part.text}"
                for c in contents
                for part in c.parts
                if part.text
            )
        )
        self.contents.append(contents)
        if isinstance(self.answer, Exception):
            raise self.answer
        return SimpleNamespace(text=self.answer)


@pytest.fixture
def gemini(monkeypatch):
    fake = FakeGemini()
    monkeypatch.setattr(ai_chat, "gemini_client", lambda: fake)
    return fake


@pytest.fixture
def clock(monkeypatch):
    state = {"now": NOW}
    monkeypatch.setattr(main, "server_now", lambda: state["now"])
    return state


@pytest.fixture
def lesson(client, login, fake_db):
    """Materi terbit 2 halaman, kuis pre-test yang tenggatnya belum lewat,
    dan seorang siswa anggota kelas."""
    teacher_id, subject, material = setup_subject(client, login, fake_db)
    fake_db.setdefault("material_sections", []).extend(
        [
            {
                "id": "sec-1",
                "material_id": "m1",
                "position": 1,
                "title": "Fotosintesis",
                "content": "Tumbuhan membuat makanan sendiri lewat fotosintesis di daun.\n"
                "Rumusnya: air + karbon dioksida = gula + oksigen.",
            },
            {
                "id": "sec-2",
                "material_id": "m1",
                "position": 2,
                "title": "Akar",
                "content": "Akar menyerap air dari tanah.",
            },
        ]
    )
    deadline = (datetime.now(timezone.utc) + timedelta(days=3)).isoformat()
    fake_db.setdefault("quizzes", []).append(
        {
            "id": "q-pre",
            "title": "pre",
            "material_id": "m1",
            "kind": "pre",
            "attempt_limit": 1,
            "available_from": "2026-01-01T00:00:00+00:00",
            "deadline_at": deadline,
            "deleted_at": None,
        }
    )
    fake_db.setdefault("questions", []).extend(
        [
            {
                "id": "soal-1",
                "quiz_id": "q-pre",
                "type": "multiple_choice",
                "question": "Proses tumbuhan membuat makanan sendiri disebut apa?",
                "correct_answer": None,
            },
            {
                "id": "soal-2",
                "quiz_id": "q-pre",
                "type": "text",
                "question": "Bagian tumbuhan yang menyerap air dari tanah?",
                "correct_answer": None,
            },
        ]
    )
    fake_db.setdefault("question_options", []).extend(
        [
            {"question_id": "soal-1", "text": "Fotosintesis", "is_correct": True},
            {"question_id": "soal-1", "text": "Respirasi", "is_correct": False},
        ]
    )
    fake_db.setdefault("question_answers", []).append(
        {"question_id": "soal-2", "answer": "akar;akar tumbuhan"}
    )
    student_id = login("student", "Sari Wulandari")
    fake_db.setdefault("subject_students", []).append(
        {"subject_id": subject["id"], "student_id": student_id}
    )
    return SimpleNamespace(teacher_id=teacher_id, subject=subject, student_id=student_id)


def ask(client, question="Fotosintesis terjadi di mana?"):
    return client.post(
        "/student/materials/m1/chat-text", json={"question_text": question}
    )


def ask_voice(client, data=b"RIFF....WAVEfmt ", content_type="audio/wav", name="tanya.wav"):
    return client.post(
        "/student/materials/m1/chat-voice",
        files={"audio": (name, data, content_type)},
    )


def wav(seconds=1.0, amplitude=8000, rate=16000):
    """WAV PCM 16-bit mono seperti rekaman aplikasi (record, 16 kHz)."""
    count = int(seconds * rate)
    samples = array.array(
        "h", (int(amplitude * math.sin(2 * math.pi * 440 * i / rate)) for i in range(count))
    )
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as clip:
        clip.setnchannels(1)
        clip.setsampwidth(2)
        clip.setframerate(rate)
        clip.writeframes(samples.tobytes())
    return buffer.getvalue()


class GeminiError(Exception):
    """Bentuk error google-genai: code, status, message."""

    def __init__(self, code, status, message):
        super().__init__(f"{code} {status}. {message}")
        self.code, self.status, self.message = code, status, message


def voice_reply(question, answer):
    return json.dumps({"pertanyaan": question, "jawaban": answer})


# ---- Prompt dan jawaban -----------------------------------------------------------


def test_prompt_materi_dulu_lalu_konsep_dasar_tanpa_kunci_jawaban():
    open_questions = [
        ai_chat.OpenQuestion("Proses tumbuhan membuat makanan disebut apa?", ["Fotosintesis"])
    ]
    system, contents = ai_chat.build_request(
        material_title="Tumbuhan",
        material_text="Halaman 1: Fotosintesis\nTumbuhan membuat makanan di daun.",
        history=[
            {"role": "user", "content": "Daun untuk apa?"},
            {"role": "assistant", "content": "Tempat fotosintesis."},
            {"role": "user", "content": ai_chat.VOICE_PLACEHOLDER},
        ],
        open_questions=open_questions,
        question="Di mana fotosintesis terjadi?",
        subject_name="7A  IPA",
    )
    # Materi guru dulu; konsep dasar dan prasyarat boleh dari pengetahuan
    # umum dengan pembuka yang jelas; di luar pelajaran ditolak.
    assert "Utamakan isi materi di atas" in system
    assert "konsep dasar, materi prasyarat, atau istilah" in system
    assert "apa itu perkalian berulang?" in system
    assert "sesuai jenjang kelas" in system
    assert f'awali jawaban persis dengan: "{ai_chat.OUTSIDE_MATERIAL}"' in system
    assert "mengaitkannya kembali ke materi" in system
    assert "gosip, artis, game, atau hal pribadi" in system
    assert f'Jawab persis: "{ai_chat.OUT_OF_SCOPE}"' in system
    assert 'Kelasnya bernama "7A IPA"' in system
    assert "Jawab HANYA berdasarkan materi" not in system
    assert "JANGAN gunakan emoji" in system
    assert MATH_FORMAT_RULES.strip() in system
    assert "Tumbuhan membuat makanan di daun." in system
    assert "Proses tumbuhan membuat makanan disebut apa?" in system
    assert "jangan sebutkan jawabannya" in system
    assert "juga lewat penjelasan konsep dasar" in system
    # Teks soal ikut dikirim, kunci jawabannya tidak.
    assert "Fotosintesis\"" not in system and "is_correct" not in system
    # Instruksi hanya di system_instruction; contents berisi giliran saja.
    assert [(c.role, c.parts[0].text) for c in contents] == [
        ("user", "Daun untuk apa?"),
        ("model", "Tempat fotosintesis."),
        ("user", "Di mana fotosintesis terjadi?"),
    ]
    assert all("ATURAN MENJAWAB" not in (p.text or "") for c in contents for p in c.parts)


def test_prompt_tanpa_nama_kelas():
    system = ai_chat.system_instruction(
        material_title="Bilangan Berpangkat",
        material_text="Halaman 1: Pangkat\n2³ = 2 × 2 × 2.",
        open_questions=[],
    )
    assert "Kelasnya bernama" not in system
    assert "jenjangnya bisa dilihat dari isi materi" in system
    assert "Soal kuis berikut masih berjalan" not in system


def test_pembuka_di_luar_materi_tetap_utuh_untuk_talkback():
    raw = (
        f"**{ai_chat.OUTSIDE_MATERIAL}** perkalian berulang artinya mengalikan "
        "bilangan yang sama beberapa kali. Contohnya 2 × 2 × 2. Di materimu, "
        "itu ditulis 2³."
    )
    assert ai_chat.clean_answer(raw) == (
        f"{ai_chat.OUTSIDE_MATERIAL} perkalian berulang artinya mengalikan "
        "bilangan yang sama beberapa kali. Contohnya 2 × 2 × 2. Di materimu, "
        "itu ditulis 2³."
    )


def test_riwayat_untuk_gemini_dibersihkan():
    def turns(rows):
        return ai_chat.history_turns(rows)

    u = lambda text: {"role": "user", "content": text}  # noqa: E731
    a = lambda text, role="assistant": {"role": role, "content": text}  # noqa: E731

    # Role "assistant" dan "ai" menjadi "model".
    assert turns([u("satu"), a("jawab", "ai")]) == [("user", "satu"), ("model", "jawab")]
    # Pertanyaan gagal tanpa jawaban di tengah: digabung dengan pertanyaan
    # berikutnya; di akhir: dibuang.
    assert turns([u("gagal"), u("dua"), a("jawab dua"), u("gagal lagi")]) == [
        ("user", "gagal\ndua"),
        ("model", "jawab dua"),
    ]
    # Pesan kosong dibuang; riwayat diawali user.
    assert turns([a("sisa jawaban"), u("  "), u("tiga"), a(""), a("jawab tiga")]) == [
        ("user", "tiga"),
        ("model", "jawab tiga"),
    ]
    # Pertanyaan suara tanpa transkrip dibuang beserta jawabannya.
    assert turns([u("satu"), a("j1"), u(ai_chat.VOICE_PLACEHOLDER), a(ai_chat.NOT_HEARD)]) == [
        ("user", "satu"),
        ("model", "j1"),
    ]
    # Paling banyak HISTORY_MESSAGES pesan terakhir, tetap diawali user.
    rows = [m for i in range(20) for m in (u(f"t{i}"), a(f"j{i}"))]
    result = turns(rows)
    assert len(result) == ai_chat.HISTORY_MESSAGES
    assert result[0] == ("user", "t15") and result[-1] == ("model", "j19")
    assert all(
        result[i][0] != result[i + 1][0] for i in range(len(result) - 1)
    )
    assert turns([]) == []


def test_jawaban_dibersihkan_untuk_talkback():
    raw = (
        "## Jawaban\n**Fotosintesis** terjadi di *daun* 🌿.\n- Butuh cahaya.\n"
        "Satu. Dua. Tiga. Empat. Lima. Enam."
    )
    assert ai_chat.clean_answer(raw) == (
        "Jawaban Fotosintesis terjadi di daun. Butuh cahaya. Satu. Dua. Tiga."
    )


def test_jawaban_suara_dibaca_dari_json():
    result = ai_chat.parse_voice('```json\n{"pertanyaan": " Apa  itu akar? ", "jawaban": "**Akar** menyerap air."}\n```')
    assert (result.question, result.answer) == ("Apa itu akar?", "Akar menyerap air.")
    assert ai_chat.parse_voice("Akar menyerap air.").answer == "Akar menyerap air."
    assert ai_chat.parse_voice('{"pertanyaan": "", "jawaban": ""}').answer == ai_chat.NOT_HEARD


def test_kebocoran_kunci_hanya_untuk_pertanyaan_yang_mirip_soal():
    quiz = [ai_chat.OpenQuestion("Proses tumbuhan membuat makanan sendiri disebut apa?",
                                 ["Fotosintesis"])]
    same = "Proses tumbuhan membuat makanan sendiri disebut apa ya?"
    assert ai_chat.leaks_answer(same, "Jawabannya fotosintesis.", quiz)
    assert not ai_chat.leaks_answer(same, "Coba baca lagi halaman 1.", quiz)
    other = "Fotosintesis butuh apa saja?"
    assert not ai_chat.leaks_answer(other, "Fotosintesis butuh cahaya dan air.", quiz)

    tf = [ai_chat.OpenQuestion("Akar menyerap air dari tanah.", true_false=True)]
    assert ai_chat.leaks_answer(
        "Apakah akar menyerap air dari tanah?", "Pernyataan itu benar.", tf
    )


# ---- Chat teks ----------------------------------------------------------------------


def test_chat_teks_dan_riwayat_tersimpan(client, fake_db, lesson, gemini, clock, monkeypatch):
    monkeypatch.setenv("GEMINI_MODEL", "model-uji")
    response = ask(client)
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["answer"] == "Fotosintesis terjadi di daun."
    assert body["question"] == "Fotosintesis terjadi di mana?"
    assert body["blocked"] is False
    assert body["remaining_today"] == 29
    assert gemini.models_used == ["model-uji"]
    prompt = gemini.prompts[0]
    assert "Halaman 1: Fotosintesis" in prompt and "Halaman 2: Akar" in prompt

    rows = fake_db["chat_history"]
    assert [(r["role"], r["content"]) for r in rows] == [
        ("user", "Fotosintesis terjadi di mana?"),
        ("assistant", "Fotosintesis terjadi di daun."),
    ]
    assert rows[0]["user_id"] == lesson.student_id
    assert rows[0]["subject_id"] == lesson.subject["id"]
    assert rows[0]["is_voice"] is False

    # Pesan berikutnya membawa riwayat sebagai konteks.
    ask(client, "Kalau akar?")
    assert "user: Fotosintesis terjadi di mana?" in gemini.prompts[1]


def test_pertanyaan_konsep_dasar_dijawab(client, fake_db, lesson, gemini, clock):
    """Prasyarat yang tidak ada di materi tetap dijawab, dengan pembuka "Ini
    tidak ada di materimu" dan kaitan ke materi."""
    gemini.answer = (
        f"{ai_chat.OUTSIDE_MATERIAL} Sel adalah bagian terkecil makhluk hidup. "
        "Daun tersusun dari banyak sel, dan di sel daun itulah fotosintesis terjadi."
    )
    body = ask(client, "Apa itu sel?").json()
    assert body["blocked"] is False
    assert body["answer"].startswith(ai_chat.OUTSIDE_MATERIAL)
    assert "fotosintesis terjadi" in body["answer"]
    # Gemini tahu nama kelas dan isi materi untuk menilai cakupan.
    prompt = gemini.prompts[0]
    assert 'Kelasnya bernama "IPA"' in prompt
    assert "Halaman 1: Fotosintesis" in prompt
    assert prompt.rstrip().endswith("user: Apa itu sel?")
    assert [r["content"] for r in fake_db["chat_history"]] == ["Apa itu sel?", body["answer"]]
    assert body["remaining_today"] == 29


def test_pertanyaan_di_luar_pelajaran_ditolak(client, fake_db, lesson, gemini, clock):
    gemini.answer = ai_chat.OUT_OF_SCOPE
    body = ask(client, "Siapa artis yang paling terkenal sekarang?").json()
    assert body["answer"] == ai_chat.OUT_OF_SCOPE
    assert body["blocked"] is False
    assert "materi ini" in body["answer"]
    assert "gosip, artis, game, atau hal pribadi" in gemini.prompts[0]


def test_jawaban_kosong_dianggap_di_luar_pelajaran(client, fake_db, lesson, gemini, clock):
    gemini.answer = "   "
    assert ask(client, "Main game apa yang seru?").json()["answer"] == ai_chat.OUT_OF_SCOPE


def test_kunci_kuis_yang_masih_berjalan_ditahan(client, fake_db, lesson, gemini, clock):
    gemini.answer = "Jawabannya fotosintesis."
    body = ask(client, "Proses tumbuhan membuat makanan sendiri disebut apa?").json()
    assert body["blocked"] is True
    assert body["answer"] == ai_chat.BLOCKED_ANSWER
    assert "fotosintesis" not in body["answer"].lower()
    assert fake_db["chat_history"][1]["blocked"] is True
    assert fake_db["chat_history"][1]["content"] == ai_chat.BLOCKED_ANSWER

    gemini.answer = "Bagian itu adalah akar."
    body = ask(client, "Bagian tumbuhan apa yang menyerap air dari tanah?").json()
    assert body["blocked"] is True


def test_setelah_tenggat_lewat_jawaban_boleh(client, fake_db, lesson, gemini, clock):
    fake_db["quizzes"][0]["deadline_at"] = "2026-01-02T00:00:00+00:00"
    gemini.answer = "Jawabannya fotosintesis."
    body = ask(client, "Proses tumbuhan membuat makanan sendiri disebut apa?").json()
    assert body["blocked"] is False
    assert "Soal kuis berikut masih berjalan" not in gemini.prompts[0]


def test_batas_harian_dengan_pesan_ramah(client, fake_db, lesson, gemini, clock):
    yesterday = (NOW - timedelta(days=1)).isoformat()
    today = NOW.isoformat()

    def row(i, role, created):
        return {"id": f"{created}-{role}-{i}", "user_id": lesson.student_id,
                "material_id": "m1", "role": role, "content": "x", "created_at": created}

    fake_db["chat_history"] = (
        [row(i, "user", yesterday) for i in range(5)]
        + [row(i, "user", today) for i in range(29)]
        # Jawaban AI tidak dihitung.
        + [row(i, "assistant", today) for i in range(29)]
    )
    assert ask(client).json()["remaining_today"] == 0
    response = ask(client)
    assert response.status_code == 429
    assert "30 kali hari ini" in response.json()["detail"]
    assert "Besok" in response.json()["detail"]
    assert ask_voice(client).status_code == 429
    assert len(gemini.prompts) == 1

    # Hari berikutnya (WIB) batasnya kembali.
    clock["now"] = NOW + timedelta(days=1)
    assert ask(client).status_code == 200


def test_gemini_sibuk_tidak_menghabiskan_jatah(client, fake_db, lesson, gemini, clock):
    gemini.answer = RuntimeError("429 RESOURCE_EXHAUSTED")
    response = ask(client)
    assert response.status_code == 429
    assert response.json()["detail"] == main.CHAT_QUOTA_DETAIL
    assert "1 menit" in response.json()["detail"]
    assert response.headers["retry-after"] == "60"
    assert not fake_db.get("chat_history")

    gemini.answer = GeminiError(429, "RESOURCE_EXHAUSTED", "Quota exceeded")
    response = ask_voice(client, data=wav())
    assert response.status_code == 429
    assert response.json()["detail"] == main.CHAT_QUOTA_DETAIL

    gemini.answer = RuntimeError("rusak")
    response = ask(client)
    assert response.status_code == 502
    assert response.json()["detail"] == main.CHAT_FAILED_DETAIL
    # Pesan error asli tidak dikirim ke aplikasi.
    assert "rusak" not in response.text
    assert not fake_db.get("chat_history")


def test_gemini_penuh_sesaat_dicoba_sekali_lagi(
    client, fake_db, lesson, gemini, clock, monkeypatch
):
    monkeypatch.setattr(main, "CHAT_GEMINI_RETRY_DELAY", 0)
    calls = []

    def flaky(model, contents, config=None):
        calls.append(model)
        if len(calls) == 1:
            raise GeminiError(503, "UNAVAILABLE", "The model is overloaded.")
        return SimpleNamespace(text="Akar menyerap air.")

    monkeypatch.setattr(gemini, "generate_content", flaky)
    response = ask(client)
    assert response.status_code == 200, response.text
    assert len(calls) == 2

    calls.clear()
    monkeypatch.setattr(
        gemini,
        "generate_content",
        lambda model, contents, config=None: (_ for _ in ()).throw(
            GeminiError(503, "UNAVAILABLE", "overloaded")
        ),
    )
    assert ask(client).status_code == 502


def test_log_alasan_gagal_tanpa_audio_dan_kunci(
    client, fake_db, lesson, gemini, clock, caplog, monkeypatch
):
    monkeypatch.setenv("GEMINI_API_KEY", "kunci-rahasia-123")
    gemini.answer = GeminiError(
        400, "INVALID_ARGUMENT", "Audio tidak valid untuk kunci-rahasia-123"
    )
    audio = wav()
    with caplog.at_level(logging.WARNING, logger="main"):
        response = ask_voice(client, data=audio)
    assert response.status_code == 502
    line = next(r.getMessage() for r in caplog.records if "CHAT_GAGAL" in r.getMessage())
    assert "jalur=suara" in line and "kode=400" in line and "INVALID_ARGUMENT" in line
    assert "audio=audio/wav" in line and f"byte={len(audio)}" in line
    assert "Audio tidak valid" in line
    assert "kunci-rahasia-123" not in line
    assert "RIFF" not in line and "Authorization" not in line


@pytest.mark.parametrize("who", ["outsider", "teacher"])
def test_hanya_siswa_anggota_kelas(client, login, fake_db, lesson, gemini, clock, who):
    login("student" if who == "outsider" else "teacher")
    assert ask(client).status_code == 403
    assert ask_voice(client).status_code == 403
    assert not gemini.prompts


def test_kelas_dihapus_dan_materi_draf_ditolak(client, fake_db, lesson, gemini, clock):
    fake_db["materials"][0]["is_published"] = False
    assert ask(client).status_code == 403
    assert ask_voice(client).status_code == 403
    fake_db["materials"][0]["is_published"] = True
    subject = next(s for s in fake_db["subjects"] if s["id"] == lesson.subject["id"])
    subject["deleted_at"] = "2026-11-01T00:00:00+00:00"
    assert ask(client).status_code == 410
    assert ask_voice(client).status_code == 410
    assert not gemini.prompts


def test_pertanyaan_kosong_ditolak(client, fake_db, lesson, gemini, clock):
    assert ask(client, question="   ").status_code == 422
    assert ask(client, question="x" * 501).status_code == 422
    assert not gemini.prompts


def test_tanpa_kunci_gemini(client, fake_db, lesson, clock, monkeypatch):
    monkeypatch.delenv("GEMINI_API_KEY")
    assert ask(client).status_code == 503


# ---- Chat suara ---------------------------------------------------------------------


def test_chat_suara_menyimpan_transkrip(client, fake_db, lesson, gemini, clock):
    gemini.answer = voice_reply("Akar gunanya apa?", "Akar menyerap air dari tanah.")
    response = ask_voice(client)
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["answer"] == "Akar menyerap air dari tanah."
    assert body["question"] == "Akar gunanya apa?"
    audio = gemini.contents[0][-1].parts[0]
    assert audio.inline_data.mime_type == "audio/wav"
    assert gemini.contents[0][-1].role == "user"
    assert gemini.configs[0]["response_mime_type"] == "application/json"
    assert "Dengarkan" in gemini.prompts[0]
    rows = fake_db["chat_history"]
    assert rows[0]["content"] == "Akar gunanya apa?" and rows[0]["is_voice"] is True


def test_chat_suara_kunci_kuis_ditahan(client, fake_db, lesson, gemini, clock):
    gemini.answer = voice_reply(
        "Proses tumbuhan membuat makanan sendiri disebut apa?", "Namanya fotosintesis."
    )
    body = ask_voice(client).json()
    assert body["blocked"] is True and body["answer"] == ai_chat.BLOCKED_ANSWER


def test_chat_suara_tidak_terdengar(client, fake_db, lesson, gemini, clock):
    # Gemini tidak menangkap pertanyaan: pesan khusus, tidak disimpan, jatah
    # tidak berkurang.
    gemini.answer = voice_reply("", "")
    response = ask_voice(client, data=wav())
    assert response.status_code == 422
    assert response.json()["detail"] == main.CHAT_NOT_HEARD_DETAIL
    assert not fake_db.get("chat_history")


@pytest.mark.parametrize(
    "audio",
    [
        b"",
        wav(seconds=0.2),
        wav(amplitude=50),
        wav(seconds=0),
    ],
    ids=["kosong", "pendek", "hening", "tanpa-frame"],
)
def test_rekaman_kosong_pendek_atau_hening(client, fake_db, lesson, gemini, clock, audio):
    response = ask_voice(client, data=audio)
    assert response.status_code == 422
    assert response.json()["detail"] == main.CHAT_NOT_HEARD_DETAIL
    assert not gemini.prompts
    assert not fake_db.get("chat_history")


def test_rekaman_android_dikirim_utuh_ke_gemini(client, fake_db, lesson, gemini, clock):
    """WAV mono 16 kHz dari record dikirim apa adanya sebagai audio/wav."""
    gemini.answer = voice_reply("Akar gunanya apa?", "Akar menyerap air.")
    audio = wav(seconds=2)
    response = ask_voice(client, data=audio, content_type="audio/wav", name="pertanyaan.wav")
    assert response.status_code == 200, response.text
    part = gemini.contents[0][-1].parts[0]
    assert part.inline_data.mime_type == "audio/wav"
    assert part.inline_data.data == audio


def test_wav_problem():
    assert main.wav_problem(wav()) is None
    assert main.wav_problem(wav(seconds=0.3)) == "pendek"
    assert main.wav_problem(wav(amplitude=100)) == "hening"
    # Bukan WAV yang bisa dibaca: tetap dikirim, Gemini yang menilai.
    assert main.wav_problem(b"RIFF....WAVEfmt ") is None


@pytest.mark.parametrize(
    "content_type,name,mime",
    [
        ("audio/x-wav", "a.wav", "audio/wav"),
        ("audio/webm", "a.webm", "audio/webm"),
        ("audio/mp4", "a.m4a", "audio/mp4"),
        # Tanpa jenis yang jelas: ditebak dari nama file.
        ("application/octet-stream", "a.wav", "audio/wav"),
    ],
)
def test_jenis_audio(client, fake_db, lesson, gemini, clock, content_type, name, mime):
    gemini.answer = voice_reply("Apa itu akar?", "Akar menyerap air.")
    assert ask_voice(client, content_type=content_type, name=name).status_code == 200
    assert gemini.contents[0][-1].parts[0].inline_data.mime_type == mime


def test_audio_ditolak(client, fake_db, lesson, gemini, clock, monkeypatch):
    assert ask_voice(client, content_type="text/plain", name="a.txt").status_code == 415
    assert ask_voice(client, data=b"").status_code == 422
    monkeypatch.setattr(main, "CHAT_MAX_AUDIO_BYTES", 10)
    assert ask_voice(client, data=b"x" * 11).status_code == 413
    assert client.post("/student/materials/m1/chat-voice").status_code == 422
    assert not gemini.prompts


def test_tanpa_migrasi_011_pesannya_jelas(client, fake_db, lesson, gemini, clock, monkeypatch):
    real = main.supabase_admin.table

    def table(name):
        if name == "chat_history":
            raise main.APIError(
                {"message": 'relation "chat_history" does not exist', "code": "42P01"}
            )
        return real(name)

    monkeypatch.setattr(main.supabase_admin, "table", table)
    response = ask(client)
    assert response.status_code == 503
    assert "011_chat_insight.sql" in response.json()["detail"]
    assert not gemini.prompts


# ---- Riwayat ------------------------------------------------------------------------


def test_riwayat_per_materi(client, fake_db, lesson, gemini, clock):
    assert client.get("/student/materials/m1/chat").json() == {
        "messages": [],
        "remaining_today": 30,
        "daily_limit": 30,
    }
    ask(client, "Daun untuk apa?")
    clock["now"] = NOW + timedelta(minutes=1)
    # Jawaban bukan JSON: tanpa transkrip, tetap tersimpan sebagai pertanyaan
    # suara.
    gemini.answer = "Akar menyerap air."
    assert ask_voice(client).status_code == 200
    # Riwayat siswa lain dan materi lain tidak ikut.
    fake_db["chat_history"] += [
        {"id": "x1", "user_id": "lain", "material_id": "m1", "role": "user",
         "content": "punya orang lain", "created_at": NOW.isoformat()},
        {"id": "x2", "user_id": lesson.student_id, "material_id": "m9",
         "role": "user", "content": "materi lain", "created_at": NOW.isoformat()},
    ]
    body = client.get("/student/materials/m1/chat").json()
    assert [(m["role"], m["content"]) for m in body["messages"]] == [
        ("user", "Daun untuk apa?"),
        ("assistant", "Fotosintesis terjadi di daun."),
        ("user", "Pertanyaan suara"),
        ("assistant", "Akar menyerap air."),
    ]
    assert body["messages"][2]["is_voice"] is True
    # Jatah harian dihitung dari semua materi, termasuk pertanyaan di m9.
    assert body["remaining_today"] == 27


def test_urutan_riwayat_memakai_waktu_bukan_teks(client, fake_db, lesson, gemini, clock):
    base = {"user_id": lesson.student_id, "material_id": "m1"}
    fake_db["chat_history"] = [
        {**base, "id": "b", "role": "assistant", "content": "kedua",
         "created_at": "2026-12-03T03:00:00.001+00:00"},
        {**base, "id": "a", "role": "user", "content": "pertama",
         "created_at": "2026-12-03T03:00:00+00:00"},
        {**base, "id": "d", "role": "assistant", "content": "keempat",
         "created_at": "2026-12-03T10:00:01.001+07:00"},
        {**base, "id": "c", "role": "user", "content": "ketiga",
         "created_at": "2026-12-03T10:00:01+07:00"},
    ]
    body = client.get("/student/materials/m1/chat").json()
    assert [m["content"] for m in body["messages"]] == [
        "pertama", "kedua", "ketiga", "keempat"
    ]
    ask(client, "Lanjut?")
    nl = chr(10)
    assert (
        "user: pertama" + nl + "model: kedua" + nl + "user: ketiga" + nl
        + "model: keempat" + nl + "user: Lanjut?"
    ) in gemini.prompts[0]


def test_riwayat_hanya_untuk_siswa_anggota(client, login, fake_db, lesson, clock):
    login("student", "Orang Luar")
    assert client.get("/student/materials/m1/chat").status_code == 403
    login("teacher", "Guru")
    assert client.get("/student/materials/m1/chat").status_code == 403


# ---- Sisa pertanyaan ------------------------------------------------------------------


def test_sisa_pertanyaan_berkurang_tiap_jawaban(client, fake_db, lesson, gemini, clock):
    assert client.get("/student/materials/m1/chat").json()["remaining_today"] == 30
    assert ask(client).json()["remaining_today"] == 29
    clock["now"] = NOW + timedelta(minutes=1)
    assert ask(client).json()["remaining_today"] == 28
    clock["now"] = NOW + timedelta(minutes=2)
    gemini.answer = voice_reply("Akar gunanya apa?", "Akar menyerap air.")
    assert ask_voice(client, data=wav()).json()["remaining_today"] == 27
    assert client.get("/student/materials/m1/chat").json()["remaining_today"] == 27

    # Pertanyaan yang gagal tidak mengurangi jatah.
    gemini.answer = RuntimeError("rusak")
    assert ask(client).status_code == 502
    assert client.get("/student/materials/m1/chat").json()["remaining_today"] == 27


def test_sisa_pertanyaan_dengan_waktu_tanpa_zona(client, fake_db, lesson, gemini, clock):
    """Tabel chat_history buatan manual bisa menyimpan waktu tanpa zona
    (dianggap UTC). Tetap terhitung dengan benar."""
    def row(i, created):
        return {"id": f"r{i}", "user_id": lesson.student_id, "material_id": "m1",
                "role": "user", "content": "x", "created_at": created}

    fake_db["chat_history"] = [
        row(1, "2026-12-03T02:00:00"),  # 09.00 WIB hari ini
        row(2, "2026-12-02T18:00:00.123456"),  # 01.00 WIB hari ini
        row(3, "2026-12-02T16:59:59"),  # 23.59 WIB kemarin
        row(4, "2026-12-01T03:00:00+00:00"),  # dua hari lalu
    ]
    assert main.chat_used_today(lesson.student_id) == 2
    assert client.get("/student/materials/m1/chat").json()["remaining_today"] == 28


def test_sisa_tetap_berkurang_kalau_hitungan_ulang_tertinggal(
    client, fake_db, lesson, gemini, clock, monkeypatch, caplog
):
    """Kalau hitungan setelah menyimpan belum memuat pertanyaan baru (misalnya
    replika database tertinggal), sisa tetap berkurang satu dan dicatat."""
    counts = iter([3, 3])
    monkeypatch.setattr(main, "chat_used_today", lambda *a, **k: next(counts))
    with caplog.at_level(logging.WARNING, logger="main"):
        assert ask(client).json()["remaining_today"] == 26
    assert any("CHAT_HITUNG_TIDAK_COCOK" in r.getMessage() for r in caplog.records)


def test_tiga_pertanyaan_berturut_turut_dengan_satu_gagal(
    client, fake_db, lesson, gemini, clock, monkeypatch
):
    """Pertanyaan 1 berhasil, pertanyaan 2 gagal (Gemini 400), pertanyaan 3
    berhasil. Yang gagal tidak disimpan, tidak mengurangi jatah, dan tidak
    ikut dikirim ke Gemini. Setiap permintaan: riwayat user/model bergantian,
    diawali user, instruksi di system_instruction."""
    answers = iter(
        [
            "Fotosintesis terjadi di daun.",
            GeminiError(400, "INVALID_ARGUMENT", "Request contains an invalid argument."),
            "Akar menyerap air dari tanah.",
        ]
    )
    real = gemini.generate_content

    def next_answer(model, contents, config=None):
        gemini.answer = next(answers)
        return real(model, contents, config)

    monkeypatch.setattr(gemini, "generate_content", next_answer)

    first = ask(client, "Fotosintesis di mana?")
    assert first.status_code == 200 and first.json()["remaining_today"] == 29

    clock["now"] = NOW + timedelta(minutes=1)
    second = ask(client, "Daun warnanya apa?")
    assert second.status_code == 502
    assert second.json()["detail"] == main.CHAT_FAILED_DETAIL
    assert len(fake_db["chat_history"]) == 2
    assert client.get("/student/materials/m1/chat").json()["remaining_today"] == 29

    clock["now"] = NOW + timedelta(minutes=2)
    third = ask(client, "Akar untuk apa?")
    assert third.status_code == 200, third.text
    assert third.json()["remaining_today"] == 28

    for contents, config in zip(gemini.contents, gemini.configs):
        roles = [c.role for c in contents]
        assert roles[0] == "user" and roles[-1] == "user"
        assert set(roles) <= {"user", "model"}
        assert all(roles[i] != roles[i + 1] for i in range(len(roles) - 1))
        assert all(p.text for c in contents for p in c.parts)
        assert "ATURAN MENJAWAB" in config["system_instruction"]
        assert all(
            "ATURAN MENJAWAB" not in (p.text or "") for c in contents for p in c.parts
        )
    third_request = [(c.role, c.parts[0].text) for c in gemini.contents[2]]
    assert third_request == [
        ("user", "Fotosintesis di mana?"),
        ("model", "Fotosintesis terjadi di daun."),
        ("user", "Akar untuk apa?"),
    ]
    body = client.get("/student/materials/m1/chat").json()
    assert [m["content"] for m in body["messages"]] == [
        "Fotosintesis di mana?",
        "Fotosintesis terjadi di daun.",
        "Akar untuk apa?",
        "Akar menyerap air dari tanah.",
    ]
    assert body["remaining_today"] == 28


def test_riwayat_lama_yang_rusak_tidak_membuat_gemini_menolak(
    client, fake_db, lesson, gemini, clock
):
    """Baris lama (role "ai", pertanyaan tanpa jawaban, pesan kosong) tetap
    menghasilkan riwayat yang sah untuk Gemini."""
    base = {"user_id": lesson.student_id, "material_id": "m1"}

    def row(i, role, content):
        return {**base, "id": f"r{i}", "role": role, "content": content,
                "created_at": (NOW - timedelta(hours=1) + timedelta(seconds=i)).isoformat()}

    fake_db["chat_history"] = [
        row(1, "ai", "jawaban tanpa pertanyaan"),
        row(2, "user", "satu"),
        row(3, "user", "satu lagi"),
        row(4, "ai", "jawab satu"),
        row(5, "user", ""),
        row(6, "user", "gagal tanpa jawaban"),
    ]
    assert ask(client, "Dua?").status_code == 200
    assert [(c.role, c.parts[0].text) for c in gemini.contents[0]] == [
        # Pertanyaan berurutan digabung; yang terakhir tanpa jawaban dibuang.
        ("user", "satu" + chr(10) + "satu lagi"),
        ("model", "jawab satu"),
        ("user", "Dua?"),
    ]
