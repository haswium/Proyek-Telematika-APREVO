"""Bank materi bersama: bagikan, cari, baca, salin, ubah, perbarui, tarik."""

import pytest

import main


class FakeBucket:
    def __init__(self, storage, name):
        self.storage = storage
        self.name = name

    def upload(self, path, file, file_options):
        self.storage.files[(self.name, path)] = file

    def copy(self, from_path, to_path):
        key = (self.name, from_path)
        if key not in self.storage.files:
            raise RuntimeError(f"Object not found: {from_path}")
        self.storage.files[(self.name, to_path)] = self.storage.files[key]
        return {"path": to_path}

    def remove(self, paths):
        for path in paths:
            self.storage.files.pop((self.name, path), None)


class FakeStorage:
    def __init__(self):
        self.files = {}

    def from_(self, bucket):
        return FakeBucket(self, bucket)


@pytest.fixture
def storage(fake_db, monkeypatch):
    fake = FakeStorage()
    monkeypatch.setattr(main.supabase_admin, "storage", fake, raising=False)
    return fake


@pytest.fixture
def bank(client, login, fake_db, storage):
    """Bu Rina punya materi terbit berisi 2 halaman, 1 gambar, dan audio."""
    owner = login("teacher", "Bu Rina")
    subject = client.post("/teacher/subjects", json={"name": "7A"}).json()["subject"]
    fake_db.setdefault("materials", []).append(
        {
            "id": "m1",
            "title": "Persamaan Linear",
            "teacher_id": owner,
            "subject_id": subject["id"],
            "is_published": True,
            "file_url": "",
            "created_at": "2026-10-01",
            "source_type": "audio",
            "source_path": f"{owner}/m1/source.mp3",
            "audio_duration_seconds": 120,
            "conversion_status": "ready",
            "ai_generated": True,
            "curriculum_cp_kode": "MAT.D.ALJ",
        }
    )
    fake_db.setdefault("material_sections", []).extend(
        [
            {
                "id": "s1",
                "material_id": "m1",
                "position": 1,
                "title": "Pengertian",
                "content": "Timbangan seimbang seperti x + 3 = 7.\n[[gambar:foto-1]]",
                "image_count": 1,
            },
            {
                "id": "s2",
                "material_id": "m1",
                "position": 2,
                "title": "Ringkasan",
                "content": "- Persamaan punya tanda =",
                "image_count": 0,
            },
        ]
    )
    fake_db.setdefault("material_images", []).append(
        {
            "id": "i1",
            "material_id": "m1",
            "image_key": "foto-1",
            "page_number": 1,
            "image_url": f"{owner}/m1/images/foto-1.jpg",
            "description": "Timbangan dua lengan.",
            "is_decorative": False,
        }
    )
    storage.files[("material-images", f"{owner}/m1/images/foto-1.jpg")] = b"jpg"
    storage.files[("material-files", f"{owner}/m1/source.mp3")] = b"mp3"
    return owner, subject


def share(client, **extra):
    return client.post(
        "/teacher/bank",
        json={"material_id": "m1", "cp_kode": "MAT.D.ALJ", "kelas": 7, **extra},
    )


def other_teacher(client, login, name="Pak Budi"):
    teacher = login("teacher", name)
    subject = client.post("/teacher/subjects", json={"name": "7B"}).json()["subject"]
    return teacher, subject


# ---- Bagikan ----------------------------------------------------------------------


def test_bagikan_menyalin_isi_dan_berkas(client, fake_db, storage, bank):
    owner, _ = bank
    response = share(client, description="  Untuk   pemula ")
    assert response.status_code == 201
    entry = response.json()["entry"]
    assert entry["title"] == "Persamaan Linear"
    assert entry["description"] == "Untuk pemula"
    assert entry["mapel_nama"] == "Matematika"
    assert entry["elemen"] == "Aljabar"
    assert entry["owner_name"] == "Bu Rina"
    assert entry["is_mine"] is True
    assert entry["page_count"] == 2
    assert entry["use_count"] == 0
    assert entry["ai_generated"] is True

    entry_id = entry["id"]
    assert [s["title"] for s in fake_db["material_bank_sections"]] == ["Pengertian", "Ringkasan"]
    image = fake_db["material_bank_images"][0]
    assert image["image_url"] == f"bank/{entry_id}/images/foto-1.jpg"
    assert ("material-images", image["image_url"]) in storage.files
    row = fake_db["material_bank_entries"][0]
    assert row["source_path"] == f"bank/{entry_id}/source.mp3"
    assert ("material-files", row["source_path"]) in storage.files
    assert "timbangan" in row["search_text"]


@pytest.mark.parametrize(
    "change, status, message",
    [
        ({"is_published": False}, 409, "Terbitkan"),
        ({"conversion_status": "processing"}, 409, "belum selesai"),
    ],
)
def test_hanya_materi_terbit_yang_selesai(client, fake_db, bank, change, status, message):
    fake_db["materials"][0].update(change)
    response = share(client)
    assert response.status_code == status
    assert message in response.json()["detail"]
    assert not fake_db.get("material_bank_entries")


