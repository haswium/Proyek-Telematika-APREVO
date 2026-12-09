"""Membuat ulang dan menormalisasi efek bunyi jawaban di assets/sounds/.

    python tool/sounds.py

* correct.wav: nada naik yang sudah ada, hanya diatur kerasnya.
* wrong.wav: dua nada turun (G4 lalu Eb4) dengan harmonik. Versi lama nada
  murni sekitar 240 Hz, yang hampir tidak terdengar di speaker HP (speaker HP
  lemah di bawah sekitar 400 Hz). Harmoniknya membuat bunyi tetap terdengar
  "rendah dan turun", tetapi energinya ada di 600-1300 Hz.
* Keduanya disamakan kenyaringannya: RMS setelah high-pass 500 Hz (perkiraan
  kasar speaker HP dan telinga) dibuat -14 dB, puncak maksimal -1 dBFS.
  Sebelumnya benar -17,9 dB dan salah -25,7 dB. Target sengaja tidak
  maksimal supaya tidak mengagetkan dan tidak menutupi suara TalkBack.

* checking.wav: ketukan lembut saat jawaban sedang diperiksa server, dua
  nada sinus pendek (E5 lalu A5) dengan awal dan akhir halus. Sengaja 8 dB
  lebih pelan dari bunyi benar/salah karena bisa diputar ulang tiap 5 detik.

Hanya nada sintetis, bukan suara bicara. Panjang tetap sekitar 0,26 detik.
"""

import math
import struct
import wave
from pathlib import Path

RATE = 22050
PEAK = 10 ** (-1 / 20)  # -1 dBFS
TARGET = 10 ** (-14 / 20)  # kenyaringan berbobot
SOUNDS = Path(__file__).resolve().parent.parent / "assets" / "sounds"


def read(path: Path) -> list[float]:
    with wave.open(str(path)) as audio:
        assert audio.getnchannels() == 1 and audio.getsampwidth() == 2
        assert audio.getframerate() == RATE
        data = audio.readframes(audio.getnframes())
    return [value / 32768 for value in struct.unpack(f"<{len(data) // 2}h", data)]


def write(path: Path, samples: list[float]) -> None:
    clipped = [max(-1.0, min(1.0, value)) for value in samples]
    with wave.open(str(path), "wb") as audio:
        audio.setnchannels(1)
        audio.setsampwidth(2)
        audio.setframerate(RATE)
        audio.writeframes(
            struct.pack(f"<{len(clipped)}h", *(round(v * 32767) for v in clipped))
        )


def wrong_tone() -> list[float]:
    """G4 (392 Hz) 0,12 detik lalu Eb4 (311 Hz) 0,14 detik."""
    samples: list[float] = []
    for frequency, seconds in ((392.0, 0.12), (311.1, 0.14)):
        count = int(RATE * seconds)
        for i in range(count):
            t = i / RATE
            # Naik cepat 5 ms, turun halus di akhir: tanpa bunyi klik.
            envelope = min(1.0, t / 0.005) * min(1.0, (count - i) / (RATE * 0.03))
            value = sum(
                weight * math.sin(2 * math.pi * frequency * harmonic * t)
                for harmonic, weight in ((1, 0.5), (2, 1.0), (3, 0.7), (4, 0.35))
            )
            samples.append(envelope * value)
    return samples


def checking_tone() -> list[float]:
    """E5 (659 Hz) 0,07 detik, jeda 0,05 detik, A5 (880 Hz) 0,08 detik."""
    samples: list[float] = []
    for frequency, seconds, gap in ((659.3, 0.07, 0.05), (880.0, 0.08, 0.0)):
        count = int(RATE * seconds)
        for i in range(count):
            t = i / RATE
            # Sinus murni dengan awal 10 ms dan akhir 40 ms: lembut, tanpa klik.
            envelope = min(1.0, t / 0.01) * min(1.0, (count - i) / (RATE * 0.04))
            samples.append(envelope * math.sin(2 * math.pi * frequency * t))
        samples.extend([0.0] * int(RATE * gap))
    return samples


def weighted_rms(samples: list[float]) -> float:
    """RMS setelah high-pass satu kutub 500 Hz."""
    rc = 1 / (2 * math.pi * 500)
    alpha = rc / (rc + 1 / RATE)
    out = []
    previous_in = previous_out = 0.0
    for value in samples:
        previous_out = alpha * (previous_out + value - previous_in)
        previous_in = value
        out.append(previous_out)
    return math.sqrt(sum(v * v for v in out) / len(out))


def main() -> None:
    sounds = {"correct": read(SOUNDS / "correct.wav"), "wrong": wrong_tone()}
    # Gain supaya kenyaringan sama; turunkan bersama kalau ada puncak yang
    # akan melewati -1 dBFS.
    target = min(
        [TARGET]
        + [PEAK / max(abs(v) for v in s) * weighted_rms(s) for s in sounds.values()]
    )
    for name, samples in sounds.items():
        gain = target / weighted_rms(samples)
        scaled = [v * gain for v in samples]
        write(SOUNDS / f"{name}.wav", scaled)
        peak = max(abs(v) for v in scaled)
        print(
            f"{name}.wav: {len(scaled) / RATE:.2f} detik, puncak "
            f"{20 * math.log10(peak):.1f} dBFS, kenyaringan "
            f"{20 * math.log10(weighted_rms(scaled)):.1f} dB"
        )
    # Bunyi memeriksa: 8 dB di bawah bunyi jawaban.
    checking = checking_tone()
    gain = target * 10 ** (-8 / 20) / weighted_rms(checking)
    write(SOUNDS / "checking.wav", [v * gain for v in checking])
    print(f"checking.wav: {len(checking) / RATE:.2f} detik")


if __name__ == "__main__":
    main()
