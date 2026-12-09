"""Kamus pelafalan singkatan per kelas (migrasi 012_pelafalan.sql)."""

import pytest
from postgrest.exceptions import APIError

import main
from test_endpoints import setup_subject
from test_images import FakeStorage


@pytest.fixture
def kelas(client, login, fake_db):
    teacher_id, subject, _ = setup_subject(client, login, fake_db)
    owner = main.app.dependency_overrides[main.get_current_user]
    return {"teacher_id": teacher_id, "subject": subject, "owner": owner}


def url(subject, term=None):
    base = f"/teacher/subjects/{subject['id']}/pronunciations"
    return f"{base}/{term}" if term else base


def test_guru_menambah_mengubah_dan_menghapus(client, fake_db, kelas):
    subject = kelas["subject"]
    response = client.put(url(subject), json={"term": "TIK", "reading": " te  i ka "})
    assert response.status_code == 200, response.text
    assert response.json()["pronunciation"] == {"term": "TIK", "reading": "te i ka"}
    client.put(url(subject), json={"term": "BK", "reading": "be ka"})

    # Singkatan yang sama diubah, bukan ditambah.
    client.put(url(subject), json={"term": "TIK", "reading": "tik"})
    body = client.get(url(subject)).json()
    assert body["pronunciations"] == [
        {"term": "BK", "reading": "be ka"},
        {"term": "TIK", "reading": "tik"},
    ]
    row = next(r for r in fake_db["subject_pronunciations"] if r["term"] == "TIK")
    assert row["updated_by"] == kelas["teacher_id"]

    assert client.delete(url(subject, "BK")).status_code == 200
    assert client.delete(url(subject, "BK")).status_code == 404
    assert client.get(url(subject)).json()["pronunciations"] == [
        {"term": "TIK", "reading": "tik"}
    ]


@pytest.mark.parametrize("term", ["Tika", "ipa", "A", "T", "TIK-B", "TIKTIKTIKTIKT", "1TIK"])
def test_singkatan_harus_kata_huruf_besar(client, fake_db, kelas, term):
    response = client.put(url(kelas["subject"]), json={"term": term, "reading": "te i ka"})
    assert response.status_code == 422
    assert "subject_pronunciations" not in fake_db or not fake_db["subject_pronunciations"]


def test_singkatan_dengan_huruf_kecil_boleh(client, kelas):
    response = client.put(url(kelas["subject"]), json={"term": "PPKn", "reading": "pe pe ka en"})
    assert response.status_code == 200, response.text


@pytest.mark.parametrize("reading", ["", "   ", "te<i>ka", "te_i_ka", "x" * 61])
def test_cara_baca_hanya_huruf(client, kelas, reading):
    response = client.put(url(kelas["subject"]), json={"term": "TIK", "reading": reading})
    assert response.status_code == 422
    if reading.strip() and len(reading) <= 60:
        assert "Cara baca" in response.json()["detail"]


def test_ikut_di_daftar_kelas_guru_dan_siswa(client, login, fake_db, kelas):
    subject = kelas["subject"]
    client.put(url(subject), json={"term": "TIK", "reading": "te i ka"})
    teacher_list = client.get("/teacher/subjects").json()["subjects"]
    assert teacher_list[0]["pronunciations"] == [{"term": "TIK", "reading": "te i ka"}]

    login("student", "Budi")
    client.post("/student/subjects/join", json={"code": subject["access_code"]})
    student_list = client.get("/student/subjects").json()["subjects"]
    assert student_list[0]["pronunciations"] == [{"term": "TIK", "reading": "te i ka"}]


def test_hanya_guru_pemilik(client, login, kelas):
    subject = kelas["subject"]
    login("teacher", "Pak Lain")
    assert client.get(url(subject)).status_code == 404
    assert (
        client.put(url(subject), json={"term": "TIK", "reading": "te i ka"}).status_code
        == 404
    )
    login("student", "Budi")
    assert client.get(url(subject)).status_code == 403
    assert (
        client.put(url(subject), json={"term": "TIK", "reading": "te i ka"}).status_code
        == 403
    )


def test_kelas_dihapus_pelafalannya_ikut_terhapus(client, fake_db, kelas, monkeypatch):
    monkeypatch.setattr(main.supabase_admin, "storage", FakeStorage(), raising=False)
    subject = kelas["subject"]
    client.put(url(subject), json={"term": "TIK", "reading": "te i ka"})
    response = client.delete(f"/teacher/subjects/{subject['id']}")
    assert response.status_code == 200, response.text
    assert fake_db["subject_pronunciations"] == []


def test_tanpa_migrasi_012(client, fake_db, kelas, monkeypatch):
    """Daftar kelas tetap jalan; layar pengaturan mendapat pesan jelas."""
    real_table = main.supabase_admin.table

    def table(name):
        if name == "subject_pronunciations":
            raise APIError({"message": "relation does not exist", "code": "42P01"})
        return real_table(name)

    monkeypatch.setattr(main.supabase_admin, "table", table)
    subjects = client.get("/teacher/subjects").json()["subjects"]
    assert subjects[0]["pronunciations"] == []
    response = client.get(url(kelas["subject"]))
    assert response.status_code == 503
    assert "012_pelafalan.sql" in response.json()["detail"]
