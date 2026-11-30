from io import BytesIO
from PIL import Image

from ai_client import MATH_FORMAT_RULES, gemini_client, gemini_model

# Dipakai untuk gambar di PDF, DOCX, dan PPTX.
DESCRIBE_PROMPT = (
    "Deskripsikan gambar ini secara ringkas, langsung pada informasi penting pada gambar, tanpa bertele-tele untuk siswa maupun guru tunanetra mendengarkan melalui audio. Jangan menyebutkan warna atau elemen visual lain yang tidak dapat dirasakan atau didengar oleh tunanetra! Jelaskan pula hubungan antarelemen pada gambar yang penting dalam gambar ini. Untuk foto, ilustrasi, atau situasi, deskripsikan secara naratif, sehingga seolah pengguna sedang mendengarkan cerita, jelaskan objek dan posisinya, aktivitas atau hubungan yang ada pada gambar. Untuk grafik, tabel, atau diagram data, jelaskan secara tersturktur, baik pada sumbu, nilai, tren, dan perbandingannya."
    " Kalau gambar memuat rumus, persamaan, atau hitungan (misalnya bangun datar dengan ukurannya, grafik fungsi, atau tulisan rumus), tulis rumus dan angkanya lengkap dengan format berikut."
    "\n\n" + MATH_FORMAT_RULES
)


def describe_image(image_bytes: bytes) -> str:
    """Menghasilkan deskripsi gambar yang sesuai untuk siswa tunanetra."""
    client = gemini_client()
    with Image.open(BytesIO(image_bytes)) as image:
        image.load()
        response = client.models.generate_content(
            model=gemini_model(),
            contents=[DESCRIBE_PROMPT, image.copy()],
        )

    description = (response.text or "").strip()
    if not description:
        raise ValueError("Gemini tidak menghasilkan deskripsi gambar.")

    return description
