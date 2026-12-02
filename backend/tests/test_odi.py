"""Tanya Odi: tutor AI siswa yang hanya menjawab dari isi materi."""

from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

import pytest

import ai_odi
import main
from ai_client import MATH_FORMAT_RULES
from test_endpoints import setup_subject

NOW = datetime(2026, 12, 3, 3, 0, tzinfo=timezone.utc)  # 10.00 WIB


class FakeGemini:
    def __init__(self, answer="Fotosintesis terjadi di daun."):
        self.answer = answer
        self.prompts = []
        self.models = self

    def generate_content(self, model, contents, config):
        self.prompts.append(contents)
        if isinstance(self.answer, Exception):
            raise self.answer
        return SimpleNamespace(text=self.answer)


@pytest.fixture
def gemini(monkeypatch):
    fake = FakeGemini()
    monkeypatch.setattr(ai_odi, "gemini_client", lambda: fake)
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


def ask(client, question="Fotosintesis terjadi di mana?", section_id="sec-1"):
    body = {"question": question}
    if section_id:
        body["section_id"] = section_id
    return client.post("/student/materials/m1/odi", json=body)


# ---- Prompt dan jawaban -----------------------------------------------------------


def test_prompt_hanya_dari_materi_dan_tanpa_kunci_jawaban():
    open_questions = [
        ai_odi.OpenQuestion("Proses tumbuhan membuat makanan disebut apa?", ["Fotosintesis"])
    ]
    prompt = ai_odi.build_prompt(
        material_title="Tumbuhan",
        page_number=1,
        page_title="Fotosintesis",
        page_text="Tumbuhan membuat makanan di daun.",
        other_pages=[(2, "Akar", "Akar menyerap air.")],
        question="Di mana fotosintesis terjadi?",
        open_questions=open_questions,
        fase="C",
    )
    assert "Jawab hanya berdasarkan isi materi" in prompt
    assert "sarankan murid bertanya ke guru" in prompt
    assert "Paling banyak 5 kalimat" in prompt
    assert "tanpa markdown" in prompt and "tanpa emoji" in prompt
    assert MATH_FORMAT_RULES.strip() in prompt
    assert "kelas 5 dan 6 SD" in prompt
    assert "halaman 1: Fotosintesis" in prompt
    assert "Halaman 2: Akar\nAkar menyerap air." in prompt
    assert "Proses tumbuhan membuat makanan disebut apa?" in prompt
    assert "jangan sebutkan jawabannya" in prompt
    # Teks soal ikut dikirim, kunci jawabannya tidak.
    assert "Fotosintesis\"" not in prompt and "Fotosintesis'" not in prompt
    assert "is_correct" not in prompt


def test_jawaban_dibersihkan_untuk_talkback():
    raw = (
        "## Jawaban\n**Fotosintesis** terjadi di *daun* 🌿.\n- Butuh cahaya.\n"
        "Satu. Dua. Tiga. Empat. Lima. Enam. Tujuh."
    )
    assert ai_odi.clean_answer(raw) == (
        "Jawaban Fotosintesis terjadi di daun. Butuh cahaya. Satu. Dua. Tiga. Empat."
    )


def test_kebocoran_kunci_hanya_untuk_pertanyaan_yang_mirip_soal():
    quiz = [ai_odi.OpenQuestion("Proses tumbuhan membuat makanan sendiri disebut apa?",
                                ["Fotosintesis"])]
    same = "Proses tumbuhan membuat makanan sendiri disebut apa ya?"
    assert ai_odi.leaks_answer(same, "Jawabannya fotosintesis.", quiz)
    assert not ai_odi.leaks_answer(same, "Coba baca lagi halaman 1.", quiz)
    other = "Fotosintesis butuh apa saja?"
    assert not ai_odi.leaks_answer(other, "Fotosintesis butuh cahaya dan air.", quiz)

    tf = [ai_odi.OpenQuestion("Akar menyerap air dari tanah.", true_false=True)]
    assert ai_odi.leaks_answer(
        "Apakah akar menyerap air dari tanah?", "Pernyataan itu benar.", tf
    )


# ---- Endpoint siswa -----------------------------------------------------------------


def test_siswa_bertanya_dan_riwayat_tersimpan(client, fake_db, lesson, gemini, clock):
    response = ask(client, section_id="sec-2")
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["item"]["answer"] == "Fotosintesis terjadi di daun."
    assert body["item"]["blocked"] is False
    assert body["item"]["page_position"] == 2
    assert body["remaining_today"] == 29
    assert "halaman 2: Akar" in gemini.prompts[0]
    assert "Halaman 1: Fotosintesis" in gemini.prompts[0]

    history = client.get("/student/materials/m1/odi").json()
    assert [i["question"] for i in history["items"]] == ["Fotosintesis terjadi di mana?"]
    assert history["remaining_today"] == 29
    row = fake_db["odi_questions"][0]
    assert row["student_id"] == lesson.student_id
    assert row["subject_id"] == lesson.subject["id"]
    assert row["section_id"] == "sec-2"


