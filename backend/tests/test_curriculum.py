"""Data Capaian Pembelajaran Kurikulum Merdeka (curriculum/cp/*.json) dan
endpoint /curriculum."""

import json

import pytest

import curriculum

EXPECTED = {
    # mapel: fase yang ada di dokumen 046/H/KR/2025, jumlah elemen per fase
    "pendidikan-pancasila": ("ABCDEF", 4),
    "bahasa-indonesia": ("ABCDEF", 4),
    "bahasa-inggris": ("BCDEF", 3),
    "ipas": ("BC", 2),
    "ipa": ("DE", 2),
    "ips": ("DE", 2),
}


def test_enam_mapel_dan_sumber_resmi():
    assert set(curriculum.SUBJECTS) == set(EXPECTED) | {"matematika"}
    for subject in curriculum.SUBJECTS.values():
        assert subject.sumber["nomor"] == "046/H/KR/2025"
        assert subject.sumber["url"].startswith("https://")
        assert ".kemendikdasmen.go.id/" in subject.sumber["url"]


@pytest.mark.parametrize("mapel", sorted(EXPECTED))
def test_fase_dan_elemen_lengkap(mapel):
    fases, per_fase = EXPECTED[mapel]
    subject = curriculum.SUBJECTS[mapel]
    assert "".join(f["fase"] for f in subject.fases()) == fases
    for fase in fases:
        assert len([cp for cp in subject.cps if cp.fase == fase]) == per_fase


def test_matematika_elemen_per_fase():
    by_fase = {}
    for cp in curriculum.SUBJECTS["matematika"].cps:
        by_fase.setdefault(cp.fase, []).append(cp.elemen)
    sd_smp = ["Bilangan", "Aljabar", "Pengukuran", "Geometri", "Analisis Data dan Peluang"]
    sma = ["Bilangan", "Aljabar dan Fungsi", "Geometri", "Analisis Data dan Peluang"]
    for fase in "ABCD":
        assert by_fase[fase] == sd_smp
    assert by_fase["E"] == sma
    assert by_fase["F"] == sma


def test_kode_unik_dan_sesuai_mapel_dan_fase():
    codes = [cp.kode for s in curriculum.SUBJECTS.values() for cp in s.cps]
    assert len(codes) == len(set(codes)) == 103
    assert curriculum.CP_BY_CODE["MAT.D.ALJ"].elemen == "Aljabar"
    assert curriculum.CP_BY_CODE["PP.A.PAN"].kelas == (1, 2)
    for cp in curriculum.CP_BY_CODE.values():
        assert cp.kode.split(".")[1] == cp.fase


def test_teks_cp_bersih_dan_berhalaman():
    for cp in curriculum.CP_BY_CODE.values():
        assert len(cp.deskripsi) > 60, cp.kode
        assert cp.deskripsi[-1] in ".)", cp.kode
        assert "●" not in cp.deskripsi and "​" not in cp.deskripsi
        assert "  " not in cp.deskripsi
        assert "SALINAN" not in cp.deskripsi
        start, end = cp.halaman_pdf
        assert 76 <= start <= end <= 195, cp.kode


def test_bahasa_inggris_dipisah_dari_terjemahannya():
    for cp in curriculum.SUBJECTS["bahasa-inggris"].cps:
        assert cp.deskripsi_inggris, cp.kode
        assert "(understand" not in cp.deskripsi.lower()
        assert not cp.deskripsi.startswith("(")


def test_kelas_yang_berbeda_dari_pembagian_umum_diberi_catatan():
    # Dokumen: Matematika Fase E "Kelas X dan XI".
    assert curriculum.CP_BY_CODE["MAT.E.BIL"].kelas == (10, 11)
    assert "Kelas X dan XI" in curriculum.CP_BY_CODE["MAT.E.BIL"].catatan
    # Dokumen menulis Fase C Bahasa Inggris "Kelas III dan IV" (salah ketik).
    assert curriculum.CP_BY_CODE["BIG.C.SB"].kelas == (5, 6)
    assert "salah ketik" in curriculum.CP_BY_CODE["BIG.C.SB"].catatan
    # Kelas 11 Matematika punya CP Fase E dan F.
    assert {cp.fase for cp in curriculum.find_cps("matematika", kelas=11)} == {"E", "F"}


def valid_file():
    return {
        "mapel": "seni-musik",
        "nama": "Seni Musik",
        "sumber": {
            "dokumen": "Keputusan",
            "nomor": "046/H/KR/2025",
            "url": "https://bpmpbabel.kemendikdasmen.go.id/cp.pdf",
        },
        "cp": [
            {
                "kode": "SM.A.MAL",
                "fase": "A",
                "kelas": [1, 2],
                "elemen": "Mengalami",
                "deskripsi": "Murid mengenal bunyi.",
                "halaman_pdf": [234, 235],
            }
        ],
    }


