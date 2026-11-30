"""Guru menghapus materi draf beserta halaman, gambar, soal, dan berkasnya."""

import main
from test_delete_subject import (  # noqa: F401  (fixture)
    ALL_CHILD_TABLES,
    act_as,
    foreign_keys,
    kelas,
    storage,
)


def jadikan_draf(fake_db, material_id="m1"):
    material = next(m for m in fake_db["materials"] if m["id"] == material_id)
    material["is_published"] = False
    material["source_path"] = f"guru/{material_id}/source.mp4"
    return material


def test_hapus_draf_menghapus_semua_isi(client, kelas, fake_db, storage):
    material = jadikan_draf(fake_db)
    storage.files[("material-files", material["source_path"])] = b"video"

    response = client.delete("/teacher/materials/m1")
    assert response.status_code == 200, response.text
    assert response.json() == {
        "message": "Materi dihapus",
        "material_id": "m1",
        "title": "Tumbuhan",
    }
    # Halaman, gambar, kuis, soal, jawaban, dan materinya hilang.
    for table in ALL_CHILD_TABLES - {"subject_students"}:
        rows = fake_db.get(table, [])
        assert not any("ipa" in str(row.values()) for row in rows), table
        assert not any(row.get("id") == "m1" for row in rows), table
    # Berkas di ketiga bucket ikut terhapus; materi kelas lain utuh.
    assert sorted(storage.files) == [
        ("material-images", "lain.png"),
        ("materials-pdf", "lain.pdf"),
    ]
    assert [m["id"] for m in fake_db["materials"]] == ["lain"]
    # Kelas dan anggotanya tetap ada.
    assert len(fake_db["subject_students"]) == 2


def test_materi_terbit_tidak_bisa_dihapus(client, kelas, fake_db):
    response = client.delete("/teacher/materials/m1")
    assert response.status_code == 409
    assert "sudah terbit" in response.json()["detail"]
    assert "m1" in [m["id"] for m in fake_db["materials"]]
    assert any("ipa" in str(r.values()) for r in fake_db["questions"])


def test_materi_masih_diproses_tidak_bisa_dihapus(client, kelas, fake_db):
    jadikan_draf(fake_db)["conversion_status"] = "processing"
    response = client.delete("/teacher/materials/m1")
    assert response.status_code == 409
    assert "masih diproses" in response.json()["detail"]


def test_materi_gagal_tetap_bisa_dihapus(client, kelas, fake_db):
    material = next(m for m in fake_db["materials"] if m["id"] == "m1")
    material["conversion_status"] = "failed"
    assert client.delete("/teacher/materials/m1").status_code == 200
    assert "m1" not in [m["id"] for m in fake_db["materials"]]


def test_guru_lain_dan_siswa_tidak_boleh_menghapus(client, kelas, fake_db, login):
    jadikan_draf(fake_db, "lain")
    # Materi "lain" milik guru lain: dianggap tidak ada.
    assert client.delete("/teacher/materials/lain").status_code == 404
    act_as(kelas.student)
    assert client.delete("/teacher/materials/m1").status_code == 403
    assert {"m1", "lain"} <= {m["id"] for m in fake_db["materials"]}


def test_proses_ai_materi_dihentikan(client, kelas, fake_db, monkeypatch):
    jadikan_draf(fake_db)
    cancelled = []
    monkeypatch.setattr(main, "cancel_ai_jobs", lambda ids: cancelled.append(list(ids)))
    assert client.delete("/teacher/materials/m1").status_code == 200
    assert cancelled and all(ids == ["m1"] for ids in cancelled)
