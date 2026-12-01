"""Materi baru dari Capaian Pembelajaran, disusun Gemini tiruan."""

import json
from types import SimpleNamespace

import pytest

import ai_materi
import curriculum
import main
from converters import ConversionError
from pdf_sections import tables_in

CP = curriculum.CP_BY_CODE["MAT.D.ALJ"]


def page(title, *blocks):
    return {"title": title, "blocks": list(blocks)}


def paragraph(text):
    return {"type": "paragraph", "text": text}


def good_material(pages=4):
    body = [
        page(
            "Apa itu persamaan linear",
            paragraph("Persamaan linear satu variabel punya satu huruf, misalnya x + 3 = 7."),
            {"type": "subheading", "text": "Ciri-ciri"},
            {"type": "list", "items": ["Ada tanda =", "Pangkat variabelnya satu"]},
            {
                "type": "example",
                "title": "Contoh 1",
                "text": "x + 3 = 7\nx = 7 - 3\nx = 4",
            },
        ),
        page(
            "Menyelesaikan persamaan",
            paragraph("Bayangkan timbangan dengan dua lengan yang seimbang."),
            {
                "type": "table",
                "title": "Langkah",
                "columns": ["Langkah", "Hasil"],
                "rows": [["Kurangi 3 di kedua ruas", "x = 4"]],
            },
        ),
    ]
    while len(body) < pages - 1:
        body.append(page(f"Latihan {len(body)}", paragraph("Coba hitung 2 × 3 = 6.")))
    body.append(page("Ringkasan", {"type": "list", "items": ["Persamaan punya tanda ="]}))
    return {"title": "Persamaan Linear Satu Variabel", "pages": body}


class FakeGemini:
    def __init__(self, answer):
        self.answer = answer
        self.prompts = []
        self.models = self

    def generate_content(self, model, contents, config):
        self.prompts.append(contents)
        text = self.answer if isinstance(self.answer, str) else json.dumps(self.answer)
        return SimpleNamespace(text=text)


@pytest.fixture
def gemini(monkeypatch):
    def install(answer):
        fake = FakeGemini(answer)
        monkeypatch.setattr(ai_materi, "gemini_client", lambda: fake)
        return fake

    return install


# ---- Prompt ---------------------------------------------------------------------


def test_prompt_memuat_cp_usia_aturan_tunanetra_keaslian_dan_matematika():
    prompt = ai_materi.build_prompt(CP, "sedang", "persamaan linear satu variabel")
    assert CP.deskripsi in prompt
    assert "kode MAT.D.ALJ" in prompt
    assert "Fokus materi: persamaan linear satu variabel" in prompt
    assert "SMP kelas 7 sampai 9" in prompt
    assert "Buat 4 sampai 6 halaman" in prompt
    assert 'berjudul "Ringkasan"' in prompt
    assert "Jangan bergantung pada gambar, diagram, grafik, atau warna" in prompt
    assert "sentuhan" in prompt
    assert "Jangan menyalin" in prompt
    from ai_client import MATH_FORMAT_RULES

    assert MATH_FORMAT_RULES.strip() in prompt


def test_prompt_tanpa_topik_dan_usia_fase_a():
    prompt = ai_materi.build_prompt(curriculum.CP_BY_CODE["BIN.A.SIM"], "singkat")
    assert "Fokus materi" not in prompt
    assert "bagian CP yang paling mendasar" in prompt
    assert "kelas 1 dan 2 SD" in prompt
    assert "Buat 2 sampai 3 halaman" in prompt


# ---- Validasi dan konversi ------------------------------------------------------


def test_hasil_diubah_ke_format_halaman_yang_sama_dengan_pdf(gemini):
    fake = gemini(good_material())
    title, converted = ai_materi.generate_material(CP, "sedang", "persamaan")
    assert title == "Persamaan Linear Satu Variabel"
    assert len(fake.prompts) == 1
    sections = converted.sections
    assert [s.title for s in sections] == [
        "Apa itu persamaan linear",
        "Menyelesaikan persamaan",
        "Latihan 2",
        "Ringkasan",
    ]
    first = sections[0].content.split("\n")
    assert first == [
        "Persamaan linear satu variabel punya satu huruf, misalnya x + 3 = 7.",
        "## Ciri-ciri",
        "- Ada tanda =",
        "- Pangkat variabelnya satu",
        "## Contoh 1",
        "x + 3 = 7",
        "x = 7 - 3",
        "x = 4",
    ]
    table = tables_in(sections[1].content)[0]
    assert table == {
        "title": "Langkah",
        "columns": ["Langkah", "Hasil"],
        "rows": [["Kurangi 3 di kedua ruas", "x = 4"]],
    }
    assert converted.images == []


@pytest.mark.parametrize(
    "change, message",
    [
        (lambda m: m["pages"].pop(0), "3 halaman"),
        (lambda m: m["pages"][-1].update(title="Penutup"), "ringkasan"),
        (lambda m: m["pages"][0].update(blocks=[]), "kosong"),
        (lambda m: m.update(title=" "), "judul"),
        (
            lambda m: m["pages"][0]["blocks"].append(paragraph("Perhatikan gambar berikut.")),
            "merujuk gambar",
        ),
        (
            lambda m: m["pages"][1]["blocks"].append(paragraph("Lihat diagram di bawah.")),
            "merujuk gambar",
        ),
        (
            lambda m: m["pages"][1]["blocks"][1]["rows"].append(["kurang satu sel"]),
            "Tabel",
        ),
    ],
)
def test_hasil_yang_tidak_layak_ditolak_dengan_pesan_untuk_guru(gemini, change, message):
    material = good_material()
    change(material)
    gemini(material)
    with pytest.raises(ConversionError, match=message):
        ai_materi.generate_material(CP, "sedang")


