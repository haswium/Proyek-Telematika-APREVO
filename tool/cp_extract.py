"""Membuat backend/curriculum/cp/*.json dari PDF resmi Capaian Pembelajaran.

Sumber: Keputusan Kepala BSKAP Kemendikdasmen Nomor 046/H/KR/2025 tentang
Capaian Pembelajaran pada PAUD, Jenjang Pendidikan Dasar, dan Jenjang
Pendidikan Menengah. PDF tidak disimpan di repo. Unduh dulu dari SOURCE_URL,
lalu jalankan dari akar repo:

    backend/.venv/Scripts/python.exe tool/cp_extract.py <path ke PDF>

Teks CP diambil apa adanya dari bagian "D. Capaian Pembelajaran" tiap mata
pelajaran: hanya spasi dan pemenggalan baris yang dirapikan. Nomor halaman
adalah halaman PDF (dihitung dari 1), tempat CP elemen itu dimulai.

Menambah mata pelajaran: tambahkan entri di SUBJECTS (halaman awal dan akhir
bab, daftar elemen, dan kode singkatnya), lalu jalankan ulang skrip ini.
"""

import hashlib
import json
import re
import sys
from pathlib import Path

import pymupdf

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "backend" / "curriculum" / "cp"

SOURCE = {
    "dokumen": (
        "Keputusan Kepala Badan Standar, Kurikulum, dan Asesmen Pendidikan "
        "Kementerian Pendidikan Dasar dan Menengah Nomor 046/H/KR/2025 tentang "
        "Capaian Pembelajaran pada Pendidikan Anak Usia Dini, Jenjang "
        "Pendidikan Dasar, dan Jenjang Pendidikan Menengah"
    ),
    "nomor": "046/H/KR/2025",
    "url": (
        "https://bpmpbabel.kemendikdasmen.go.id/PPID/wp-content/uploads/2025/07/"
        "KepKaBSKAP-046_2025-ttg-CP.pdf"
    ),
}

# Kelas tiap fase dibaca dari judul fase di dokumen ("Umumnya untuk Kelas
# ..."). FASE_KELAS hanya pembagian umum, dipakai untuk memeriksa judul itu.
FASE_KELAS = {
    "A": [1, 2],
    "B": [3, 4],
    "C": [5, 6],
    "D": [7, 8, 9],
    "E": [10],
    "F": [11, 12],
}

# Judul fase yang berbeda dari pembagian umum. Nilai None berarti kelas dari
# dokumen dipakai apa adanya; daftar kelas berarti dokumen diganti. Alasannya
# disimpan sebagai catatan di setiap CP fase itu.
KELAS_DOKUMEN = {
    ("matematika", "E"): (
        None,
        'Dokumen menulis Fase E Matematika "umumnya untuk Kelas X dan XI", '
        "jadi kelas XI punya CP Fase E dan Fase F.",
    ),
    ("bahasa-inggris", "C"): (
        [5, 6],
        'Dokumen menulis Fase C Bahasa Inggris "umumnya untuk Kelas III dan '
        'IV", sama dengan Fase B. Dianggap salah ketik; dipakai kelas V dan VI '
        "sesuai pembagian fase.",
    ),
}

