"""Insight AI untuk guru: ringkasan progres kelas atau satu siswa."""

import json
from types import SimpleNamespace

import pytest

import ai_insight
import main
from test_progress import kelas  # noqa: F401  (fixture)
from test_progress import as_user


GOOD = {
    "ringkasan": "Nilai kelas naik di materi Tumbuhan, tetapi turun di Fotosintesis.",
    "jelaskan_ulang": [
        {
            "materi": 2,
            "topik": "Fotosintesis",
            "alasan": "Rata-rata post-test **lebih rendah** dari pre-test.",
            "halaman": [1, 99],
            "soal": [{"kuis": "post", "nomor": 1}, {"kuis": "post", "nomor": 7}],
        },
        {"materi": 9, "topik": "Tidak ada", "alasan": "Materi karangan."},
    ],
    "perlu_perhatian": [
        {"siswa": "s3", "alasan": "Belum mengerjakan kuis."},
        {"siswa": "S3", "alasan": "Ganda."},
        {"siswa": "S9", "alasan": "Kode karangan."},
    ],
    "naik_terbanyak": [{"siswa": "S1", "alasan": "Naik 25 poin."}],
    "kekuatan": ["Materi Tumbuhan dikuasai."],
    "saran": ["Ulangi halaman 1 Fotosintesis.", "Ajak Citra mengerjakan pre-test."],
}


class FakeGemini:
    def __init__(self, answer):
        self.answer = answer
        self.prompts = []
        self.models = self

    def generate_content(self, model, contents, config):
        self.prompts.append(contents)
        if isinstance(self.answer, Exception):
            raise self.answer
        text = self.answer if isinstance(self.answer, str) else json.dumps(self.answer)
        return SimpleNamespace(text=text)


@pytest.fixture
def gemini(monkeypatch):
    fake = FakeGemini(GOOD)
    monkeypatch.setattr(ai_insight, "gemini_client", lambda: fake)
    return fake


@pytest.fixture
def setup(kelas, fake_db):  # noqa: F811
    fake_db.setdefault("questions", []).extend(
        [
            {"id": "post2-q1", "quiz_id": "post2", "question": "Fotosintesis terjadi di?"},
            {"id": "post2-q2", "quiz_id": "post2", "question": "Hasil fotosintesis?"},
        ]
    )
    andi = kelas.students["Andi"]
    fake_db.setdefault("answers", []).extend(
        [
            {"attempt_id": f"post2-{andi}-8", "question_id": "post2-q1", "is_correct": False},
            {"attempt_id": f"post2-{andi}-8", "question_id": "post2-q2", "is_correct": True},
        ]
    )
    fake_db.setdefault("material_sections", []).extend(
        [
            {"id": "s-a", "material_id": "m2", "position": 1, "title": "A", "content": "x"},
            {"id": "s-b", "material_id": "m2", "position": 2, "title": "B", "content": "y"},
        ]
    )
    fake_db.setdefault("chat_history", []).extend(
        [
            {"material_id": "m2", "user_id": andi, "role": "user",
             "content": "Apa itu klorofil?"},
            {"material_id": "m2", "user_id": andi, "role": "assistant",
             "content": "Zat hijau daun."},
            {"material_id": "m2", "user_id": andi, "role": "user",
             "content": "apa itu  klorofil"},
            {"material_id": "m2", "user_id": andi, "role": "user",
             "content": "[Pertanyaan suara]"},
            # Materi kelas lain tidak ikut.
            {"material_id": "lain", "user_id": andi, "role": "user",
             "content": "Rahasia kelas lain?"},
        ]
    )
    return kelas


def start(client, kelas, student_id=None):
    body = {"student_id": student_id} if student_id else {}
    return client.post(f"/teacher/subjects/{kelas.id}/insight", json=body)


