"""Menghitung ulang soal hitungan buatan AI.

Hanya soal yang memuat tepat satu bentuk hitungan angka murni, misalnya
"Berapa hasil 3² + 4²?" atau "1/2 + 1/4 = ...", dengan jawaban berupa angka.
Soal cerita, soal bervariabel (2x + 1), dan soal yang jawabannya bukan angka
dilewati, karena tidak bisa dihitung dengan pasti.

Hitungan dibaca dengan parser kecil (tanpa eval): angka (koma atau titik
desimal), + - × · * / ÷ ^, pangkat ² ³ dan superskrip lain, √, %, dan kurung.
Kalau jawaban yang ditandai benar tidak sama dengan hasil hitungan,
`check_arithmetic` melempar ValueError; proses pembuatan soal lalu meminta
Gemini membuat ulang (lihat run_question_job di main.py).
"""

import math
import re

_SUPERSCRIPT = str.maketrans("⁰¹²³⁴⁵⁶⁷⁸⁹⁻", "0123456789-")
_SUPERSCRIPT_CHARS = "⁰¹²³⁴⁵⁶⁷⁸⁹⁻"
# Bagian kalimat yang mungkin hitungan: angka, operator, kurung, spasi.
_RUN = re.compile(r"[0-9.,\s+\-−×·*/÷^√()%" + _SUPERSCRIPT_CHARS + r"]+")
_OPERATOR = re.compile(r"[+\-−×·*/÷^√%" + _SUPERSCRIPT_CHARS + r"]")
_NUMBER = re.compile(r"\d+(?:[.,]\d+)?")
# Satuan di belakang jawaban: "25 cm", "12 m²".
_UNIT = re.compile(r"\s*[A-Za-z]+[²³]?\s*$")
# Tanggal seperti 17-08-1945 bukan pengurangan.
_DATE = re.compile(r"\d{1,2}[-/]\d{1,2}[-/]\d{2,4}")
MAX_EXPONENT = 64


class _Parser:
    def __init__(self, text: str):
        self.tokens = self._tokenize(text)
        self.pos = 0

    @staticmethod
    def _tokenize(text: str):
        tokens = []
        i = 0
        while i < len(text):
            c = text[i]
            if c.isspace():
                i += 1
                continue
            number = _NUMBER.match(text, i)
            if number:
                tokens.append(("num", float(number.group().replace(",", "."))))
                i = number.end()
                continue
            if c in _SUPERSCRIPT_CHARS:
                j = i
                while j < len(text) and text[j] in _SUPERSCRIPT_CHARS:
                    j += 1
                power = text[i:j].translate(_SUPERSCRIPT)
                tokens.append(("pow", float(int(power))))
                i = j
                continue
            if c in "+-−":
                tokens.append(("op", "-" if c != "+" else "+"))
            elif c in "×·*":
                tokens.append(("op", "*"))
            elif c in "/÷":
                tokens.append(("op", "/"))
            elif c in "^√%()":
                tokens.append(("op", c))
            else:
                raise ValueError(f"karakter {c!r}")
            i += 1
        return tokens

    def peek(self):
        return self.tokens[self.pos] if self.pos < len(self.tokens) else (None, None)

    def take(self, value=None):
        token = self.peek()
        if value is not None and token != ("op", value):
            raise ValueError(f"butuh {value}")
        self.pos += 1
        return token

    def parse(self) -> float:
        if not self.tokens:
            raise ValueError("kosong")
        value = self.sum()
        if self.pos != len(self.tokens):
            raise ValueError("sisa token")
        return value

    def sum(self):
        value = self.product()
        while self.peek() in (("op", "+"), ("op", "-")):
            op = self.take()[1]
            right = self.product()
            value = value + right if op == "+" else value - right
        return value

    def product(self):
        value = self.unary()
        while self.peek() in (("op", "*"), ("op", "/")):
            op = self.take()[1]
            right = self.unary()
            if op == "/" and right == 0:
                raise ValueError("bagi nol")
            value = value * right if op == "*" else value / right
        return value

    def unary(self):
        if self.peek() == ("op", "-"):
            self.take()
            return -self.unary()
        if self.peek() == ("op", "+"):
            self.take()
            return self.unary()
        return self.power()

    def power(self):
        base = self.postfix()
        if self.peek() == ("op", "^"):
            self.take()
            exponent = self.unary()
            return _pow(base, exponent)
        return base

    def postfix(self):
        value = self.atom()
        while True:
            kind, token = self.peek()
            if kind == "pow":
                self.take()
                value = _pow(value, token)
            elif (kind, token) == ("op", "%"):
                self.take()
                value = value / 100
            else:
                return value

    def atom(self):
        kind, token = self.peek()
        if kind == "num":
            self.take()
            return token
        if (kind, token) == ("op", "("):
            self.take()
            value = self.sum()
            self.take(")")
            return value
        if (kind, token) == ("op", "√"):
            self.take()
            value = self.postfix()
            if value < 0:
                raise ValueError("akar negatif")
            return math.sqrt(value)
        raise ValueError("bentuk tidak dikenal")


