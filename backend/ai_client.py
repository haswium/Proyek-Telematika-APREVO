"""Klien Gemini bersama untuk ai_quiz dan ai_image.

Kunci GEMINI_API_KEY baru diperiksa saat fungsi AI dipanggil, bukan saat
modul diimpor. Jadi backend tetap menyala tanpa kunci, dan hanya endpoint AI
yang menolak dengan pesan jelas.
"""

import os

from dotenv import load_dotenv
from google import genai

load_dotenv()


class GeminiKeyMissing(RuntimeError):
    """GEMINI_API_KEY belum diatur di backend/.env."""


DEFAULT_GEMINI_MODEL = "gemini-3.5-flash-lite"

_client = None
_client_key = None


def gemini_model() -> str:
    """Model untuk semua fitur AI. Bisa diganti lewat GEMINI_MODEL."""
    return os.getenv("GEMINI_MODEL", "").strip() or DEFAULT_GEMINI_MODEL


def gemini_client() -> genai.Client:
    global _client, _client_key
    api_key = os.getenv("GEMINI_API_KEY", "").strip()
    if not api_key:
        raise GeminiKeyMissing("GEMINI_API_KEY belum diatur di backend/.env")
    if _client is None or _client_key != api_key:
        _client = genai.Client(api_key=api_key)
        _client_key = api_key
    return _client


# Aturan format matematika untuk semua prompt Gemini (foto, deskripsi gambar,
# transkrip audio dan video, pembuatan soal). Formatnya sama dengan yang
# dibaca `mathSpeech` di aplikasi (lib/services/math_speech.dart), jadi
# TalkBack membacakan rumus sebagai kata, misalnya "x² + 1" menjadi
# "x pangkat dua tambah 1".
MATH_FORMAT_RULES = r"""Aturan rumus dan simbol matematika:
- Pertahankan setiap rumus, angka, dan simbol matematika dengan benar dan lengkap.
  Jangan dihilangkan, diringkas, atau diubah nilainya.
- Tulis rumus dalam satu baris teks biasa dengan simbol Unicode, bukan LaTeX
  (tanpa $, \frac, \sqrt, \times) dan bukan gambar.
- Operator diberi spasi di kiri dan kanan: 2 + 3, 5 - 2, 3 × 4, 12 ÷ 3, x = 7.
  Perkalian memakai ×, bukan huruf x atau *.
- Bilangan negatif ditulis menempel tanpa spasi: -5, x = -2.
- Pecahan ditulis a/b tanpa spasi: 1/2, 3/4. Pembilang atau penyebut yang
  berupa bentuk lebih dari satu suku diberi kurung: (a + b)/2, 1/(x + 1).
- Pangkat memakai ² dan ³, atau ^ untuk pangkat lain: x², 5³, 2^10, x^(n + 1).
- Akar memakai √ dan kurung kalau isinya lebih dari satu suku: √9, √(x + 1).
  Akar pangkat tiga memakai ∛.
- Simbol lain: π, %, ±, °, ≠, <, >, ≤, ≥. Kurung ( ), [ ], dan { } dipertahankan
  persis seperti sumbernya.
"""