def test_insight_kelas_dibuat_dan_rujukan_dicek(client, setup, gemini, fake_db):
    response = start(client, setup)
    assert response.status_code == 202, response.text
    assert response.json()["job"]["status"] == "running"

    prompt = gemini.prompts[0]
    # Siswa disebut dengan kode dan nama depan, tanpa email atau id.
    assert '"kode": "S1"' in prompt and setup.students["Andi"] not in prompt
    assert "Fotosintesis terjadi di?" in prompt
    # Pertanyaan chat yang sama digabung; jawaban AI, pertanyaan suara tanpa
    # transkrip, dan materi kelas lain tidak dikirim.
    assert '"jumlah": 2' in prompt
    assert "Zat hijau" not in prompt and "Pertanyaan suara" not in prompt
    assert "Rahasia" not in prompt

    data = client.get(f"/teacher/subjects/{setup.id}/insight").json()
    assert data["job"]["status"] == "idle"
    insight = data["insight"]
    assert insight["ai_generated"] is True and insight["created_at"]
    assert insight["scope"] == "class"
    # Materi 9 tidak ada, halaman 99 dan soal 7 dibuang, markdown dihapus.
    assert len(insight["reteach"]) == 1
    reteach = insight["reteach"][0]
    assert reteach["material_id"] == "m2" and reteach["pages"] == [1]
    assert reteach["questions"] == [
        {"kind": "post", "number": 1, "text": "Fotosintesis terjadi di?"}
    ]
    assert "*" not in reteach["reason"]
    # Kode siswa dicocokkan tanpa peduli huruf, ganda dan karangan dibuang.
    assert [s["name"] for s in insight["attention"]] == ["Citra"]
    andi = insight["top_improvers"][0]
    assert andi["name"] == "Andi"
    # Kenaikan dari data: Tumbuhan 60 -> 85 (+25), Fotosintesis 80 -> 70 (-10).
    assert andi["average_gain"] == 7.5
    assert len(insight["actions"]) == 2
    assert fake_db["ai_insights"][0]["created_by"] == setup.teacher_id


def test_buat_ulang_menampilkan_yang_terbaru(client, setup, gemini, fake_db):
    start(client, setup)
    fake_db["ai_insights"][0]["created_at"] = "2026-01-01T00:00:00+00:00"
    gemini.answer = {**GOOD, "ringkasan": "Versi kedua."}
    start(client, setup)
    assert len(fake_db["ai_insights"]) == 2
    data = client.get(f"/teacher/subjects/{setup.id}/insight").json()
    assert data["insight"]["summary"] == "Versi kedua."


def test_insight_satu_siswa(client, setup, gemini):
    andi = setup.students["Andi"]
    assert start(client, setup, andi).status_code == 202
    prompt = gemini.prompts[0]
    assert "SATU SISWA" in prompt and "Budi" not in prompt
    data = client.get(
        f"/teacher/subjects/{setup.id}/insight", params={"student_id": andi}
    ).json()
    assert data["insight"]["scope"] == "student"
    assert data["insight"]["attention"] == [] and data["insight"]["top_improvers"] == []
    # Insight kelas tetap kosong.
    assert client.get(f"/teacher/subjects/{setup.id}/insight").json()["insight"] is None


def test_jawaban_ai_rusak_jadi_status_gagal(client, setup, gemini):
    gemini.answer = "bukan json"
    assert start(client, setup).status_code == 202
    job = client.get(f"/teacher/subjects/{setup.id}/insight").json()["job"]
    assert job["status"] == "failed"
    assert "format insight" in job["error"]

    gemini.answer = {**GOOD, "saran": ["Satu saja."]}
    start(client, setup)
    job = client.get(f"/teacher/subjects/{setup.id}/insight").json()["job"]
    assert "saran" in job["error"]


def test_belum_ada_nilai_ditolak(client, login, fake_db, gemini):
    from test_endpoints import setup_subject

    _, subject, _ = setup_subject(client, login, fake_db)
    response = client.post(f"/teacher/subjects/{subject['id']}/insight", json={})
    assert response.status_code == 409
    assert gemini.prompts == []


def test_hanya_guru_pemilik_dan_anggota(client, setup, gemini, login):
    response = start(client, setup, "orang-lain")
    assert response.status_code == 404
    assert client.get(
        f"/teacher/subjects/{setup.id}/insight", params={"student_id": "orang-lain"}
    ).status_code == 404

    login("teacher", "Guru Lain")
    assert start(client, setup).status_code == 404
    as_user(setup.students["Andi"])
    assert start(client, setup).status_code == 403


def test_tanpa_kunci_gemini(client, setup, monkeypatch):
    monkeypatch.delenv("GEMINI_API_KEY")
    response = start(client, setup)
    assert response.status_code == 503


def test_tanpa_migrasi_011_pesannya_jelas(client, setup, gemini, monkeypatch):
    real = main.supabase_admin.table

    def table(name):
        if name == "ai_insights":
            raise main.APIError(
                {"message": 'relation "ai_insights" does not exist', "code": "42P01"}
            )
        return real(name)

    monkeypatch.setattr(main.supabase_admin, "table", table)
    for response in (start(client, setup), client.get(f"/teacher/subjects/{setup.id}/insight")):
        assert response.status_code == 503
        assert "011_chat_insight.sql" in response.json()["detail"]
    assert gemini.prompts == []


def test_nama_depan_ganda_diberi_inisial():
    assert ai_insight.first_names(["Andi Saputra", "Andi Wijaya", "Budi", ""]) == [
        "Andi S.",
        "Andi W.",
        "Budi",
        "Siswa",
    ]