def _pow(base: float, exponent: float) -> float:
    if abs(exponent) > MAX_EXPONENT:
        raise ValueError("pangkat terlalu besar")
    return base**exponent


def evaluate(text: str) -> float | None:
    """Nilai hitungan [text], atau None kalau bukan hitungan angka murni."""
    try:
        value = _Parser(text).parse()
    except (ValueError, OverflowError, ZeroDivisionError):
        return None
    if isinstance(value, complex) or math.isnan(value) or math.isinf(value):
        return None
    return value


def answer_value(text: str) -> tuple[float, int] | None:
    """Nilai jawaban beserta jumlah angka di belakang koma, atau None."""
    cleaned = text.strip().rstrip(".")
    cleaned = _UNIT.sub("", cleaned) or cleaned
    value = evaluate(cleaned)
    if value is None:
        return None
    decimals = re.search(r"[.,](\d+)\s*%?$", cleaned)
    return value, len(decimals.group(1)) if decimals else 0


def _runs(text: str):
    """Bagian [text] yang berupa hitungan angka murni, sebagai (awal, akhir,
    hitungan). Bagian yang menempel pada huruf (variabel seperti 2x + 1)
    ditandai None."""
    for match in _RUN.finditer(text):
        raw = match.group()
        run = raw.strip()
        while run and run[-1] in ".,":
            run = run[:-1].rstrip()
        if not run:
            continue
        start = match.start() + (len(raw) - len(raw.lstrip()))
        end = start + len(run)
        before = text[start - 1] if start > 0 else ""
        after = text[end] if end < len(text) else ""
        if len(_NUMBER.findall(run)) < 2 and not re.search(r"[√^²³]", run):
            continue
        if not _OPERATOR.search(run.lstrip("-−")):
            continue
        if _DATE.fullmatch(run):
            continue
        if before.isalpha() or after.isalpha():
            yield start, end, None
        elif evaluate(run) is not None:
            yield start, end, run


def question_expression(question: str) -> str | None:
    """Satu-satunya bentuk hitungan di [question], atau None."""
    found = [run for _, _, run in _runs(question)]
    if len(found) != 1 or found[0] is None:
        return None
    return found[0]


def _same(computed: float, answer: tuple[float, int]) -> bool:
    value, decimals = answer
    if decimals:
        # Jawaban dibulatkan: 10 ÷ 3 = 3,33.
        return abs(computed - value) <= 0.5 * 10**-decimals + 1e-9
    return abs(computed - value) <= 1e-9 * max(1.0, abs(computed))


def check_arithmetic(question) -> None:
    """Melempar ValueError kalau jawaban soal hitungan [question] salah."""
    if question.type == "true_false":
        _check_statement(question)
        return
    expression = question_expression(question.question)
    if expression is None:
        return
    computed = evaluate(expression)
    if question.type == "multiple_choice":
        values = [answer_value(option.text) for option in question.options]
        if any(value is None for value in values):
            return
        matching = [i for i, value in enumerate(values) if _same(computed, value)]
        correct = [i for i, option in enumerate(question.options) if option.is_correct]
        if matching != correct:
            raise ValueError(
                f"Jawaban soal hitungan salah: {expression} = {_format(computed)}"
            )
    elif question.type == "text":
        values = [answer_value(answer.answer) for answer in question.answers]
        if any(value is None for value in values):
            return
        if not all(_same(computed, value) for value in values):
            raise ValueError(
                f"Jawaban soal hitungan salah: {expression} = {_format(computed)}"
            )


def _check_statement(question) -> None:
    """Pernyataan "... <hitungan> = <hitungan>" pada soal benar/salah, misalnya
    "Hasil 12 × 3 = 36"."""
    text = question.question.strip().rstrip(".?!")
    if text.count("=") != 1:
        return
    left, right = (side.strip() for side in text.split("="))
    # Sisi kiri: hitungan di ujung kalimat. Sisi kanan: seluruhnya hitungan.
    left_runs = [run for start, end, run in _runs(left) if end == len(left)]
    left_expr = left_runs[-1] if left_runs else None
    if left_expr is None and evaluate(left.split()[-1] if left else "") is not None:
        left_expr = left.split()[-1]
    if left_expr is None:
        return
    left_value, right_value = evaluate(left_expr), evaluate(right)
    if left_value is None or right_value is None:
        return
    truth = abs(left_value - right_value) <= 1e-9 * max(1.0, abs(left_value))
    if truth != question.correct_answer:
        raise ValueError(
            f"Kunci soal benar/salah keliru: {left_expr} = {_format(left_value)}"
        )


def _format(value: float) -> str:
    return str(int(value)) if value == int(value) else f"{value:g}"
