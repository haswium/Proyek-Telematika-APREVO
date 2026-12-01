"""Capaian Pembelajaran (CP) Kurikulum Merdeka untuk bank materi.

Data ada di curriculum/cp/<mapel>.json, satu file per mata pelajaran, dibuat
dari PDF resmi oleh tool/cp_extract.py (sumbernya tercatat di bagian
"sumber" tiap file). Menambah mata pelajaran cukup menambah file JSON dengan
format yang sama; validate() memeriksanya saat backend menyala.

Kode CP (misalnya "MAT.D.ALJ" = Matematika, Fase D, Aljabar) buatan APREVO,
karena CP resmi tidak memberi kode per elemen. Kode itu disimpan di materi
yang dibuat dari CP, jadi jangan diubah setelah dipakai.
"""

import json
import re
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import urlencode

CP_DIR = Path(__file__).resolve().parent / "curriculum" / "cp"
FASES = ("A", "B", "C", "D", "E", "F")
CODE_RE = re.compile(r"^[A-Z]+\.[A-F]\.[A-Z]+$")
OFFICIAL_HOSTS = (".kemendikdasmen.go.id", ".kemdikbud.go.id", ".belajar.id")


class CurriculumError(ValueError):
    """Data CP tidak sesuai format."""


@dataclass(frozen=True)
class CP:
    kode: str
    mapel: str
    mapel_nama: str
    fase: str
    kelas: tuple[int, ...]
    elemen: str
    deskripsi: str
    halaman_pdf: tuple[int, int]
    deskripsi_inggris: str | None = None
    catatan: str | None = None

    def as_dict(self) -> dict:
        data = {
            "kode": self.kode,
            "mapel": self.mapel,
            "mapel_nama": self.mapel_nama,
            "fase": self.fase,
            "kelas": list(self.kelas),
            "elemen": self.elemen,
            "deskripsi": self.deskripsi,
            "halaman_pdf": list(self.halaman_pdf),
        }
        if self.deskripsi_inggris:
            data["deskripsi_inggris"] = self.deskripsi_inggris
        if self.catatan:
            data["catatan"] = self.catatan
        return data


@dataclass(frozen=True)
class Subject:
    mapel: str
    nama: str
    sumber: dict
    cps: tuple[CP, ...]

    def fases(self) -> list[dict]:
        """Fase yang punya CP, beserta kelasnya, urut A sampai F."""
        result = []
        for fase in FASES:
            kelas = sorted({k for cp in self.cps if cp.fase == fase for k in cp.kelas})
            if kelas:
                result.append({"fase": fase, "kelas": kelas})
        return result

    def summary(self) -> dict:
        return {
            "mapel": self.mapel,
            "nama": self.nama,
            "fase": self.fases(),
            "kelas": sorted({k for cp in self.cps for k in cp.kelas}),
        }


def _require(condition: bool, where: str, message: str) -> None:
    if not condition:
        raise CurriculumError(f"{where}: {message}")


def _official(url: str) -> bool:
    match = re.match(r"^https://([^/]+)/", url or "")
    return bool(match) and match.group(1).endswith(OFFICIAL_HOSTS)


def parse_subject(data: dict, where: str) -> Subject:
    _require(isinstance(data, dict), where, "isi file harus objek JSON")
    mapel = data.get("mapel")
    nama = data.get("nama")
    sumber = data.get("sumber") or {}
    _require(isinstance(mapel, str) and re.fullmatch(r"[a-z-]+", mapel or ""),
             where, "mapel wajib huruf kecil dan tanda hubung")
    _require(isinstance(nama, str) and nama.strip(), where, "nama wajib diisi")
    for key in ("dokumen", "nomor", "url"):
        _require(bool(sumber.get(key)), where, f"sumber.{key} wajib diisi")
    _require(_official(sumber["url"]), where, "sumber.url harus situs resmi")
    cps = []
    for index, raw in enumerate(data.get("cp") or [], start=1):
        at = f"{where} cp ke-{index}"
        kode = raw.get("kode", "")
        _require(bool(CODE_RE.match(kode)), at, f"kode {kode!r} tidak sesuai format")
        fase = raw.get("fase")
        _require(fase in FASES, at, "fase harus A sampai F")
        _require(kode.split(".")[1] == fase, at, "huruf fase di kode harus sama")
        kelas = raw.get("kelas") or []
        _require(
            bool(kelas) and all(isinstance(k, int) and 1 <= k <= 12 for k in kelas),
            at,
            "kelas harus angka 1 sampai 12",
        )
        _require(bool((raw.get("elemen") or "").strip()), at, "elemen wajib diisi")
        _require(bool((raw.get("deskripsi") or "").strip()), at, "deskripsi wajib diisi")
        pages = raw.get("halaman_pdf") or []
        _require(
            len(pages) == 2 and all(isinstance(p, int) for p in pages)
            and 1 <= pages[0] <= pages[1],
            at,
            "halaman_pdf harus [awal, akhir]",
        )
        cps.append(
            CP(
                kode=kode,
                mapel=mapel,
                mapel_nama=nama,
                fase=fase,
                kelas=tuple(kelas),
                elemen=raw["elemen"].strip(),
                deskripsi=raw["deskripsi"].strip(),
                halaman_pdf=(pages[0], pages[1]),
                deskripsi_inggris=raw.get("deskripsi_inggris"),
                catatan=raw.get("catatan"),
            )
        )
    _require(bool(cps), where, "belum ada CP")
    return Subject(mapel=mapel, nama=nama, sumber=sumber, cps=tuple(cps))