# judul: judul bab persis seperti di dokumen.
# halaman: (awal, akhir) halaman PDF bab mata pelajaran itu.
# elemen: nama elemen persis seperti di dokumen -> (kode, nama yang disimpan).
SUBJECTS = {
    "pendidikan-pancasila": {
        "nama": "Pendidikan Pancasila",
        "judul": "CAPAIAN PEMBELAJARAN PENDIDIKAN PANCASILA",
        "kode": "PP",
        "bab": "II",
        "halaman": (76, 88),
        "elemen": {
            "Pancasila": ("PAN", "Pancasila"),
            "Undang-Undang Dasar Negara Republik Indonesia Tahun 1945": (
                "UUD",
                "Undang-Undang Dasar Negara Republik Indonesia Tahun 1945",
            ),
            "Bhinneka Tunggal Ika": ("BTI", "Bhinneka Tunggal Ika"),
            "Negara Kesatuan Republik Indonesia": (
                "NKRI",
                "Negara Kesatuan Republik Indonesia",
            ),
        },
    },
    "bahasa-indonesia": {
        "nama": "Bahasa Indonesia",
        "judul": "CAPAIAN PEMBELAJARAN BAHASA INDONESIA",
        "kode": "BIN",
        "bab": "III.1",
        "halaman": (88, 100),
        "elemen": {
            "Menyimak": ("SIM", "Menyimak"),
            "Membaca dan Memirsa": ("BAC", "Membaca dan Memirsa"),
            "Berbicara dan Mempresentasikan": (
                "BIC",
                "Berbicara dan Mempresentasikan",
            ),
            "Menulis": ("TUL", "Menulis"),
        },
    },
    "matematika": {
        "nama": "Matematika",
        "judul": "CAPAIAN PEMBELAJARAN MATEMATIKA",
        "kode": "MAT",
        "bab": "IV.1",
        "halaman": (106, 120),
        "elemen": {
            "Bilangan": ("BIL", "Bilangan"),
            "Aljabar dan Fungsi": ("ALJ", "Aljabar dan Fungsi"),
            "Aljabar": ("ALJ", "Aljabar"),
            "Pengukuran": ("UKR", "Pengukuran"),
            "Geometri": ("GEO", "Geometri"),
            "Analisis Data dan Peluang": ("ADP", "Analisis Data dan Peluang"),
        },
    },
    "bahasa-inggris": {
        "nama": "Bahasa Inggris",
        "judul": "CAPAIAN PEMBELAJARAN BAHASA INGGRIS",
        "kode": "BIG",
        "bab": "V.1",
        "halaman": (126, 139),
        "elemen": {
            "Menyimak - Berbicara": ("SB", "Menyimak - Berbicara"),
            "Menyimak-Berbicara": ("SB", "Menyimak - Berbicara"),
            "Membaca - Memirsa": ("BM", "Membaca - Memirsa"),
            "Menulis - Mempresentasikan": ("TP", "Menulis - Mempresentasikan"),
            "Menulis-Mempresentasikan": ("TP", "Menulis - Mempresentasikan"),
        },
    },
    "ipas": {
        "nama": "IPAS",
        "judul": "CAPAIAN PEMBELAJARAN ILMU PENGETAHUAN ALAM DAN SOSIAL",
        "kode": "IPAS",
        "bab": "VI",
        "halaman": (146, 153),
        "elemen": {
            "Pemahaman IPAS": ("PMH", "Pemahaman IPAS"),
            "Keterampilan Proses": ("KP", "Keterampilan Proses"),
        },
    },
    "ipa": {
        "nama": "IPA",
        "judul": "CAPAIAN PEMBELAJARAN ILMU PENGETAHUAN ALAM (IPA)",
        "kode": "IPA",
        "bab": "VII",
        "halaman": (153, 160),
        "elemen": {
            "Pemahaman IPA": ("PMH", "Pemahaman IPA"),
            "Keterampilan Proses": ("KP", "Keterampilan Proses"),
        },
    },
    "ips": {
        "nama": "IPS",
        "judul": "CAPAIAN PEMBELAJARAN ILMU PENGETAHUAN SOSIAL",
        "kode": "IPS",
        "bab": "XII",
        "halaman": (186, 195),
        "elemen": {
            "Pemahaman Konsep": ("PK", "Pemahaman Konsep"),
            "Keterampilan Proses": ("KP", "Keterampilan Proses"),
        },
    },
}

ROMAN = {"I": 1, "II": 2, "III": 3, "IV": 4, "V": 5, "VI": 6, "VII": 7,
         "VIII": 8, "IX": 9, "X": 10, "XI": 11, "XII": 12}

NUMBER_LINE = re.compile(r"(\d+)\.(?:(\d+)\.)?")
FASE_RE = re.compile(r"Fase\s+([A-F])\s*\((.*?)\)", re.S)
# Bahasa Inggris menulis terjemahan elemen dalam kurung, misalnya
# "(Listening - Speaking)". Terjemahan itu bukan bagian deskripsi CP.
ENGLISH_NAME = re.compile(r"^\((?:Listening|Reading|Writing)[^)]*\)\s*")
# CP Bahasa Inggris ditulis dua bahasa: "Memahami ... . (Understand ...)".
BILINGUAL = re.compile(r"^(.*?\.)\s+\((.+)\)$", re.S)

# Perbaikan kecil yang dicatat, bukan penulisan ulang. Contoh bergambar di
# dokumen tidak bisa ikut sebagai teks, jadi kata "Contoh:" dihapus dan
# diberi catatan.
FIXES = {
    "MAT.A.ALJ": (
        "menggunakan gambar. Contoh: Murid",
        "menggunakan gambar. Murid",
        "Contoh bergambar di dokumen asli tidak disertakan.",
    ),
}


def squash(text: str) -> str:
    return " ".join(text.split())


def page_lines(doc, info: dict):
    """(halaman, baris) dari bagian "D. Capaian Pembelajaran" bab mata
    pelajaran ini saja. Halaman awal dan akhir bab bisa memuat akhir bab
    sebelumnya dan awal bab berikutnya, jadi bagian itu dicari setelah judul
    bab yang tepat."""
    first, last = info["halaman"]
    in_chapter = False
    started = False
    previous = ""
    for number in range(first, last + 1):
        text = doc[number - 1].get_text().replace("\u200b", "")
        for raw in text.split("\n"):
            line = raw.strip()
            if not line:
                continue
            if line.startswith("CAPAIAN PEMBELAJARAN"):
                if started:
                    return
                in_chapter = line == info["judul"]
            elif in_chapter and line == "Capaian Pembelajaran" and previous == "D.":
                started = True
            elif started:
                yield number, line
            previous = line