def test_kunci_kuis_yang_masih_berjalan_ditahan(client, fake_db, lesson, gemini, clock):
    gemini.answer = "Jawabannya fotosintesis."
    body = ask(client, "Proses tumbuhan membuat makanan sendiri disebut apa?").json()
    assert body["item"]["blocked"] is True
    assert body["item"]["answer"] == ai_odi.BLOCKED_ANSWER
    assert "fotosintesis" not in body["item"]["answer"].lower()
    assert fake_db["odi_questions"][0]["blocked"] is True

    gemini.answer = "Bagian itu adalah akar."
    body = ask(client, "Bagian tumbuhan apa yang menyerap air dari tanah?").json()
    assert body["item"]["blocked"] is True


def test_setelah_tenggat_lewat_jawaban_boleh(client, fake_db, lesson, gemini, clock):
    fake_db["quizzes"][0]["deadline_at"] = "2026-01-02T00:00:00+00:00"
    gemini.answer = "Jawabannya fotosintesis."
    body = ask(client, "Proses tumbuhan membuat makanan sendiri disebut apa?").json()
    assert body["item"]["blocked"] is False
    assert "Proses tumbuhan membuat makanan sendiri" not in gemini.prompts[0].split(
        "Pertanyaan murid:"
    )[0]


def test_batas_harian_dengan_pesan_ramah(client, fake_db, lesson, gemini, clock):
    yesterday = (NOW - timedelta(days=1)).isoformat()
    today = NOW.isoformat()
    fake_db["odi_questions"] = [
        {"id": f"old{i}", "student_id": lesson.student_id, "material_id": "m1",
         "question": "x", "answer": "y", "created_at": yesterday}
        for i in range(5)
    ] + [
        {"id": f"new{i}", "student_id": lesson.student_id, "material_id": "m1",
         "question": "x", "answer": "y", "created_at": today}
        for i in range(29)
    ]
    assert ask(client).json()["remaining_today"] == 0
    response = ask(client)
    assert response.status_code == 429
    assert "30 pertanyaanmu hari ini" in response.json()["detail"]
    assert "Besok" in response.json()["detail"]
    assert len(gemini.prompts) == 1

    # Hari berikutnya (WIB) batasnya kembali.
    clock["now"] = NOW + timedelta(days=1)
    assert ask(client).status_code == 200


def test_gemini_sibuk_tidak_menghabiskan_jatah(client, fake_db, lesson, gemini, clock):
    gemini.answer = RuntimeError("429 RESOURCE_EXHAUSTED")
    response = ask(client)
    assert response.status_code == 503
    assert response.json()["detail"] == main.ODI_BUSY_DETAIL
    assert not fake_db.get("odi_questions")


@pytest.mark.parametrize("who", ["outsider", "teacher"])
def test_hanya_siswa_anggota_kelas(client, login, fake_db, lesson, gemini, clock, who):
    login("student" if who == "outsider" else "teacher")
    assert ask(client).status_code == 403
    assert not gemini.prompts


def test_kelas_dihapus_dan_materi_draf_ditolak(client, fake_db, lesson, gemini, clock):
    fake_db["materials"][0]["is_published"] = False
    assert ask(client).status_code == 403
    fake_db["materials"][0]["is_published"] = True
    subject = next(s for s in fake_db["subjects"] if s["id"] == lesson.subject["id"])
    subject["deleted_at"] = "2026-11-01T00:00:00+00:00"
    assert ask(client).status_code == 410
    assert not gemini.prompts


def test_halaman_dari_materi_lain_ditolak(client, fake_db, lesson, gemini, clock):
    assert ask(client, section_id="sec-asing").status_code == 404
    assert ask(client, question="   ").status_code == 422


# ---- Guru ---------------------------------------------------------------------------


def test_guru_melihat_pertanyaan_siswa(client, login, fake_db, lesson, gemini, clock):
    ask(client, "Fotosintesis terjadi di mana?")
    main.app.dependency_overrides[main.get_current_user] = lambda: {
        "user": SimpleNamespace(id=lesson.teacher_id),
        "access_token": "token",
    }
    body = client.get("/teacher/materials/m1/odi-questions").json()
    assert body["total"] == 1
    assert body["student_count"] == 1
    item = body["items"][0]
    assert item["student_name"] == "Sari Wulandari"
    assert item["question"] == "Fotosintesis terjadi di mana?"
    assert item["page_position"] == 1

    login("teacher", "Pak Budi")
    assert client.get("/teacher/materials/m1/odi-questions").status_code == 404


def test_tanpa_migrasi_011_pesannya_jelas(client, fake_db, lesson, gemini, clock, monkeypatch):
    real = main.supabase_admin.table

    def table(name):
        if name == "odi_questions":
            raise main.APIError(
                {"message": 'relation "odi_questions" does not exist', "code": "42P01"}
            )
        return real(name)

    monkeypatch.setattr(main.supabase_admin, "table", table)
    response = ask(client)
    assert response.status_code == 503
    assert "011_tanya_odi_insight.sql" in response.json()["detail"]