def load(directory: Path = CP_DIR) -> dict[str, Subject]:
    subjects: dict[str, Subject] = {}
    codes: set[str] = set()
    for path in sorted(directory.glob("*.json")):
        subject = parse_subject(json.loads(path.read_text(encoding="utf-8")), path.name)
        _require(subject.mapel == path.stem, path.name, "nama file harus sama dengan mapel")
        _require(subject.mapel not in subjects, path.name, "mapel ganda")
        for cp in subject.cps:
            _require(cp.kode not in codes, path.name, f"kode {cp.kode} ganda")
            codes.add(cp.kode)
        subjects[subject.mapel] = subject
    return subjects


SUBJECTS = load()
CP_BY_CODE = {cp.kode: cp for subject in SUBJECTS.values() for cp in subject.cps}


def subject_list() -> list[dict]:
    return [subject.summary() for subject in SUBJECTS.values()]


# ---- Buku teks resmi (SIBI) ------------------------------------------------------
#
# Tautan ke halaman pencarian SIBI per mata pelajaran dan kelas, dari
# curriculum/buku.json. Server tidak mengunduh atau menyimpan buku apa pun;
# guru mengunduh PDF dari SIBI lalu mengunggahnya lewat "Unggah materi".

BOOKS_FILE = Path(__file__).resolve().parent / "curriculum" / "buku.json"
BOOK_HOST = "https://buku.kemendikdasmen.go.id/"
ROMAN = ("I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII")


def load_books(path: Path = BOOKS_FILE, subjects: dict | None = None) -> dict:
    data = json.loads(path.read_text(encoding="utf-8"))
    where = path.name
    for key in ("situs", "katalog", "pencarian"):
        _require((data.get(key) or "").startswith(BOOK_HOST.rstrip("/")), where,
                 f"{key} harus di {BOOK_HOST}")
    _require(bool(data.get("jenis")), where, "jenis wajib diisi")
    known = SUBJECTS if subjects is None else subjects
    for mapel, info in (data.get("mapel") or {}).items():
        _require(mapel in known, where, f"mapel {mapel} tidak ada di data CP")
        _require(bool((info.get("kata_kunci") or "").strip()), where,
                 f"kata_kunci {mapel} wajib diisi")
    return data


BOOKS = load_books()


def book_links(mapel: str, kelas: int) -> dict:
    """Tautan buku teks resmi satu mata pelajaran dan kelas di SIBI."""
    subject = SUBJECTS[mapel]
    keyword = BOOKS["mapel"][mapel]["kata_kunci"]
    query = f"{keyword} Kelas {ROMAN[kelas - 1]}"
    url = f"{BOOKS['pencarian']}?{urlencode({'q': query, 'jenis': BOOKS['jenis']})}"
    return {
        "mapel": mapel,
        "nama": subject.nama,
        "kelas": kelas,
        "sumber": BOOKS["nama"],
        "tautan": [
            {
                "judul": f"Buku teks {subject.nama} kelas {kelas} di SIBI",
                "url": url,
                "kata_kunci": query,
            },
            {
                "judul": "Semua Buku Teks Kurikulum Merdeka di SIBI",
                "url": BOOKS["katalog"],
                "kata_kunci": None,
            },
        ],
    }


def find_cps(mapel: str, fase: str | None = None, kelas: int | None = None) -> list[CP]:
    """CP satu mata pelajaran, bisa disaring per fase dan/atau kelas."""
    subject = SUBJECTS[mapel]
    return [
        cp
        for cp in subject.cps
        if (fase is None or cp.fase == fase) and (kelas is None or kelas in cp.kelas)
    ]