def join_lines(lines: list[str]) -> str:
    """Baris rata kanan-kiri disambung dengan spasi. Kata berulang yang
    terpotong di akhir baris ("sehari-" lalu "hari") disambung tanpa spasi,
    dan butir "●" menjadi baris "- " sendiri."""
    text = squash(" ".join(lines))
    text = re.sub(r"(\w)- (?=[a-z])", r"\1-", text)
    text = re.sub(r"(\w)/ (?=\w)", r"\1/", text)
    return re.sub(r"\s*●\s*", "\n- ", text).strip()


def match_element(text: str, names: dict) -> tuple[str, str] | None:
    flat = squash(text)
    for name in sorted(names, key=len, reverse=True):
        if flat.startswith(name):
            return name, flat[len(name):].strip()
    return None


def extract(doc, key: str, info: dict) -> list[dict]:
    lines = list(page_lines(doc, info))
    entries = []
    fase = None
    current = None  # elemen yang sedang dikumpulkan
    i = 0
    while i < len(lines):
        page, line = lines[i]
        number = NUMBER_LINE.fullmatch(line)
        if number and i + 1 < len(lines):
            after = " ".join(l for _, l in lines[i + 1 : i + 12])
            if number.group(2) is None and after.startswith("Fase"):
                found = FASE_RE.match(after)
                fase = found.group(1)
                romans = re.findall(
                    r"\b(XII|XI|X|IX|VIII|VII|VI|V|IV|III|II|I)\b", found.group(2)
                )
                kelas = [ROMAN[r] for r in romans]
                fase_note = None
                if (key, fase) in KELAS_DOKUMEN:
                    replacement, fase_note = KELAS_DOKUMEN[(key, fase)]
                    kelas = replacement or kelas
                else:
                    # Judul yang tidak tercatat harus sama dengan pembagian umum.
                    assert kelas == FASE_KELAS[fase], (key, fase, romans)
                current = None
                # Lewati judul fase dan kalimat "Pada akhir Fase X, ..."
                # sampai nomor elemen pertama ("1.1.").
                i += 1
                while i < len(lines):
                    sub = NUMBER_LINE.fullmatch(lines[i][1])
                    if sub and sub.group(2) is not None:
                        break
                    i += 1
                continue
            if number.group(2) is not None and fase:
                matched = match_element(after, info["elemen"])
                if matched:
                    name, _ = matched
                    code, stored = info["elemen"][name]
                    current = {
                        "kode": f"{info['kode']}.{fase}.{code}",
                        "fase": fase,
                        "kelas": kelas,
                        "elemen": stored,
                        "halaman_pdf": [page, page],
                        "_notes": [fase_note] if fase_note else [],
                        "_lines": [],
                        "_skip": name,
                    }
                    entries.append(current)
                    i += 1
                    continue
        if current is not None:
            current["_lines"].append(line)
            current["halaman_pdf"][1] = page
        i += 1

    for entry in entries:
        text = join_lines(entry.pop("_lines"))
        name = entry.pop("_skip")
        assert squash(text).startswith(name), (entry["kode"], text[:80])
        text = ENGLISH_NAME.sub("", text[len(name):].strip())
        # Sisa nomor bab berikutnya ("IV.2.") di akhir bagian.
        text = re.sub(r"\s+[IVXL]+(?:\.\d+)?\.?$", "", text)
        if key == "bahasa-inggris":
            match = BILINGUAL.match(text)
            assert match, entry["kode"]
            text = match.group(1)
            entry["deskripsi_inggris"] = match.group(2)
        fix = FIXES.get(entry["kode"])
        if fix:
            assert fix[0] in text, entry["kode"]
            text = text.replace(fix[0], fix[1])
            entry["_notes"].append(fix[2])
        notes = entry.pop("_notes")
        if notes:
            entry["catatan"] = " ".join(notes)
        entry["deskripsi"] = text
    order = ["kode", "fase", "kelas", "elemen", "deskripsi", "deskripsi_inggris",
             "catatan", "halaman_pdf"]
    return [{k: entry[k] for k in order if k in entry} for entry in entries]


def main() -> None:
    pdf = Path(sys.argv[1])
    digest = hashlib.sha256(pdf.read_bytes()).hexdigest()
    doc = pymupdf.open(pdf)
    OUT.mkdir(parents=True, exist_ok=True)
    for key, info in SUBJECTS.items():
        entries = extract(doc, key, info)
        data = {
            "mapel": key,
            "nama": info["nama"],
            "sumber": {
                **SOURCE,
                "bab": info["bab"],
                "halaman_pdf": list(info["halaman"]),
                "sha256": digest,
            },
            "cp": entries,
        }
        path = OUT / f"{key}.json"
        path.write_text(
            json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
        print(f"{path.relative_to(ROOT)}: {len(entries)} CP")


if __name__ == "__main__":
    main()