def test_json_rusak_ditolak(gemini):
    gemini("bukan json")
    with pytest.raises(ConversionError, match="format"):
        ai_materi.generate_material(CP, "sedang")


def test_panjang_lengkap_butuh_tujuh_halaman(gemini):
    gemini(good_material(pages=6))
    with pytest.raises(ConversionError, match="7 sampai 10"):
        ai_materi.generate_material(CP, "lengkap")
    gemini(good_material(pages=7))
    assert len(ai_materi.generate_material(CP, "lengkap")[1].sections) == 7


# ---- Endpoint dan background job -----------------------------------------------


@pytest.fixture
def teacher(client, login, fake_db):
    teacher_id = login("teacher", "Bu Rina")
    subject = client.post("/teacher/subjects", json={"name": "7A Matematika"}).json()[
        "subject"
    ]
    return teacher_id, subject


def create(client, subject, **extra):
    return client.post(
        "/teacher/materials/curriculum",
        json={"subject_id": subject["id"], "cp_kode": "MAT.D.ALJ", **extra},
    )


def test_materi_dibuat_di_latar_belakang_sebagai_draf_ai(client, fake_db, teacher, gemini):
    _, subject = teacher
    fake = gemini(good_material())
    response = create(client, subject, panjang="sedang", topik="persamaan linear")
    assert response.status_code == 202
    body = response.json()
    assert body["conversion"]["status"] == "processing"
    assert body["material"]["title"] == "Matematika Fase D: Aljabar"
    material_id = body["material"]["id"]

    # TestClient menjalankan background task sebelum request berikutnya.
    status = client.get(f"/teacher/materials/{material_id}/conversion").json()
    assert status["status"] == "ready"
    assert status["section_count"] == 4
    assert status["step"] == "Selesai: 4 halaman."
    assert "persamaan linear" in fake.prompts[0]

    row = next(m for m in fake_db["materials"] if m["id"] == material_id)
    assert row["is_published"] is False
    assert row["source_type"] == "curriculum"
    assert row["title"] == "Persamaan Linear Satu Variabel"

    listed = client.get(f"/teacher/subjects/{subject['id']}/materials").json()
    item = listed["materials"][0]
    assert item["ai_generated"] is True
    assert item["curriculum_cp_kode"] == "MAT.D.ALJ"
    assert item["source_type"] == "curriculum"

    # Teksnya bisa langsung dipakai fitur buat soal dengan AI.
    text = main.material_plain_text(material_id)
    assert "x + 3 = 7" in text and "Persamaan punya tanda =" in text


def test_judul_dari_guru_dipertahankan(client, fake_db, teacher, gemini):
    _, subject = teacher
    gemini(good_material())
    material_id = create(client, subject, judul="  Aljabar   untuk 7A ").json()["material"]["id"]
    client.get(f"/teacher/materials/{material_id}/conversion")
    row = next(m for m in fake_db["materials"] if m["id"] == material_id)
    assert row["title"] == "Aljabar untuk 7A"


def test_ai_gagal_materi_ditandai_gagal_dengan_pesan(client, fake_db, teacher, gemini):
    _, subject = teacher
    material = good_material()
    material["pages"][-1]["title"] = "Penutup"
    gemini(material)
    material_id = create(client, subject).json()["material"]["id"]
    status = client.get(f"/teacher/materials/{material_id}/conversion").json()
    assert status["status"] == "failed"
    assert "ringkasan" in status["error"]
    assert status["section_count"] == 0


def test_error_tak_terduga_tidak_membocorkan_detail(client, fake_db, teacher, monkeypatch):
    _, subject = teacher

    def broken(*_args, **_kwargs):
        raise RuntimeError("rahasia internal")

    monkeypatch.setattr(main.ai_materi, "generate_material", broken)
    material_id = create(client, subject).json()["material"]["id"]
    status = client.get(f"/teacher/materials/{material_id}/conversion").json()
    assert status["status"] == "failed"
    assert "rahasia" not in status["error"]
    assert status["error"] == main.CONVERSION_FAILED_DETAIL


def test_cp_tidak_ada_dan_kelas_orang_lain_ditolak(client, login, fake_db, teacher, gemini):
    _, subject = teacher
    gemini(good_material())
    bad = client.post(
        "/teacher/materials/curriculum",
        json={"subject_id": subject["id"], "cp_kode": "MAT.Z.XX"},
    )
    assert bad.status_code == 404
    assert create(client, subject, panjang="panjang sekali").status_code == 422

    login("teacher", "Pak Budi")
    assert create(client, subject).status_code in (403, 404)
    assert not fake_db.get("materials")


def test_siswa_tidak_bisa(client, login, fake_db):
    login("student")
    response = client.post(
        "/teacher/materials/curriculum", json={"subject_id": "s1", "cp_kode": "MAT.D.ALJ"}
    )
    assert response.status_code == 403


def test_tanpa_kunci_gemini_503(client, fake_db, teacher, monkeypatch):
    _, subject = teacher
    monkeypatch.delenv("GEMINI_API_KEY")
    response = create(client, subject)
    assert response.status_code == 503
    assert "GEMINI_API_KEY" in response.json()["detail"]
    assert not fake_db.get("materials")
