"""Membuat gambar ikon launcher dan splash Android dari assets/logo_aprevo.png.

Jalankan dari akar repo:

    python tool/icons.py
    dart run flutter_launcher_icons

Hasil:
- assets/icon/icon.png: logo di atas ungu tua, untuk ikon legacy (Android < 8).
- assets/icon/foreground.png: logo transparan dengan ruang aman, untuk
  foreground adaptive icon.
- assets/icon/monochrome.png: siluet putih logo dengan ruang aman yang sama,
  untuk themed icon Android 13.
- android/app/src/main/res/drawable-*/splash_logo.png: logo untuk splash
  bawaan Android 12 (kanvas 288 dp) dan layar pembuka Android lama.
- web/favicon.png, web/icons/Icon-192.png dan Icon-512.png: logo transparan
  untuk tab browser dan ikon aplikasi web.
- web/icons/Icon-maskable-*.png: logo di atas ungu tua dengan ruang aman 20%.

Setelah gambar berubah, naikkan query ?v= di web/index.html dan
web/manifest.json supaya browser tidak memakai ikon lama.
"""

from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
LOGO = ROOT / "assets" / "logo_aprevo.png"
ICON_DIR = ROOT / "assets" / "icon"
RES = ROOT / "android" / "app" / "src" / "main" / "res"

BG = (0x2A, 0x15, 0x80, 255)  # AppColors.bgBottom
SIZE = 1024

# Adaptive icon: kanvas 108 dp, yang tampil 72 dp, zona aman lingkaran 66 dp.
# Sisi terpanjang logo 44% kanvas (sekitar 48 dp), jadi ada ruang sekitar 20%
# di tiap sisi bagian yang tampil dan logo tidak terpotong bentuk ikon apa pun.
ADAPTIVE_SCALE = 0.44
# Ikon legacy tidak dipotong, jadi logo bisa lebih besar.
LEGACY_SCALE = 0.70
# Splash Android 12: kanvas 288 dp, yang tampil lingkaran 192 dp.
SPLASH_SCALE = 0.44
SPLASH_DP = 288
# Ikon web transparan hampir memenuhi kanvas; maskable dipotong browser
# menjadi lingkaran 80%, jadi logonya 60% kanvas.
WEB_SCALE = 0.92
FAVICON_SCALE = 1.0
MASKABLE_SCALE = 0.60
WEB = ROOT / "web"
DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}


def logo() -> Image.Image:
    image = Image.open(LOGO).convert("RGBA")
    return image.crop(image.getbbox())


def place(image: Image.Image, scale: float, background=(0, 0, 0, 0)) -> Image.Image:
    """Logo di tengah kanvas SIZE x SIZE, sisi terpanjangnya scale x SIZE."""
    longest = round(SIZE * scale)
    ratio = longest / max(image.size)
    resized = image.resize(
        (round(image.width * ratio), round(image.height * ratio)),
        Image.LANCZOS,
    )
    canvas = Image.new("RGBA", (SIZE, SIZE), background)
    offset = ((SIZE - resized.width) // 2, (SIZE - resized.height) // 2)
    canvas.alpha_composite(resized, offset)
    return canvas


def silhouette(image: Image.Image) -> Image.Image:
    """Putih dengan alfa logo. Android mewarnai ulang sesuai tema."""
    white = Image.new("RGBA", image.size, (255, 255, 255, 0))
    white.putalpha(image.getchannel("A"))
    return white


def main() -> None:
    source = logo()
    ICON_DIR.mkdir(parents=True, exist_ok=True)
    place(source, LEGACY_SCALE, BG).convert("RGB").save(ICON_DIR / "icon.png")
    foreground = place(source, ADAPTIVE_SCALE)
    foreground.save(ICON_DIR / "foreground.png")
    silhouette(foreground).save(ICON_DIR / "monochrome.png")

    splash = place(source, SPLASH_SCALE)
    for name, factor in DENSITIES.items():
        folder = RES / f"drawable-{name}"
        folder.mkdir(parents=True, exist_ok=True)
        px = round(SPLASH_DP * factor)
        splash.resize((px, px), Image.LANCZOS).save(
            folder / "splash_logo.png", optimize=True
        )


    for size in (192, 512):
        place(source, WEB_SCALE).resize((size, size), Image.LANCZOS).save(
            WEB / "icons" / f"Icon-{size}.png", optimize=True
        )
        place(source, MASKABLE_SCALE, BG).resize((size, size), Image.LANCZOS).save(
            WEB / "icons" / f"Icon-maskable-{size}.png", optimize=True
        )
    place(source, FAVICON_SCALE).resize((32, 32), Image.LANCZOS).save(
        WEB / "favicon.png", optimize=True
    )


if __name__ == "__main__":
    main()