def test_mapel_baru_cukup_satu_file_json(tmp_path):
    (tmp_path / "seni-musik.json").write_text(json.dumps(valid_file()), encoding="utf-8")
    subjects = curriculum.load(tmp_path)
    assert subjects["seni-musik"].summary() == {
        "mapel": "seni-musik",
        "nama": "Seni Musik",
        "fase": [{"fase": "A", "kelas": [1, 2]}],
        "kelas": [1, 2],
    }


@pytest.mark.parametrize(
    "change, message",
    [
        (lambda d: d["cp"][0].update(kode="SM.B.MAL"), "huruf fase"),
        (lambda d: d["cp"][0].update(kode="sm-a"), "format"),
        (lambda d: d["cp"][0].update(fase="G"), "fase"),
        (lambda d: d["cp"][0].update(kelas=[13]), "kelas"),
        (lambda d: d["cp"][0].update(deskripsi=" "), "deskripsi"),
        (lambda d: d["cp"][0].update(halaman_pdf=[5]), "halaman_pdf"),
        (lambda d: d["sumber"].update(url="https://contoh.com/cp.pdf"), "resmi"),
        (lambda d: d["sumber"].pop("nomor"), "nomor"),
        (lambda d: d.update(cp=[]), "belum ada CP"),
    ],
)
def test_file_yang_salah_ditolak_saat_dimuat(tmp_path, change, message):
    data = valid_file()
    change(data)
    (tmp_path / "seni-musik.json").write_text(json.dumps(data), encoding="utf-8")
    with pytest.raises(curriculum.CurriculumError, match=message):
        curriculum.load(tmp_path)


def test_kode_ganda_antar_file_ditolak(tmp_path):
    (tmp_path / "seni-musik.json").write_text(json.dumps(valid_file()), encoding="utf-8")
    other = valid_file()
    other.update(mapel="seni-rupa", nama="Seni Rupa")
    (tmp_path / "seni-rupa.json").write_text(json.dumps(other), encoding="utf-8")
    with pytest.raises(curriculum.CurriculumError, match="ganda"):
        curriculum.load(tmp_path)


# ---- Endpoint ----------------------------------------------------------------


def test_daftar_mapel(client, login):
    login("teacher")
    body = client.get("/curriculum/subjects").json()
    names = [s["nama"] for s in body["subjects"]]
    assert names[:2] == ["Bahasa Indonesia", "Bahasa Inggris"]
    math = next(s for s in body["subjects"] if s["mapel"] == "matematika")
    assert [f["fase"] for f in math["fase"]] == list("ABCDEF")
    assert math["kelas"] == list(range(1, 13))


def test_cp_per_fase_dan_kelas(client, login):
    login("teacher")
    body = client.get("/curriculum/cp", params={"mapel": "matematika", "fase": "D"}).json()
    assert body["nama"] == "Matematika"
    assert body["sumber"]["nomor"] == "046/H/KR/2025"
    assert [cp["kode"] for cp in body["cp"]] == [
        "MAT.D.BIL", "MAT.D.ALJ", "MAT.D.UKR", "MAT.D.GEO", "MAT.D.ADP",
    ]
    first = body["cp"][0]
    assert first["kelas"] == [7, 8, 9]
    assert first["halaman_pdf"] == [116, 116]

    by_class = client.get("/curriculum/cp", params={"mapel": "ipas", "kelas": 5}).json()
    assert [cp["kode"] for cp in by_class["cp"]] == ["IPAS.C.PMH", "IPAS.C.KP"]


def test_cp_satu_kode(client, login):
    login("teacher")
    body = client.get("/curriculum/cp/BIG.D.SB").json()
    assert body["cp"]["elemen"] == "Menyimak - Berbicara"
    assert body["cp"]["deskripsi_inggris"].startswith("Understand")
    assert body["sumber"]["bab"] == "V.1"


def test_mapel_atau_kode_tidak_ada(client, login):
    login("teacher")
    assert client.get("/curriculum/cp", params={"mapel": "kimia"}).status_code == 404
    assert client.get("/curriculum/cp/MAT.Z.XX").status_code == 404
    bad = client.get("/curriculum/cp", params={"mapel": "matematika", "fase": "G"})
    assert bad.status_code == 422
    bad = client.get("/curriculum/cp", params={"mapel": "matematika", "kelas": 13})
    assert bad.status_code == 422


def test_hanya_guru(client, login):
    login("student")
    assert client.get("/curriculum/subjects").status_code == 403
    assert client.get("/curriculum/cp/MAT.D.ALJ").status_code == 403