def test_cp_harus_cocok_dengan_kelas(client, fake_db, bank):
    assert share(client, kelas=10).status_code == 422
    assert share(client, cp_kode="MAT.Z.XX").status_code == 404


def test_materi_guru_lain_tidak_bisa_dibagikan(client, login, fake_db, bank):
    other_teacher(client, login)
    assert share(client).status_code == 404


def test_tidak_bisa_dibagikan_dua_kali(client, fake_db, bank):
    assert share(client).status_code == 201
    second = share(client)
    assert second.status_code == 409
    assert "sudah ada di bank" in second.json()["detail"]


def test_gagal_menyalin_berkas_tidak_meninggalkan_entri(client, fake_db, storage, bank):
    owner, _ = bank
    storage.files.pop(("material-files", f"{owner}/m1/source.mp3"))
    response = share(client)
    assert response.status_code == 500
    assert not fake_db.get("material_bank_entries")
    assert not fake_db.get("material_bank_sections")
    assert not any(path.startswith("bank/") for _, path in storage.files)


# ---- Cari dan baca -----------------------------------------------------------------


def test_guru_lain_mencari_dan_membaca_tanpa_email(client, login, fake_db, bank):
    entry_id = share(client).json()["entry"]["id"]
    other_teacher(client, login)

    def search(**params):
        return client.get("/teacher/bank", params=params).json()

    found = search(mapel="matematika", kelas=7)
    assert found["total"] == 1
    item = found["entries"][0]
    assert item["owner_name"] == "Bu Rina"
    assert item["is_mine"] is False
    assert "@" not in str(found)

    assert search(elemen="aljabar")["total"] == 1
    assert search(elemen="Bilangan")["total"] == 0
    assert search(kelas=8)["total"] == 0
    assert search(mapel="ipa")["total"] == 0
    assert search(q="timbangan persamaan")["total"] == 1
    assert search(q="timbangan fotosintesis")["total"] == 0
    assert search(mine=True)["total"] == 0

    detail = client.get(f"/teacher/bank/{entry_id}").json()
    assert [s["title"] for s in detail["sections"]] == ["Pengertian", "Ringkasan"]
    assert detail["images"][0]["description"] == "Timbangan dua lengan."
    assert "image_url" not in detail["images"][0]


def test_nama_berupa_email_disembunyikan(client, fake_db, bank):
    owner, _ = bank
    next(u for u in fake_db["users"] if u["id"] == owner)["name"] = "rina@sekolah.id"
    entry = share(client).json()["entry"]
    assert entry["owner_name"] == "Guru APREVO"


def test_urut_dari_yang_paling_sering_dipakai(client, login, fake_db, bank):
    entry_id = share(client).json()["entry"]["id"]
    fake_db["material_bank_entries"].append(
        {
            **fake_db["material_bank_entries"][0],
            "id": "lain",
            "title": "Bilangan Bulat",
            "source_material_id": None,
            "use_count": 0,
        }
    )
    fake_db["material_bank_entries"][0]["use_count"] = 5
    titles = [e["title"] for e in client.get("/teacher/bank").json()["entries"]]
    assert titles == ["Persamaan Linear", "Bilangan Bulat"]
    assert entry_id


def test_siswa_tidak_bisa_membuka_bank(client, login, fake_db):
    login("student")
    assert client.get("/teacher/bank").status_code == 403


def test_tanpa_migrasi_010_pesannya_jelas(client, login, fake_db, monkeypatch):
    login("teacher")
    real_table = main.supabase_admin.table

    def table(name):
        if name.startswith("material_bank"):
            raise main.APIError(
                {"message": 'relation "material_bank_entries" does not exist', "code": "42P01"}
            )
        return real_table(name)

    monkeypatch.setattr(main.supabase_admin, "table", table)
    response = client.get("/teacher/bank")
    assert response.status_code == 503
    assert "010_bank_materi.sql" in response.json()["detail"]


# ---- Salin ke kelas ------------------------------------------------------------------


def test_salinan_berdiri_sendiri_dan_penghitung_naik(client, login, fake_db, storage, bank):
    entry_id = share(client).json()["entry"]["id"]
    teacher, subject = other_teacher(client, login)
    response = client.post(f"/teacher/bank/{entry_id}/copy", json={"subject_id": subject["id"]})
    assert response.status_code == 201
    copy = response.json()["material"]
    assert copy["is_published"] is False
    assert copy["section_count"] == 2
    assert copy["conversion"]["status"] == "ready"
    row = next(m for m in fake_db["materials"] if m["id"] == copy["id"])
    assert row["teacher_id"] == teacher
    assert row["copied_from_bank_id"] == entry_id
    assert row["ai_generated"] is True
    assert row["curriculum_cp_kode"] == "MAT.D.ALJ"
    assert row["source_path"] == f"{teacher}/{copy['id']}/source.mp3"
    assert ("material-files", row["source_path"]) in storage.files
    image = next(i for i in fake_db["material_images"] if i["material_id"] == copy["id"])
    assert image["image_url"] == f"{teacher}/{copy['id']}/images/foto-1.jpg"
    assert ("material-images", image["image_url"]) in storage.files

    # Mengubah salinan tidak mengubah bank.
    section = next(
        s for s in fake_db["material_sections"]
        if s["material_id"] == copy["id"] and s["position"] == 1
    )
    patched = client.patch(
        f"/teacher/materials/{copy['id']}/sections/{section['id']}",
        json={"title": "Judul baru", "content": "Isi baru.\n[[gambar:foto-1]]"},
    )
    assert patched.status_code == 200, patched.text
    bank_page = client.get(f"/teacher/bank/{entry_id}").json()["sections"][0]
    assert bank_page["title"] == "Pengertian"

    found = client.get("/teacher/bank").json()["entries"][0]
    assert found["use_count"] == 1

    # Salinan bisa dihapus tanpa menyentuh berkas bank.
    assert client.delete(f"/teacher/materials/{copy['id']}").status_code == 200
    assert ("material-images", f"bank/{entry_id}/images/foto-1.jpg") in storage.files


def test_salin_hanya_ke_kelas_sendiri(client, login, fake_db, bank):
    _, own_subject = bank
    entry_id = share(client).json()["entry"]["id"]
    other_teacher(client, login)
    response = client.post(
        f"/teacher/bank/{entry_id}/copy", json={"subject_id": own_subject["id"]}
    )
    assert response.status_code in (403, 404)


# ---- Ubah, perbarui, tarik (hanya pembuat) -------------------------------------------


def test_hanya_pembuat_yang_bisa_mengubah_dan_menarik(client, login, fake_db, bank):
    entry_id = share(client).json()["entry"]["id"]
    other_teacher(client, login)
    assert client.patch(f"/teacher/bank/{entry_id}", json={"title": "X"}).status_code == 403
    assert client.post(f"/teacher/bank/{entry_id}/refresh").status_code == 403
    assert client.delete(f"/teacher/bank/{entry_id}").status_code == 403
    assert fake_db["material_bank_entries"][0]["title"] == "Persamaan Linear"


def test_pembuat_mengubah_info(client, fake_db, bank):
    entry_id = share(client).json()["entry"]["id"]
    response = client.patch(
        f"/teacher/bank/{entry_id}",
        json={"title": "Aljabar Dasar", "cp_kode": "MAT.D.BIL", "kelas": 8, "description": "Baru"},
    )
    assert response.status_code == 200
    entry = response.json()["entry"]
    assert entry["title"] == "Aljabar Dasar"
    assert entry["elemen"] == "Bilangan"
    assert entry["kelas"] == 8
    assert "aljabar dasar" in fake_db["material_bank_entries"][0]["search_text"]
    bad = client.patch(f"/teacher/bank/{entry_id}", json={"kelas": 1})
    assert bad.status_code == 422


def test_perbarui_isi_dari_materi_asal(client, fake_db, storage, bank):
    entry_id = share(client).json()["entry"]["id"]
    fake_db["material_sections"].append(
        {
            "id": "s3",
            "material_id": "m1",
            "position": 3,
            "title": "Latihan",
            "content": "Hitung 2 × 3 = 6.",
            "image_count": 0,
        }
    )
    response = client.post(f"/teacher/bank/{entry_id}/refresh")
    assert response.status_code == 200
    assert response.json()["entry"]["page_count"] == 3
    titles = [s["title"] for s in client.get(f"/teacher/bank/{entry_id}").json()["sections"]]
    assert titles == ["Pengertian", "Ringkasan", "Latihan"]
    assert len(fake_db["material_bank_images"]) == 1


def test_tarik_menghapus_isi_bank_tetapi_salinan_tetap(client, login, fake_db, storage, bank):
    owner_id, _ = bank
    entry_id = share(client).json()["entry"]["id"]
    teacher, subject = other_teacher(client, login)
    copy_id = client.post(
        f"/teacher/bank/{entry_id}/copy", json={"subject_id": subject["id"]}
    ).json()["material"]["id"]

    # Kembali sebagai pembuat.
    main.app.dependency_overrides[main.get_current_user] = lambda: {
        "user": type("U", (), {"id": owner_id})(),
        "access_token": "token",
    }
    response = client.delete(f"/teacher/bank/{entry_id}")
    assert response.status_code == 200
    assert response.json()["title"] == "Persamaan Linear"
    assert fake_db["material_bank_entries"][0]["withdrawn_at"]
    assert not fake_db["material_bank_sections"]
    assert not any(path.startswith("bank/") for _, path in storage.files)
    assert client.get("/teacher/bank").json()["total"] == 0
    assert client.get(f"/teacher/bank/{entry_id}").status_code == 404
    # Materi asal dan salinan guru lain tidak berubah.
    assert any(m["id"] == "m1" for m in fake_db["materials"])
    assert any(m["id"] == copy_id for m in fake_db["materials"])
    assert ("material-images", f"{teacher}/{copy_id}/images/foto-1.jpg") in storage.files
    # Setelah ditarik, materi yang sama boleh dibagikan lagi.
    assert share(client).status_code == 201
