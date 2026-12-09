from fastapi import (
    BackgroundTasks,
    Depends,
    FastAPI,
    File,
    Form,
    HTTPException,
    Query,
    UploadFile,
)
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from schemas.ai_output import AIOutput
from dotenv import load_dotenv
import array
import asyncio
import base64
import io
import json
import os
import threading
import time
import wave
from dataclasses import dataclass, field
from supabase import create_client, ClientOptions
from postgrest.exceptions import APIError
from supabase_auth.errors import AuthApiError
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
import random
import re
import secrets
import string
import sys
import tempfile
from contextlib import asynccontextmanager
from pathlib import Path
from pydantic import BaseModel, Field
from typing import Literal, Optional
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from urllib.parse import urlparse
from uuid import uuid4
import mutagen
import pymupdf
import logging
from pdf_sections import (
    IMAGE_MARKER_RE,
    TABLE_MARKER_RE,
    image_keys,
    normalize_content,
    page_images,
    plain_text,
    replace_table,
    plain_words,
    search_content,
    search_snippet,
    split_pdf_bytes,
)
from ai_client import GeminiKeyMissing, gemini_client, gemini_model
from text_material import MAX_PAGES, MAX_TEXT_LENGTH, preview_of, split_pasted_text
import ai_materi
import ai_insight
import ai_chat
import curriculum
from ai_media import read_photo, transcribe_audio
from converters import ConversionError, Converted, PageBuilder, require_content
from converters.docx_material import convert_docx
from converters.pptx_material import convert_pptx
from converters.sheet_material import convert_csv, convert_xlsx
from converters.text_file_material import convert_text_file
from file_formats import (
    MAX_AUDIO_SECONDS,
    MAX_UPLOAD_BYTES,
    MAX_VIDEO_SECONDS,
    MB,
    UnsupportedFile,
    check_size,
    detect,
)
from media_duration import video_duration
from ai_quiz import generate_quiz
from PIL import UnidentifiedImageError
from ai_image import describe_image
import mimetypes

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

load_dotenv()

def env_value(name):
    """Nilai variabel lingkungan tanpa spasi, baris baru, atau tanda kutip yang
    ikut tersalin saat ditempel di dashboard Render. `None` kalau kosong."""
    value = (os.getenv(name) or "").strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
        value = value[1:-1].strip()
    return value or None


SUPABASE_URL = (env_value("SUPABASE_URL") or "").rstrip("/") or None
SUPABASE_KEY = env_value("SUPABASE_KEY")
SUPABASE_SERVICE_KEY = env_value("SUPABASE_SERVICE_KEY")


def jwt_claims(token):
    """Isi (payload) JWT tanpa memeriksa tanda tangannya, hanya untuk membaca
    `role` dan `ref` kunci Supabase. `None` kalau bukan JWT."""
    parts = (token or "").split(".")
    if len(parts) != 3:
        return None
    try:
        payload = parts[1] + "=" * (-len(parts[1]) % 4)
        claims = json.loads(base64.urlsafe_b64decode(payload))
    except (ValueError, UnicodeDecodeError):
        return None
    return claims if isinstance(claims, dict) else None


def project_ref(url):
    """"abcd" dari https://abcd.supabase.co."""
    host = urlparse(url or "").hostname or ""
    return host.split(".")[0] if host.endswith(".supabase.co") else None


def check_supabase_key(name, key, url, roles, prefix):
    """Masalah sebuah kunci Supabase, tanpa menyebut nilainya."""
    if not key:
        return [f"{name} kosong"]
    claims = jwt_claims(key)
    if claims is None:
        if key.startswith(prefix):
            return []
        return [f"{name} bukan kunci Supabase (bukan JWT dan tidak diawali {prefix})"]
    problems = []
    if claims.get("role") not in roles:
        problems.append(
            f"{name} adalah kunci {claims.get('role') or 'tanpa peran'}, "
            f"seharusnya {' atau '.join(roles)}"
        )
    ref, url_ref = claims.get("ref"), project_ref(url)
    if ref and url_ref and ref != url_ref:
        problems.append(f"{name} milik proyek Supabase lain, bukan proyek di SUPABASE_URL")
    return problems


def supabase_config_problems(url, key, service_key):
    """Daftar masalah konfigurasi Supabase. Pesannya tidak memuat nilai rahasia,
    jadi aman ditulis ke log dan dijawab oleh /health/config."""
    problems = []
    if not url:
        problems.append("SUPABASE_URL kosong")
    elif not url.startswith("https://"):
        problems.append("SUPABASE_URL harus diawali https://")
    elif project_ref(url) is None:
        problems.append("SUPABASE_URL bukan alamat proyek <ref>.supabase.co")
    problems += check_supabase_key("SUPABASE_KEY", key, url, ("anon",), "sb_publishable_")
    problems += check_supabase_key(
        "SUPABASE_SERVICE_KEY", service_key, url, ("service_role",), "sb_secret_"
    )
    return problems


SUPABASE_CONFIG_PROBLEMS = supabase_config_problems(
    SUPABASE_URL, SUPABASE_KEY, SUPABASE_SERVICE_KEY
)
for _problem in SUPABASE_CONFIG_PROBLEMS:
    logger.error("Konfigurasi Supabase: %s", _problem)
class ThreadLocalSupabase:
    """Klien Supabase tersendiri untuk setiap thread.

    Klien Supabase memakai satu koneksi HTTP/2 (httpx) yang tidak aman dipakai
    bersamaan oleh beberapa thread. Endpoint sinkron FastAPI berjalan di
    thread pool, dan deskripsi gambar berjalan di latar belakang, jadi satu
    klien bersama sesekali gagal dengan RemoteProtocolError ("Server
    disconnected") saat polling bertabrakan dengan penulisan. Dengan klien per
    thread, setiap thread memakai koneksinya sendiri.
    """

    def __init__(self, key):
        self._key = key
        self._local = threading.local()

    def _client(self):
        client = getattr(self._local, "client", None)
        if client is None:
            client = create_client(SUPABASE_URL, self._key)
            self._local.client = client
        return client

    def __getattr__(self, name):
        return getattr(self._client(), name)


supabase = ThreadLocalSupabase(SUPABASE_KEY)
supabase_admin = ThreadLocalSupabase(SUPABASE_SERVICE_KEY)
TEST_LOGIN_EMAIL = os.getenv("TEST_LOGIN_EMAIL")
TEST_LOGIN_PASSWORD = os.getenv("TEST_LOGIN_PASSWORD")


def debug_endpoints_enabled():
    """Render selalu mengisi RENDER. Di sana endpoint debug tetap mati, walau
    variabelnya diisi 1 di dashboard."""
    return os.getenv("ENABLE_DEBUG_ENDPOINTS") == "1" and not os.getenv("RENDER")


ENABLE_DEBUG_ENDPOINTS = debug_endpoints_enabled()

# localhost dan IP jaringan lokal (10.x, 172.16-31.x, 192.168.x) di port mana pun.
LOCAL_ORIGIN_REGEX = (
    r"^https?://(localhost|127\.0\.0\.1|\[::1\]"
    r"|10(\.\d{1,3}){3}"
    r"|172\.(1[6-9]|2\d|3[01])(\.\d{1,3}){2}"
    r"|192\.168(\.\d{1,3}){2})(:\d+)?$"
)
# Versi web resmi di GitHub Pages (lihat .github/workflows/web.yml). Origin
# hanya skema + host, tanpa path repo. Origin lain bisa ditambah lewat
# CORS_ORIGINS. Login memakai token Bearer, bukan cookie, jadi origin yang
# diizinkan tidak bisa memakai sesi orang lain.
WEB_APP_ORIGIN = "https://haswium.github.io"
EXTRA_CORS_ORIGINS = [WEB_APP_ORIGIN] + [
    origin.strip()
    for origin in os.getenv("CORS_ORIGINS", "").split(",")
    if origin.strip() and origin.strip() != WEB_APP_ORIGIN
]

@asynccontextmanager
async def lifespan(_app):
    # Konversi yang terputus karena restart ditandai gagal.
    await asyncio.to_thread(mark_interrupted_conversions)
    yield


app = FastAPI(lifespan=lifespan)

SERVER_ERROR_DETAIL = (
    "Server mengalami kesalahan saat memproses permintaan. Coba lagi nanti, "
    "atau hubungi pengelola server kalau terus terjadi."
)


# Dipasang sebelum CORSMiddleware sehingga berada DI DALAM CORS: error yang
# tidak tertangkap tetap dijawab 500 dengan header CORS. Tanpa ini, browser
# membuang respons 500 dan aplikasi web mengira server tidak bisa dihubungi.
@app.middleware("http")
async def server_error_json(request, call_next):
    try:
        return await call_next(request)
    except Exception as error:
        logger.exception(server_error_log(request, error))
        return JSONResponse(status_code=500, content={"detail": SERVER_ERROR_DETAIL})


def server_error_log(request, error):
    """Satu baris yang mudah dicari di log: cari "SERVER_ERROR". Endpoint
    ditulis sebagai pola rute supaya error di materi berbeda terkumpul."""
    route = request.scope.get("route")
    endpoint = getattr(route, "path", None) or request.url.path
    kind = type(error)
    message = " ".join(str(error).split())[:500] or "-"
    return (
        f"SERVER_ERROR endpoint={request.method} {endpoint} "
        f"path={request.url.path} "
        f"error={kind.__module__}.{kind.__qualname__} "
        f"pesan={message}"
    )


app.add_middleware(
    CORSMiddleware,
    allow_origins=EXTRA_CORS_ORIGINS,
    allow_origin_regex=LOCAL_ORIGIN_REGEX,
    allow_methods=["*"],
    allow_headers=["*"],
)


class EmptyResponse:
    """Pengganti hasil maybe_single() yang bernilai None saat baris tidak ada."""

    data = None


EMPTY_RESPONSE = EmptyResponse()


def require_debug():
    if not ENABLE_DEBUG_ENDPOINTS:
        raise HTTPException(status_code=404, detail="Not Found")


@app.middleware("http")
async def debug_request(request, call_next):
    print(f">>> REQUEST MASUK: {request.method} {request.url.path}", flush=True)
    try:
        response = await call_next(request)
        print(f">>> RESPONSE: {response.status_code}", flush=True)
        return response
    except Exception as exc:
        import traceback

        traceback.print_exc()
        raise


class SubmittedAnswer(BaseModel):
    question_id: str
    selected_option_ids: Optional[list[str]] = None
    boolean_value: Optional[bool] = None
    text_value: Optional[str] = None
    ordered_item_ids: Optional[list[str]] = None


class AutosaveAnswerRequest(BaseModel):
    selected_option_ids: Optional[list[str]] = None
    boolean_value: Optional[bool] = None
    text_value: Optional[str] = None
    ordered_item_ids: Optional[list[str]] = None


class SubmittedAnswersRequest(BaseModel):
    answers: list[SubmittedAnswer]


def check_quiz_schedule(quiz):
    available_from = quiz["available_from"]
    deadline_at = quiz["deadline_at"]
    if available_from is None or deadline_at is None:
        raise HTTPException(
            status_code=500, detail="Jadwal kuis belum dikonfigurasi dengan benar"
        )
    start_time = datetime.fromisoformat(available_from.replace("Z", "+00:00"))
    deadline = datetime.fromisoformat(deadline_at.replace("Z", "+00:00"))
    if deadline <= start_time:
        raise HTTPException(status_code=500, detail="Jadwal kuis tidak valid")
    now = datetime.now(timezone.utc)
    if now < start_time:
        raise HTTPException(status_code=403, detail="Kuis belum tersedia")
    if now >= deadline:
        raise HTTPException(status_code=403, detail="Deadline kuis telah lewat")
    return deadline


security = HTTPBearer()


@app.get("/")
def root():
    return {"message": "Hello World"}


@app.get("/health")
def health():
    """Untuk health check Render dan membangunkan server. Tanpa database, supaya
    gangguan Supabase tidak membuat Render memulai ulang layanan."""
    return {"status": "ok"}


@app.get("/health/db")
def health_db():
    """Membaca satu baris dari Supabase supaya proyek dihitung aktif dan tidak
    di-pause karena tidak dipakai. Dipanggil workflow GitHub Actions
    keep-alive.yml setiap 3 hari. Tidak ada isi baris yang dikembalikan."""
    try:
        supabase_admin.table("subjects").select("id").limit(1).execute()
    except Exception as error:
        logger.warning("HEALTH_DB_GAGAL %s", type(error).__name__)
        return JSONResponse(status_code=503, content={"status": "error"})
    return {"status": "ok"}


@app.get("/test-supabase", dependencies=[Depends(require_debug)])
def test_supabase():
    response = supabase.table("materials").select("*").limit(1).execute()
    return {"data": response.data}


@app.get("/health/config")
def health_config():
    """Memeriksa variabel Supabase dan kesiapan database untuk unggah semua
    format, tanpa menampilkan nilai apa pun, supaya bisa dicek dari browser."""
    problems = list(SUPABASE_CONFIG_PROBLEMS)
    if not problems:
        problems += upload_setup_problems()
    return {"ok": not problems, "problems": problems}


# Kolom yang ditambahkan migrasi 008 dan dipakai unggah semua format.
MIGRATION_008_COLUMNS = (
    "source_type, source_path, conversion_status, conversion_step, "
    "conversion_error, audio_duration_seconds"
)
MIGRATION_008_MISSING = (
    "Kolom migrasi 008_format_materi.sql belum ada di tabel materials. "
    "Jalankan ulang file itu di Supabase SQL Editor"
)
BUCKET_MISSING = (
    "Bucket Storage material-files belum ada. Jalankan ulang "
    "008_format_materi.sql di Supabase SQL Editor"
)


def is_missing_column(error) -> bool:
    """PGRST204: kolom tidak ada di cache skema PostgREST. 42703: kolom tidak
    ada di Postgres."""
    code = str(getattr(error, "code", "") or "")
    text = str(getattr(error, "message", "") or error).lower()
    return code in ("PGRST204", "42703") or (
        "column" in text and ("schema cache" in text or "does not exist" in text)
    )


def is_missing_bucket(error) -> bool:
    return "bucket not found" in str(error).lower()


def upload_setup_problems() -> list[str]:
    """Migrasi 008 dan bucket material-files, yang dibutuhkan POST
    /teacher/materials/files."""
    problems = []
    try:
        supabase_admin.table("materials").select(MIGRATION_008_COLUMNS).limit(1).execute()
    except Exception as error:
        problems.append(
            MIGRATION_008_MISSING
            if is_missing_column(error)
            else f"Tabel materials tidak bisa dibaca ({type(error).__name__})"
        )
    try:
        supabase_admin.storage.get_bucket(MATERIAL_FILES_BUCKET)
    except Exception as error:
        problems.append(
            BUCKET_MISSING
            if is_missing_bucket(error) or "not found" in str(error).lower()
            else f"Bucket material-files tidak bisa diperiksa ({type(error).__name__})"
        )
    return problems


TOKEN_INVALID = "Token tidak valid atau sudah kadaluwarsa"
AUTH_UNAVAILABLE = "Server belum bisa memeriksa login. Coba lagi sebentar lagi"
AUTH_MISCONFIGURED = (
    "Server belum dikonfigurasi dengan benar, jadi login tidak bisa diperiksa. "
    "Hubungi pengelola aplikasi"
)


def redact(text, token):
    """Pesan error tanpa token, kalau token ikut tertulis di dalamnya."""
    text = str(text)
    return text.replace(token, "<token>") if token else text


def get_current_user(credentials: HTTPAuthorizationCredentials = Depends(security)):
    """Memeriksa access token ke Supabase Auth (`/auth/v1/user`) dengan
    SUPABASE_URL dan SUPABASE_KEY. Alasan gagal dicatat di log, tanpa token.

    * Token ditolak Supabase (4xx): 401, aplikasi memperbarui token sekali.
    * Konfigurasi server salah: 503, karena memperbarui token tidak menolong.
    * Supabase tidak bisa dihubungi atau error 5xx: 503.
    """
    access_token = credentials.credentials
    if not SUPABASE_URL or not SUPABASE_KEY:
        logger.error(
            "Verifikasi token tidak bisa dijalankan: %s",
            "; ".join(SUPABASE_CONFIG_PROBLEMS) or "SUPABASE_URL atau SUPABASE_KEY kosong",
        )
        raise HTTPException(status_code=503, detail=AUTH_MISCONFIGURED)
    try:
        response = supabase.auth.get_user(access_token)
    except AuthApiError as error:
        status = getattr(error, "status", None)
        code = getattr(error, "code", None)
        logger.warning(
            "Verifikasi token gagal: status %s, kode %s, pesan %s",
            status,
            code,
            redact(error, access_token),
        )
        if code == "no_api_key" or "api key" in str(error).lower():
            # SUPABASE_KEY salah, bukan token siswa yang salah.
            logger.error(
                "SUPABASE_KEY ditolak Supabase. Periksa kuncinya di dashboard Render"
            )
            raise HTTPException(status_code=503, detail=AUTH_MISCONFIGURED) from None
        if status is not None and 400 <= status < 500:
            raise HTTPException(status_code=401, detail=TOKEN_INVALID) from None
        raise HTTPException(status_code=503, detail=AUTH_UNAVAILABLE) from None
    except Exception as error:
        logger.warning(
            "Verifikasi token gagal: %s: %s",
            type(error).__name__,
            redact(error, access_token),
        )
        raise HTTPException(status_code=503, detail=AUTH_UNAVAILABLE) from None
    user = response.user if response is not None else None
    if user is None:
        logger.warning("Verifikasi token gagal: Supabase tidak mengembalikan user")
        raise HTTPException(status_code=401, detail=TOKEN_INVALID)
    return {"user": user, "access_token": access_token}


ROLE_LABELS = {"teacher": "guru", "student": "siswa"}


def get_current_profile(auth=Depends(get_current_user)):
    profile_response = (
        supabase_admin.table("users")
        .select("id, name, role")
        .eq("id", str(auth["user"].id))
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    profile = profile_response.data
    if profile is None or profile["role"] not in ROLE_LABELS:
        raise HTTPException(status_code=403, detail="Profil akun belum terdaftar")
    return {**auth, "user_id": str(auth["user"].id), "profile": profile}


def require_role(role: str):
    def dependency(auth=Depends(get_current_profile)):
        if auth["profile"]["role"] != role:
            raise HTTPException(
                status_code=403,
                detail=f"Hanya {ROLE_LABELS[role]} yang boleh mengakses endpoint ini",
            )
        return auth

    return dependency


require_teacher = require_role("teacher")
require_student = require_role("student")


def read_profile(user_id: str):
    return (
        supabase_admin.table("users")
        .select("id, name, role")
        .eq("id", user_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    ).data


def parse_time(value):
    if value is None:
        return None
    parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=timezone.utc)
    return parsed


def quiz_status(quiz, now=None):
    start_time = parse_time(quiz.get("available_from"))
    deadline = parse_time(quiz.get("deadline_at"))
    if start_time is None or deadline is None:
        return "unscheduled"
    now = now or datetime.now(timezone.utc)
    if now < start_time:
        return "upcoming"
    if now >= deadline:
        return "closed"
    return "open"


def discussion_available(quiz, now=None):
    deadline = parse_time(quiz.get("deadline_at"))
    if deadline is None:
        return False
    return (now or datetime.now(timezone.utc)) >= deadline


def is_subject_member(subject_id, student_id):
    if subject_id is None:
        return False
    response = (
        supabase_admin.table("subject_students")
        .select("subject_id")
        .eq("subject_id", subject_id)
        .eq("student_id", student_id)
        .limit(1)
        .execute()
    )
    return bool(response.data)


SUBJECT_DELETED_DETAIL = "Kelas ini sudah dihapus guru"


def deleted_subject_ids(subject_ids):
    """Yang `deleted_at`-nya terisi. Ini yang menentukan, bukan baris anggota:
    baris itu baru terhapus beberapa saat setelah `deleted_at` diisi."""
    ids = list({subject_id for subject_id in subject_ids if subject_id})
    if not ids:
        return set()
    response = (
        supabase_admin.table("subjects")
        .select("id")
        .in_("id", ids)
        .not_.is_("deleted_at", "null")
        .execute()
    )
    return {row["id"] for row in (response.data or [])}


def subject_name(subject_id) -> str:
    """Nama kelas, atau "" kalau tidak ada."""
    if not subject_id:
        return ""
    row = (
        supabase_admin.table("subjects")
        .select("name")
        .eq("id", subject_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    ).data
    return (row or {}).get("name") or ""


def subject_is_deleted(subject_id):
    return bool(deleted_subject_ids([subject_id]))


def quiz_subject_is_deleted(quiz_id):
    quiz = (
        supabase_admin.table("quizzes")
        .select("material_id")
        .eq("id", quiz_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    ).data
    if quiz is None:
        return False
    material = (
        supabase_admin.table("materials")
        .select("subject_id")
        .eq("id", quiz["material_id"])
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    ).data
    return material is not None and subject_is_deleted(material.get("subject_id"))


def reject_deleted_quiz_subject(quiz_id):
    """Untuk siswa: 410 supaya layar kuis tahu alasannya. Guru mendapat 404,
    sama seperti `get_owned_subject`."""
    if quiz_subject_is_deleted(quiz_id):
        raise HTTPException(status_code=410, detail=SUBJECT_DELETED_DETAIL)


def get_member_subject(subject_id, student_id):
    """Kelas yang boleh dibuka siswa. Kelas yang dihapus guru dijawab 410, bukan
    403: keanggotaannya ikut terhapus, tetapi siswa perlu tahu alasannya."""
    subject = (
        supabase_admin.table("subjects")
        .select("id, name, teacher_id, deleted_at")
        .eq("id", subject_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    ).data
    if subject is not None and subject.get("deleted_at"):
        raise HTTPException(status_code=410, detail=SUBJECT_DELETED_DETAIL)
    if not is_subject_member(subject_id, student_id):
        raise HTTPException(
            status_code=403, detail="Kamu belum bergabung di kelas ini"
        )
    if subject is None:
        raise HTTPException(status_code=404, detail="Kelas tidak ditemukan")
    return subject


def student_can_access_material(material, student_id):
    """Akses lewat keanggotaan kelas, atau material_access lama."""
    if is_subject_member(material.get("subject_id"), student_id):
        return True
    access_response = (
        supabase_admin.table("material_access")
        .select("id")
        .eq("material_id", material["id"])
        .eq("student_id", student_id)
        .limit(1)
        .execute()
    )
    return bool(access_response.data)


def has_submitted_pre_test(material_id, student_id):
    """Post-test terkunci sampai pre-test materi yang sama dikumpulkan.

    Materi tanpa pre-test tidak mengunci post-test.
    """
    pre_response = (
        supabase_admin.table("quizzes")
        .select("id")
        .eq("material_id", material_id)
        .eq("kind", "pre")
        .is_("deleted_at", "null")
        .execute()
    )
    pre_ids = [row["id"] for row in (pre_response.data or [])]
    if not pre_ids:
        return True
    attempt_response = (
        supabase_admin.table("quiz_attempts")
        .select("id")
        .in_("quiz_id", pre_ids)
        .eq("student_id", student_id)
        .not_.is_("submitted_at", "null")
        .limit(1)
        .execute()
    )
    return bool(attempt_response.data)


def check_post_test_unlocked(quiz, student_id):
    if quiz.get("kind") == "post" and not has_submitted_pre_test(
        quiz["material_id"], student_id
    ):
        raise HTTPException(status_code=403, detail="Kerjakan pre-test terlebih dahulu")


def get_owned_subject(subject_id, teacher_id):
    subject_response = (
        supabase_admin.table("subjects")
        .select("id, name, access_code, teacher_id, created_at")
        .eq("id", subject_id)
        .eq("teacher_id", teacher_id)
        .is_("deleted_at", "null")
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    subject = subject_response.data
    if subject is None:
        raise HTTPException(status_code=404, detail="Kelas tidak ditemukan")
    return subject


def get_owned_material(material_id, teacher_id):
    material_response = (
        supabase_admin.table("materials")
        # "*": kolom migrasi 008 (status konversi, audio) ikut terbaca kalau
        # sudah ada, tanpa membuat endpoint gagal kalau migrasinya belum jalan.
        .select("*")
        .eq("id", material_id)
        .eq("teacher_id", teacher_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    material = material_response.data
    if material is None or subject_is_deleted(material.get("subject_id")):
        raise HTTPException(status_code=404, detail="Materi tidak ditemukan")
    return material


@app.get("/test-auth", dependencies=[Depends(require_debug)])
def test_auth(auth=Depends(get_current_user)):
    user = auth["user"]
    return {"message": "Token valid", "user_id": user.id}


@app.get("/debug-auth", dependencies=[Depends(require_debug)])
def debug_auth(auth=Depends(get_current_user)):
    user = auth["user"]
    access_token = auth["access_token"]
    user_supabase = create_client(
        SUPABASE_URL,
        SUPABASE_KEY,
        options=ClientOptions(headers={"Authorization": f"Bearer {access_token}"}),
    )
    response = (
        user_supabase.table("quizzes")
        .select("id", "teacher_id")
        .eq("id", "fe14572e-34c3-4629-8d42-4fb60b176b14")
        .execute()
    )
    return {"fastapi_user_id": user.id, "quiz_data": response.data}


@app.get("/debug-policy", dependencies=[Depends(require_debug)])
def debug_policy(auth=Depends(get_current_user)):
    access_token = auth["access_token"]

    user_supabase = create_client(
        SUPABASE_URL,
        SUPABASE_KEY,
        options=ClientOptions(headers={"Authorization": f"Bearer {access_token}"}),
    )

    response = (
        user_supabase.table("quizzes")
        .select("id, teacher_id")
        .eq("id", "fe14572e-34c3-4629-8d42-4fb60b176b14")
        .eq("teacher_id", auth["user"].id)
        .execute()
    )

    return {"user_id": auth["user"].id, "matching_quiz": response.data}


@app.post("/test-login", dependencies=[Depends(require_debug)])
def test_login():
    if not TEST_LOGIN_EMAIL or not TEST_LOGIN_PASSWORD:
        raise HTTPException(
            status_code=500,
            detail="Kredensial pengujian belum dikonfigurasi",
        )

    try:
        response = supabase.auth.sign_in_with_password(
            {
                "email": TEST_LOGIN_EMAIL,
                "password": TEST_LOGIN_PASSWORD,
            }
        )
    except Exception:
        raise HTTPException(
            status_code=401,
            detail="Login pengujian gagal",
        )

    if not response.session:
        raise HTTPException(
            status_code=401,
            detail="Sesi login tidak tersedia",
        )

    return {"access_token": response.session.access_token}


@app.post("/quizzes/{quiz_id}/questions")
def save_ai_output(quiz_id: str, data: AIOutput, auth=Depends(get_current_user)):
    user = auth["user"]
    access_token = auth["access_token"]
    profile_response = (
        supabase_admin.table("users")
        .select("role")
        .eq("id", str(user.id))
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    profile = profile_response.data
    if profile is None or profile["role"] != "teacher":
        raise HTTPException(
            status_code=403, detail="Hanya guru yang boleh mengakses endpoint ini"
        )
    user_supabase = create_client(
        SUPABASE_URL,
        SUPABASE_KEY,
        options=ClientOptions(headers={"Authorization": f"Bearer {access_token}"}),
    )
    quiz_response = (
        user_supabase.table("quizzes")
        .select("teacher_id")
        .eq("id", quiz_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    quiz = quiz_response.data
    if quiz is None or quiz_subject_is_deleted(quiz_id):
        raise HTTPException(status_code=404, detail="Quiz tidak ditemukan")
    if quiz["teacher_id"] != user.id:
        raise HTTPException(status_code=403, detail="Anda bukan pemilik quiz ini")

    saved_questions = []

    for question in data.questions:
        question_data = {
            "quiz_id": quiz_id,
            "type": question.type,
            "question": question.question,
            "explanation": question.explanation,
        }
        question_response = (
            supabase_admin.table("questions").insert(question_data).execute()
        )
        saved_question = question_response.data[0]
        if question.type == "multiple_choice":
            options_data = [
                {
                    "question_id": saved_question["id"],
                    "text": option.text,
                    "is_correct": option.is_correct,
                }
                for option in question.options
            ]
            supabase_admin.table("question_options").insert(options_data).execute()
        elif question.type == "true_false":
            supabase_admin.table("questions").update(
                {"correct_answer": question.correct_answer}
            ).eq("id", saved_question["id"]).execute()
            saved_question["correct_answer"] = question.correct_answer
        elif question.type == "text":
            answers_data = [
                {"question_id": saved_question["id"], "answer": answer.answer}
                for answer in question.answers
            ]
            supabase_admin.table("question_answers").insert(answers_data).execute()
        elif question.type == "ordering":
            items_data = [
                {
                    "question_id": saved_question["id"],
                    "text": item.text,
                    "correct_order": item.correct_order,
                }
                for item in question.items
            ]
            supabase_admin.table("question_items").insert(items_data).execute()
        saved_questions.append(saved_question)

    return {"message": "Questions berhasil disimpan!", "questions": saved_questions}


@app.get("/quizzes/{quiz_id}")
def get_quiz(quiz_id: str, auth=Depends(get_current_user)):
    user = auth["user"]
    access_token = auth["access_token"]
    profile_response = (
        supabase_admin.table("users")
        .select("role")
        .eq("id", str(user.id))
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    profile = profile_response.data
    if profile is None or profile["role"] != "teacher":
        raise HTTPException(
            status_code=403, detail="Hanya guru yang boleh mengakses endpoint ini"
        )
    user_supabase = create_client(
        SUPABASE_URL,
        SUPABASE_KEY,
        options=ClientOptions(headers={"Authorization": f"Bearer {access_token}"}),
    )
    quiz_response = (
        user_supabase.table("quizzes")
        .select(
            "id, title, material_id, teacher_id, attempt_limit, created_at, "
            "kind, available_from, deadline_at"
        )
        .eq("id", quiz_id)
        .eq("teacher_id", user.id)
        .is_("deleted_at", "null")
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    quiz = quiz_response.data
    if quiz is None or quiz_subject_is_deleted(quiz_id):
        raise HTTPException(status_code=404, detail="Quiz tidak ditemukan")
    questions_response = (
        supabase_admin.table("questions")
        .select("id, type, question, correct_answer, explanation")
        .eq("quiz_id", quiz_id)
        .execute()
    )
    questions = questions_response.data or []

    for question in questions:
        question_id = question["id"]
        if question["type"] == "multiple_choice":
            response = (
                supabase_admin.table("question_options")
                .select("id, text, is_correct")
                .eq("question_id", question_id)
                .execute()
            )
            question["options"] = response.data or []
        elif question["type"] == "text":
            response = (
                supabase_admin.table("question_answers")
                .select("id, answer")
                .eq("question_id", question_id)
                .execute()
            )
            question["answer"] = response.data or []
        elif question["type"] == "ordering":
            response = (
                supabase_admin.table("question_items")
                .select("id, text, correct_order")
                .eq("question_id", question_id)
                .order("correct_order")
                .execute()
            )
            question["items"] = response.data or []

    return {"quiz": quiz, "questions": questions}


@app.get("/student/materials")
def get_student_materials(auth=Depends(get_current_user)):
    user_id = str(auth["user"].id)
    profile_response = (
        supabase_admin.table("users")
        .select("id, role")
        .eq("id", user_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    profile = profile_response.data
    if profile is None or profile["role"] != "student":
        raise HTTPException(
            status_code=403, detail="Hanya siswa yang dapat mengakses daftar materi"
        )
    access_response = (
        supabase_admin.table("material_access")
        .select("material_id")
        .eq("student_id", user_id)
        .execute()
    )
    material_ids = [row["material_id"] for row in (access_response.data or [])]
    membership_response = (
        supabase_admin.table("subject_students")
        .select("subject_id")
        .eq("student_id", user_id)
        .execute()
    )
    subject_ids = [row["subject_id"] for row in (membership_response.data or [])]
    materials = []
    if material_ids:
        materials_response = (
            supabase_admin.table("materials")
            .select("id, title, is_published, subject_id")
            .in_("id", material_ids)
            .eq("is_published", True)
            .execute()
        )
        materials.extend(materials_response.data or [])
    if subject_ids:
        subject_materials_response = (
            supabase_admin.table("materials")
            .select("id, title, is_published, subject_id")
            .in_("subject_id", subject_ids)
            .eq("is_published", True)
            .execute()
        )
        known_ids = {material["id"] for material in materials}
        materials.extend(
            material
            for material in (subject_materials_response.data or [])
            if material["id"] not in known_ids
        )
    deleted = deleted_subject_ids(material.get("subject_id") for material in materials)
    return {
        "materials": [
            {key: material[key] for key in ("id", "title", "is_published")}
            for material in materials
            if material.get("subject_id") not in deleted
        ]
    }


@app.get("/student/quizzes/{quiz_id}")
def get_student_quiz(quiz_id: str, auth=Depends(get_current_user)):
    user = auth["user"]
    user_id = str(user.id)

    profile_response = (
        supabase_admin.table("users")
        .select("id, role")
        .eq("id", user_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    profile = profile_response.data
    if profile is None or profile["role"] != "student":
        raise HTTPException(
            status_code=403, detail="Hanya siswa yang dapat mengakses kuis"
        )

    quiz_response = (
        supabase_admin.table("quizzes")
        .select(
            "id, title, material_id, attempt_limit, deleted_at, "
            "kind, available_from, deadline_at"
        )
        .eq("id", quiz_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    quiz = quiz_response.data
    if quiz is None or quiz["deleted_at"] is not None:
        raise HTTPException(status_code=404, detail="Kuis tidak ditemukan")
    reject_deleted_quiz_subject(quiz_id)
    material_id = quiz["material_id"]

    material_response = (
        supabase_admin.table("materials")
        .select("id, is_published, subject_id")
        .eq("id", material_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    material = material_response.data
    if material is None or not material["is_published"]:
        raise HTTPException(status_code=403, detail="Materi belum dipublikasikan")

    if not student_can_access_material(material, user_id):
        raise HTTPException(
            status_code=403, detail="Anda tidak memiliki akses ke materi ini"
        )
    check_quiz_schedule(quiz)
    check_post_test_unlocked(quiz, user_id)

    questions_response = (
        supabase_admin.table("questions")
        .select("id, type, question")
        .eq("quiz_id", quiz_id)
        .execute()
    )
    questions = questions_response.data or []
    if not questions:
        raise HTTPException(status_code=400, detail="Kuis belum memiliki soal")

    for question in questions:
        question_id = question["id"]
        question_type = question["type"]
        if question_type == "multiple_choice":
            options_response = (
                supabase_admin.table("question_options")
                .select("id, text")
                .eq("question_id", question_id)
                .execute()
            )
            options = options_response.data or []
            random.shuffle(options)
            question["options"] = options
        elif question_type == "true_false":
            pass
        elif question_type == "text":
            pass
        elif question_type == "ordering":
            items_response = (
                supabase_admin.table("question_items")
                .select("id, text")
                .eq("question_id", question_id)
                .execute()
            )
            items = items_response.data or []
            random.shuffle(items)
            question["items"] = items

    return {
        "quiz": {
            "id": quiz["id"],
            "title": quiz["title"],
            "attempt_limit": quiz["attempt_limit"],
        },
        "questions": questions,
    }


@app.post("/quizzes/{quiz_id}/attempts")
def start_quiz_attempt(quiz_id: str, auth=Depends(get_current_user)):
    user = auth["user"]
    profile_supabase = (
        supabase_admin.table("users")
        .select("id, role")
        .eq("id", str(user.id))
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    profile = profile_supabase.data
    if profile is None or profile["role"] != "student":
        raise HTTPException(
            status_code=403, detail="Hanya siswa yang dapat memulai kuis"
        )
    quiz_response = (
        supabase_admin.table("quizzes")
        .select(
            "id, material_id, attempt_limit, deleted_at, available_from, deadline_at, "
            "kind"
        )
        .eq("id", quiz_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    quiz = quiz_response.data
    if quiz is None or quiz["deleted_at"] is not None:
        raise HTTPException(status_code=404, detail="Kuis tidak ditemukan")
    reject_deleted_quiz_subject(quiz_id)
    check_quiz_schedule(quiz)
    material_id = quiz["material_id"]
    material_response = (
        supabase_admin.table("materials")
        .select("id,is_published,subject_id")
        .eq("id", material_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    material = material_response.data
    if material is None or not material["is_published"]:
        raise HTTPException(status_code=403, detail="Materi belum dipublikasikan")
    if not student_can_access_material(material, str(user.id)):
        raise HTTPException(
            status_code=403, detail="Anda tidak memiliki akses ke materi ini"
        )
    check_post_test_unlocked(quiz, str(user.id))
    attempt_response = (
        supabase_admin.table("quiz_attempts")
        .select("id, submitted_at")
        .eq("quiz_id", quiz_id)
        .eq("student_id", str(user.id))
        .execute()
    )
    previous_attempts = attempt_response.data or []
    unfinished_attempt = next(
        (attempt for attempt in previous_attempts if attempt["submitted_at"] is None),
        None,
    )
    if unfinished_attempt is not None:
        return {
            "message": "Melanjutkan percobaan kuis yang belum selesai",
            "attempt": unfinished_attempt,
        }
    attempt_limit = quiz["attempt_limit"]
    if attempt_limit is not None and len(previous_attempts) >= attempt_limit:
        raise HTTPException(
            status_code=403, detail="Batas percobaan kuis sudah tercapai"
        )

    questions_response = (
        supabase_admin.table("questions").select("id").eq("quiz_id", quiz_id).execute()
    )
    total_questions = len(questions_response.data)
    if total_questions == 0:
        raise HTTPException(status_code=400, detail="Kuis belum memiliki soal")
    attempt_response = (
        supabase_admin.table("quiz_attempts")
        .insert(
            {
                "quiz_id": quiz_id,
                "student_id": str(user.id),
                "total_questions": total_questions,
            }
        )
        .execute()
    )
    attempt = attempt_response.data[0]
    return {"message": "Percobaan kuis berhasil dimulai", "attempt": attempt}


@app.put("/student/attempts/{attempt_id}/answers/{question_id}")
def autosave_quiz_answer(
    attempt_id: str,
    question_id: str,
    data: SubmittedAnswer,
    auth=Depends(get_current_user),
):
    user_id = str(auth["user"].id)
    profile_response = (
        supabase_admin.table("users")
        .select("id, role")
        .eq("id", user_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    profile = profile_response.data
    if profile is None or profile["role"] != "student":
        raise HTTPException(
            status_code=403, detail="Hanya siswa yang dapat menyimpan jawaban"
        )
    attempt_response = (
        supabase_admin.table("quiz_attempts")
        .select("id, quiz_id, student_id, submitted_at")
        .eq("id", attempt_id)
        .eq("student_id", user_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    attempt = attempt_response.data
    if attempt is None:
        raise HTTPException(status_code=404, detail="Percobaan kuis tidak ditemukan")
    reject_deleted_quiz_subject(attempt["quiz_id"])
    if attempt["submitted_at"] is not None:
        raise HTTPException(status_code=409, detail="Percobaan kuis sudah selesai")
    quiz_response = (
        supabase_admin.table("quizzes")
        .select("id, available_from, deadline_at, deleted_at")
        .eq("id", attempt["quiz_id"])
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    quiz = quiz_response.data
    if quiz is None or quiz["deleted_at"] is not None:
        raise HTTPException(status_code=404, detail="Kuis tidak ditemukan")
    check_quiz_schedule(quiz)
    if str(data.question_id) != question_id:
        raise HTTPException(
            status_code=400, detail="ID soal pada URL dan body tidak sama"
        )
    question_response = (
        supabase_admin.table("questions")
        .select("id, type, correct_answer")
        .eq("id", question_id)
        .eq("quiz_id", attempt["quiz_id"])
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    question = question_response.data
    if question is None:
        raise HTTPException(
            status_code=404, detail="Soal tidak ditemukan dalam kuis ini"
        )
    provided_values = [
        data.selected_option_ids is not None,
        data.boolean_value is not None,
        data.text_value is not None,
        data.ordered_item_ids is not None,
    ]
    if sum(provided_values) != 1:
        raise HTTPException(status_code=400, detail="Kirim tepat satu format jawaban")
    question_type = question["type"]
    is_correct = False
    answer_options = []
    answer_boolean = None
    answer_text = None
    answer_order_items = []
    if question_type == "multiple_choice":
        selected_ids = data.selected_option_ids
        if selected_ids is None or len(selected_ids) != 1:
            raise HTTPException(
                status_code=400,
                detail="Pilih tepat satu opsi",
            )
        if len(selected_ids) != len(set(selected_ids)):
            raise HTTPException(
                status_code=400, detail="Opsi yang sama tidak boleh dipilih berulang"
            )
        options_response = (
            supabase_admin.table("question_options")
            .select("id, is_correct")
            .eq("question_id", question_id)
            .execute()
        )
        options = options_response.data or []
        option_map = {str(option["id"]): option for option in options}
        selected_id = selected_ids[0]
        if selected_id not in option_map:
            raise HTTPException(
                status_code=400,
                detail="Opsi tidak valid untuk soal ini",
            )
        correct_ids = {
            str(option["id"]) for option in options if option["is_correct"] is True
        }
        if len(correct_ids) != 1:
            raise HTTPException(
                status_code=400,
                detail="Soal harus memiliki tepat satu opsi benar",
            )
        is_correct = selected_id in correct_ids
        answer_options = [{"option_id": selected_id}]
    elif question_type == "true_false":
        if data.boolean_value is None:
            raise HTTPException(
                status_code=400, detail="Jawaban harus berupa true atau false"
            )
        if not isinstance(question["correct_answer"], bool):
            raise HTTPException(
                status_code=500, detail="Kunci jawaban benar/salah belum valid"
            )
        is_correct = data.boolean_value == question["correct_answer"]
        answer_boolean = {"value": data.boolean_value}
    elif question_type == "text":
        if data.text_value is None:
            raise HTTPException(status_code=400, detail="Jawaban harus berupa teks")
        accepted_response = (
            supabase_admin.table("question_answers")
            .select("answer")
            .eq("question_id", question_id)
            .execute()
        )
        accepted_answers = accepted_response.data or []
        normalize = lambda value: " ".join(value.strip().casefold().split())
        is_correct = any(
            normalize(data.text_value) == normalize(item["answer"])
            for item in accepted_answers
        )
        answer_text = {"value": data.text_value}
    elif question_type == "ordering":
        ordered_ids = data.ordered_item_ids
        if ordered_ids is None:
            raise HTTPException(
                status_code=400, detail="Jawaban harus berupa urutan item"
            )
        if len(ordered_ids) != len(set(ordered_ids)):
            raise HTTPException(
                status_code=400, detail="Item yang sama tidak boleh muncul berulang"
            )
        items_response = (
            supabase_admin.table("question_items")
            .select("id, correct_order")
            .eq("question_id", question_id)
            .execute()
        )
        items = items_response.data or []
        item_map = {str(item["id"]): item for item in items}
        valid_item_ids = set(item_map.keys())
        if set(ordered_ids) != valid_item_ids:
            raise HTTPException(
                status_code=400, detail="Urutan harus memuat semua item tepat satu kali"
            )
        expected_order = [
            str(item["id"])
            for item in sorted(items, key=lambda item: item["correct_order"])
        ]
        is_correct = ordered_ids == expected_order
        answer_order_items = [
            {"item_id": item_id, "selected_order": position}
            for position, item_id in enumerate(ordered_ids, start=1)
        ]
    else:
        raise HTTPException(
            status_code=400, detail=f"Tipe soal tidak dikenal: {question_type}"
        )
    answer_response = (
        supabase_admin.table("answers")
        .upsert(
            {
                "attempt_id": attempt_id,
                "question_id": question_id,
                "is_correct": is_correct,
            },
            on_conflict="attempt_id,question_id",
        )
        .execute()
    )
    if not answer_response.data:
        raise HTTPException(status_code=500, detail="Jawaban gagal disimpan")
    answer_id = answer_response.data[0]["id"]
    supabase_admin.table("answer_options").delete().eq("answer_id", answer_id).execute()
    supabase_admin.table("answer_boolean").delete().eq("answer_id", answer_id).execute()
    supabase_admin.table("answer_text").delete().eq("answer_id", answer_id).execute()
    supabase_admin.table("answer_order_items").delete().eq(
        "answer_id", answer_id
    ).execute()
    if answer_options:
        supabase_admin.table("answer_options").insert(
            [
                {"answer_id": answer_id, "option_id": item["option_id"]}
                for item in answer_options
            ]
        ).execute()
    elif answer_boolean is not None:
        supabase_admin.table("answer_boolean").insert(
            {"answer_id": answer_id, "value": answer_boolean["value"]}
        ).execute()
    elif answer_text is not None:
        supabase_admin.table("answer_text").insert(
            {"answer_id": answer_id, "value": answer_text["value"]}
        ).execute()
    elif answer_order_items:
        supabase_admin.table("answer_order_items").insert(
            [
                {
                    "answer_id": answer_id,
                    "item_id": item["item_id"],
                    "selected_order": item["selected_order"],
                }
                for item in answer_order_items
            ]
        ).execute()
    return {
        "message": "Jawaban berhasil disimpan",
        "attempt_id": attempt_id,
        "question_id": question_id,
        "is_correct": is_correct,
    }


@app.post("/student/attempts/{attempt_id}/submit")
def submit_quiz_answers(attempt_id: str, auth=Depends(get_current_user)):
    print("DEBUG: ENDPOINT SUBMIT TERPANGGIL", flush=True)
    try:
        user_id = str(auth["user"].id)
        profile_response = (
            supabase_admin.table("users")
            .select("id, role")
            .eq("id", user_id)
            .maybe_single()
            .execute()
            or EMPTY_RESPONSE
        )
        profile = profile_response.data
        if profile is None or profile["role"] != "student":
            raise HTTPException(
                status_code=403, detail="Hanya siswa yang dapat mengumpulkan jawaban"
            )

        attempt_response = (
            supabase_admin.table("quiz_attempts")
            .select("id, quiz_id, student_id, submitted_at")
            .eq("id", attempt_id)
            .eq("student_id", user_id)
            .maybe_single()
            .execute()
            or EMPTY_RESPONSE
        )
        attempt = attempt_response.data
        if attempt is None:
            raise HTTPException(
                status_code=404, detail="Percobaan kuis tidak ditemukan"
            )
        reject_deleted_quiz_subject(attempt["quiz_id"])
        if attempt["submitted_at"] is not None:
            raise HTTPException(
                status_code=409, detail="Percobaan kuis sudah dikumpulkan"
            )
        quiz_response = (
            supabase_admin.table("quizzes")
            .select("id, deadline_at, deleted_at")
            .eq("id", attempt["quiz_id"])
            .maybe_single()
            .execute()
            or EMPTY_RESPONSE
        )
        quiz = quiz_response.data
        if quiz is None or quiz["deleted_at"] is not None:
            raise HTTPException(status_code=404, detail="Kuis tidak ditemukan")
        if quiz["deadline_at"] is None:
            raise HTTPException(
                status_code=500, detail="Jadwal kuis belum dikonfigurasi dengan benar"
            )
        deadline = datetime.fromisoformat(quiz["deadline_at"].replace("Z", "+00:00"))
        if deadline.tzinfo is None:
            deadline = deadline.replace(tzinfo=timezone.utc)
        submitted_at = datetime.now(timezone.utc)
        questions_response = (
            supabase_admin.table("questions")
            .select("id, type, correct_answer")
            .eq("quiz_id", attempt["quiz_id"])
            .execute()
        )
        questions = questions_response.data or []
        if not questions:
            raise HTTPException(status_code=400, detail="Kuis belum memiliki soal")
        question_ids = [question["id"] for question in questions]
        answer_response = (
            supabase_admin.table("answers")
            .select("id, question_id")
            .eq("attempt_id", attempt_id)
            .execute()
        )
        saved_answers = answer_response.data or []
        answer_map = {answer["question_id"]: answer["id"] for answer in saved_answers}
        if any(question_id not in question_ids for question_id in answer_map):
            raise HTTPException(
                status_code=500, detail="Terdapat jawaban yang tidak sesuai dengan kuis"
            )
        correct_count = 0
        for question in questions:
            question_id = question["id"]
            question_type = question["type"]
            answer_id = answer_map.get(question_id)
            if answer_id is None:
                continue
            is_correct = False
            if question_type == "multiple_choice":
                selected_response = (
                    supabase_admin.table("answer_options")
                    .select("option_id")
                    .eq("answer_id", answer_id)
                    .execute()
                )
                selected_ids = {
                    row["option_id"] for row in (selected_response.data or [])
                }
                options_response = (
                    supabase_admin.table("question_options")
                    .select("id, is_correct")
                    .eq("question_id", question_id)
                    .execute()
                )
                options = options_response.data or []
                correct_ids = {
                    option["id"] for option in options if option["is_correct"] is True
                }
                is_correct = len(correct_ids) == 1 and selected_ids == correct_ids
            elif question_type == "true_false":
                boolean_response = (
                    supabase_admin.table("answer_boolean")
                    .select("value")
                    .eq("answer_id", answer_id)
                    .maybe_single()
                    .execute()
                    or EMPTY_RESPONSE
                )
                boolean_answer = boolean_response.data
                is_correct = (
                    boolean_answer is not None
                    and boolean_answer["value"] == question["correct_answer"]
                )
            elif question_type == "text":
                text_response = (
                    supabase_admin.table("answer_text")
                    .select("value")
                    .eq("answer_id", answer_id)
                    .maybe_single()
                    .execute()
                    or EMPTY_RESPONSE
                )
                text_answer = text_response.data
                accepted_response = (
                    supabase_admin.table("question_answers")
                    .select("answer")
                    .eq("question_id", question_id)
                    .execute()
                )
                accepted_answers = accepted_response.data or []
                if text_answer is not None:
                    normalize = lambda value: " ".join(value.strip().casefold().split())
                    is_correct = any(
                        normalize(text_answer["value"]) == normalize(item["answer"])
                        for item in accepted_answers
                    )
            elif question_type == "ordering":
                order_response = (
                    supabase_admin.table("answer_order_items")
                    .select("item_id, selected_order")
                    .eq("answer_id", answer_id)
                    .execute()
                )
                selected_items = order_response.data or []
                items_response = (
                    supabase_admin.table("question_items")
                    .select("id, correct_order")
                    .eq("question_id", question_id)
                    .execute()
                )
                items = items_response.data or []
                selected_order = [
                    row["item_id"]
                    for row in sorted(
                        selected_items, key=lambda row: row["selected_order"]
                    )
                ]
                expected_order = [
                    item["id"]
                    for item in sorted(items, key=lambda item: item["correct_order"])
                ]
                is_correct = (
                    len(selected_order) == len(expected_order)
                    and selected_order == expected_order
                )
            else:
                raise HTTPException(
                    status_code=400, detail=f"Tipe soal tidak dikenal: {question_type}"
                )
            supabase_admin.table("answers").update({"is_correct": is_correct}).eq(
                "id", answer_id
            ).execute()
            if is_correct:
                correct_count += 1
        update_response = (
            supabase_admin.table("quiz_attempts")
            .update(
                {
                    "correct_count": correct_count,
                    "total_questions": len(questions),
                    "submitted_at": submitted_at.isoformat(),
                }
            )
            .eq("id", attempt_id)
            .eq("student_id", user_id)
            .is_("submitted_at", "null")
            .execute()
        )
        if not update_response.data:
            raise HTTPException(
                status_code=409, detail="Percobaan kuis sudah dikumpulkan"
            )
        return {
            "message": "Jawaban berhasil dikumpulkan",
            "attempt_id": attempt_id,
            "correct_count": correct_count,
            "total_questions": len(questions),
            "submitted_at": submitted_at.isoformat(),
            "deadline_passed": submitted_at >= deadline,
        }
    except HTTPException:
        raise
    except Exception:
        logging.exception("Error saat submit kuis")
        raise


def build_review(attempt_id, quiz_id, include_key):
    """Soal dan jawaban siswa pada satu percobaan.

    include_key menambahkan jawaban benar dan pembahasan, hanya untuk dipakai
    setelah tenggat kuis lewat.
    """
    question_response = (
        supabase_admin.table("questions")
        .select("id, type, question, correct_answer, explanation")
        .eq("quiz_id", quiz_id)
        .execute()
    )
    questions = question_response.data or []
    answers_response = (
        supabase_admin.table("answers")
        .select("id, question_id, is_correct")
        .eq("attempt_id", attempt_id)
        .execute()
    )
    answers = answers_response.data or []
    answer_map = {str(answer["question_id"]): answer for answer in answers}
    review = []
    for question in questions:
        question_id = str(question["id"])
        answer = answer_map.get(question_id)
        answer_id = answer["id"] if answer else None
        item = {
            "question_id": question_id,
            "type": question["type"],
            "question": question["question"],
            "answer": None,
            "is_correct": answer.get("is_correct") if answer else False,
        }
        if question["type"] == "multiple_choice":
            options_response = (
                supabase_admin.table("question_options")
                .select("id, text, is_correct")
                .eq("question_id", question_id)
                .execute()
            )
            options = options_response.data or []
            selected_ids = set()
            if answer_id:
                selected_response = (
                    supabase_admin.table("answer_options")
                    .select("option_id")
                    .eq("answer_id", answer_id)
                    .execute()
                )
                selected_ids = {
                    str(row["option_id"]) for row in (selected_response.data or [])
                }
            item["options"] = []
            for option in options:
                option_item = {
                    "option_id": str(option["id"]),
                    "text": option["text"],
                    "selected": str(option["id"]) in selected_ids,
                }
                if include_key:
                    option_item["is_correct"] = option["is_correct"]
                item["options"].append(option_item)
        elif question["type"] == "true_false":
            if answer_id:
                response = (
                    supabase_admin.table("answer_boolean")
                    .select("value")
                    .eq("answer_id", answer_id)
                    .maybe_single()
                    .execute()
                    or EMPTY_RESPONSE
                )
                saved = response.data
                if saved is not None:
                    item["answer"] = saved["value"]
            if include_key:
                item["correct_answer"] = question["correct_answer"]
        elif question["type"] == "text":
            if answer_id:
                response = (
                    supabase_admin.table("answer_text")
                    .select("value")
                    .eq("answer_id", answer_id)
                    .maybe_single()
                    .execute()
                    or EMPTY_RESPONSE
                )
                saved = response.data
                if saved is not None:
                    item["answer"] = saved["value"]
            if include_key:
                accepted_response = (
                    supabase_admin.table("question_answers")
                    .select("answer")
                    .eq("question_id", question_id)
                    .execute()
                )
                item["accepted_answers"] = [
                    row["answer"] for row in (accepted_response.data or [])
                ]
        elif question["type"] == "ordering":
            items_response = (
                supabase_admin.table("question_items")
                .select("id, text, correct_order")
                .eq("question_id", question_id)
                .execute()
            )
            question_items = items_response.data or []
            selected_order_map = {}
            if answer_id:
                order_response = (
                    supabase_admin.table("answer_order_items")
                    .select("item_id, selected_order")
                    .eq("answer_id", answer_id)
                    .execute()
                )
                selected_order_map = {
                    str(row["item_id"]): row["selected_order"]
                    for row in (order_response.data or [])
                }
            item["items"] = []
            for question_item in sorted(
                question_items,
                key=lambda question_item: (
                    selected_order_map.get(str(question_item["id"])) is None,
                    selected_order_map.get(str(question_item["id"]), 0),
                ),
            ):
                order_item = {
                    "item_id": str(question_item["id"]),
                    "text": question_item["text"],
                    "selected_order": selected_order_map.get(str(question_item["id"])),
                }
                if include_key:
                    order_item["correct_order"] = question_item["correct_order"]
                item["items"].append(order_item)
        if include_key:
            item["explanation"] = question["explanation"]
        review.append(item)
    return review


def get_student_attempt(attempt_id, student_id):
    attempt_response = (
        supabase_admin.table("quiz_attempts")
        .select("id, quiz_id, student_id, submitted_at, correct_count, total_questions")
        .eq("id", attempt_id)
        .eq("student_id", student_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    attempt = attempt_response.data
    if attempt is None:
        raise HTTPException(status_code=404, detail="Percobaan kuis tidak ditemukan.")
    reject_deleted_quiz_subject(attempt["quiz_id"])
    return attempt


def get_attempt_quiz(attempt):
    quiz_response = (
        supabase_admin.table("quizzes")
        .select("id, title, deadline_at")
        .eq("id", attempt["quiz_id"])
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    quiz = quiz_response.data
    if quiz is None:
        raise HTTPException(status_code=404, detail="Kuis tidak ditemukan.")
    return quiz


@app.get("/student/attempts/{attempt_id}/result")
def get_quiz_result(attempt_id: str, auth=Depends(get_current_user)):
    user_id = str(auth["user"].id)
    profile_response = (
        supabase_admin.table("users")
        .select("id, role")
        .eq("id", user_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    profile = profile_response.data
    if profile is None or profile["role"] != "student":
        raise HTTPException(
            status_code=403, detail="Hanya murid yang boleh melihat hasil kuis."
        )
    attempt = get_student_attempt(attempt_id, user_id)
    if attempt["submitted_at"] is None:
        raise HTTPException(status_code=409, detail="Percobaan kuis belum dikumpulkan.")
    quiz = get_attempt_quiz(attempt)
    review = build_review(attempt_id, attempt["quiz_id"], include_key=False)
    return {
        "attempt_id": attempt["id"],
        "quiz_id": attempt["quiz_id"],
        "quiz_title": quiz["title"],
        "score": attempt["correct_count"],
        "total_questions": attempt["total_questions"],
        "submitted_at": attempt["submitted_at"],
        "deadline_at": quiz["deadline_at"],
        "discussion_available": discussion_available(quiz),
        "review": review,
    }


@app.get("/student/attempts/{attempt_id}/discussion")
def get_quiz_discussion(attempt_id: str, auth=Depends(require_student)):
    attempt = get_student_attempt(attempt_id, auth["user_id"])
    quiz = get_attempt_quiz(attempt)
    if not discussion_available(quiz):
        raise HTTPException(
            status_code=403,
            detail="Pembahasan baru terbuka setelah tenggat kuis lewat.",
        )
    review = build_review(attempt_id, attempt["quiz_id"], include_key=True)
    return {
        "attempt_id": attempt["id"],
        "quiz_id": attempt["quiz_id"],
        "quiz_title": quiz["title"],
        "score": attempt["correct_count"],
        "total_questions": attempt["total_questions"],
        "submitted_at": attempt["submitted_at"],
        "deadline_at": quiz["deadline_at"],
        "review": review,
    }


@app.post("/validate-ai")
def validate_ai(data: AIOutput, auth=Depends(require_teacher)):
    return {"message": "Output AI valid!", "data": data}


@app.post("/teacher/materials/upload")
async def upload_material_pdf(
    title: str = Form(...),
    file: UploadFile = File(...),
    subject_id: Optional[str] = Form(None),
    current_user=Depends(get_current_user),
):
    user = current_user["user"]
    user_data = (
        supabase_admin.table("users")
        .select("role")
        .eq("id", str(user.id))
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    if not user_data.data or user_data.data["role"] != "teacher":
        raise HTTPException(
            status_code=403, detail="Hanya guru yang boleh mengunggah materi."
        )
    teacher_id = str(user.id)
    if subject_id is not None:
        get_owned_subject(subject_id, teacher_id)

    # content_type dari klien tidak dipercaya: HP sering mengirim PDF sebagai
    # application/octet-stream. Yang diperiksa ekstensi dan isi file.
    if not (file.filename or "").lower().endswith(".pdf"):
        raise HTTPException(status_code=400, detail="File harus berformat PDF.")
    file_bytes = await file.read()
    if not file_bytes.startswith(b"%PDF-"):
        raise HTTPException(status_code=400, detail="Isi file bukan PDF yang valid.")
    max_size = 20 * 1024 * 1024
    if len(file_bytes) > max_size:
        raise HTTPException(status_code=413, detail="Ukuran PDF maksimal 20 MB.")

    try:
        with pymupdf.open(stream=file_bytes, filetype="pdf") as pdf:
            extracted_text = "\n".join(page.get_text() for page in pdf)
            total_pages = len(pdf)
            total_images = sum(len(page.get_images(full=True)) for page in pdf)
        sections = split_pdf_bytes(file_bytes)
    except Exception as e:
        print("ERROR EKSTRAKSI PDF:", repr(e))
        raise HTTPException(status_code=400, detail="PDF tidak dapat diproses.")

    file_path = f"{teacher_id}/{uuid4()}.pdf"
    try:
        supabase_admin.storage.from_("materials-pdf").upload(
            path=file_path,
            file=file_bytes,
            file_options={"content-type": "application/pdf", "upsert": "false"},
        )
    except Exception as e:
        print("ERROR SUPABASE STORAGE:", repr(e))
        raise HTTPException(
            status_code=500, detail="Gagal mengunggah PDF ke penyimpanan."
        )

    material = None
    image_paths = []
    try:
        result = (
            supabase_admin.table("materials")
            .insert(
                {
                    "title": title,
                    "file_url": file_path,
                    "teacher_id": teacher_id,
                    "subject_id": subject_id,
                    "is_published": False,
                }
            )
            .execute()
        )
        material = result.data[0]
        section_rows = [
            section.as_row(material["id"], position)
            for position, section in enumerate(sections, start=1)
        ]
        saved_sections = (
            supabase_admin.table("material_sections").insert(section_rows).execute()
        ).data or []
        # Gambar disimpan sekarang (belum dideskripsikan), supaya daftar
        # gambar dan syarat terbit langsung lengkap. Deskripsi AI dibuat lewat
        # endpoint generate-image-description, yang dipanggil aplikasi
        # setelah unggah selesai.
        with pymupdf.open(stream=file_bytes, filetype="pdf") as pdf:
            store_page_images(pdf, material["id"], teacher_id, set(), image_paths)
    except Exception as e:
        print("ERROR SIMPAN MATERI:", repr(e))
        if material is not None:
            try:
                # Tabel lama material_images tidak memakai on delete cascade.
                supabase_admin.table("material_images").delete().eq(
                    "material_id", material["id"]
                ).execute()
                supabase_admin.table("materials").delete().eq(
                    "id", material["id"]
                ).execute()
            except Exception:
                pass
        try:
            supabase_admin.storage.from_("materials-pdf").remove([file_path])
            if image_paths:
                supabase_admin.storage.from_("material-images").remove(image_paths)
        except Exception:
            pass
        raise HTTPException(
            status_code=500,
            detail="PDF tersimpan, tetapi metadata materi gagal disimpan.",
        )
    return {
        "message": "PDF berhasil diunggah dan diekstraksi.",
        "material": material,
        "extraction": {
            "total_pages": total_pages,
            "total_images": total_images,
            "extracted_text": extracted_text,
        },
        "sections": [
            {
                "id": section["id"],
                "position": section["position"],
                "title": section["title"],
                "page_start": section["page_start"],
                "page_end": section["page_end"],
                "image_count": section["image_count"],
            }
            for section in sorted(saved_sections, key=lambda row: row["position"])
        ],
    }


class PastedTextPreviewRequest(BaseModel):
    title: str = Field(default="", max_length=200)
    text: str = Field(max_length=MAX_TEXT_LENGTH)


class PastedTextMaterialRequest(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    subject_id: str
    text: str = Field(max_length=MAX_TEXT_LENGTH)


def pasted_sections(text: str, title: str):
    """Halaman dari teks tempelan, atau 422 dengan pesan untuk guru."""
    sections = split_pasted_text(text, title.strip() or "Materi")
    if not sections or not any(s.content.strip() for s in sections):
        raise HTTPException(
            status_code=422,
            detail="Teks materi masih kosong. Tempel isi materi dulu.",
        )
    if len(sections) > MAX_PAGES:
        raise HTTPException(
            status_code=422,
            detail=(
                f"Teks terbagi menjadi {len(sections)} halaman, maksimal "
                f"{MAX_PAGES}. Pecah menjadi beberapa materi."
            ),
        )
    return sections


@app.post("/teacher/materials/text/preview")
def preview_pasted_material(
    data: PastedTextPreviewRequest, auth=Depends(require_teacher)
):
    """Pembagian halaman sebelum disimpan. Tidak menyimpan apa pun."""
    sections = pasted_sections(data.text, data.title)
    return {"pages": [preview_of(section) for section in sections]}


@app.post("/teacher/materials/text")
def create_pasted_material(
    data: PastedTextMaterialRequest, auth=Depends(require_teacher)
):
    """Materi dari teks tempelan guru, tanpa file. Selalu draf. `file_url`
    kosong: tidak ada PDF di penyimpanan, dan kode yang membaca PDF
    memeriksanya dulu."""
    teacher_id = auth["user_id"]
    get_owned_subject(data.subject_id, teacher_id)
    title = data.title.strip()
    if not title:
        raise HTTPException(status_code=422, detail="Judul materi wajib diisi.")
    sections = pasted_sections(data.text, title)
    material = (
        supabase_admin.table("materials")
        .insert(
            {
                "title": title,
                "file_url": "",
                "teacher_id": teacher_id,
                "subject_id": data.subject_id,
                "is_published": False,
            }
        )
        .execute()
    ).data[0]
    try:
        saved = (
            supabase_admin.table("material_sections")
            .insert(
                [
                    section.as_row(material["id"], position)
                    for position, section in enumerate(sections, start=1)
                ]
            )
            .execute()
        ).data or []
    except Exception:
        logger.exception("Gagal menyimpan halaman materi teks")
        supabase_admin.table("materials").delete().eq("id", material["id"]).execute()
        raise HTTPException(
            status_code=500, detail="Halaman materi gagal disimpan. Coba lagi."
        )
    return {
        "material": material,
        "sections": [
            {"id": row["id"], "position": row["position"], "title": row["title"]}
            for row in sorted(saved, key=lambda row: row["position"])
        ],
    }


# ---- Kurikulum (Capaian Pembelajaran) ---------------------------------------
#
# Data CP Kurikulum Merdeka dari curriculum/cp/*.json (lihat curriculum.py).
# Hanya dibaca, tanpa database.


def curriculum_subject(mapel: str):
    subject = curriculum.SUBJECTS.get(mapel)
    if subject is None:
        raise HTTPException(status_code=404, detail="Mata pelajaran tidak ditemukan")
    return subject


@app.get("/curriculum/subjects")
def curriculum_subjects(auth=Depends(require_teacher)):
    return {"subjects": curriculum.subject_list()}


@app.get("/curriculum/cp")
def curriculum_cp_list(
    mapel: str,
    fase: Optional[Literal["A", "B", "C", "D", "E", "F"]] = None,
    kelas: Optional[int] = Query(None, ge=1, le=12),
    auth=Depends(require_teacher),
):
    """CP satu mata pelajaran, bisa disaring per fase atau kelas. Satu kelas
    bisa punya CP dari dua fase kalau dokumen resminya begitu."""
    subject = curriculum_subject(mapel)
    return {
        "mapel": subject.mapel,
        "nama": subject.nama,
        "sumber": subject.sumber,
        "cp": [cp.as_dict() for cp in curriculum.find_cps(mapel, fase, kelas)],
    }


@app.get("/curriculum/cp/{kode}")
def curriculum_cp_detail(kode: str, auth=Depends(require_teacher)):
    cp = curriculum.CP_BY_CODE.get(kode)
    if cp is None:
        raise HTTPException(status_code=404, detail="Capaian Pembelajaran tidak ditemukan")
    return {"cp": cp.as_dict(), "sumber": curriculum.SUBJECTS[cp.mapel].sumber}


@app.get("/curriculum/books")
def curriculum_books(
    mapel: str,
    kelas: int = Query(..., ge=1, le=12),
    auth=Depends(require_teacher),
):
    """Tautan buku teks resmi di SIBI. Server tidak mengunduh atau menyimpan
    bukunya; guru mengunduh PDF lalu mengunggahnya lewat Unggah materi."""
    subject = curriculum_subject(mapel)
    if kelas not in subject.summary()["kelas"]:
        raise HTTPException(
            status_code=404,
            detail=f"{subject.nama} belum punya Capaian Pembelajaran untuk kelas {kelas}",
        )
    return curriculum.book_links(mapel, kelas)


# ---- Unggah materi semua format ---------------------------------------------
#
# Satu endpoint untuk PDF, DOCX, PPTX, XLSX, CSV, TXT, MD, foto, dan audio.
# Endpoint hanya menyimpan file ke disk sementara dan membuat materi draf
# berstatus "processing", lalu langsung menjawab 202. Konversi berjalan di
# latar belakang, satu per satu (CONVERSION_SEMAPHORE) supaya memori Render
# gratis (512 MB) cukup. Status disimpan di kolom materials.conversion_*,
# jadi tidak hilang kalau proses backend lain yang ditanya, dan materi yang
# tertinggal "processing" saat backend menyala ulang ditandai gagal.
#
# Endpoint lama POST /teacher/materials/upload (PDF saja) tetap ada tanpa
# perubahan untuk APK yang sudah terpasang.

MATERIAL_FILES_BUCKET = "material-files"
UPLOAD_DIR = Path(tempfile.gettempdir()) / "aprevo-uploads"
UPLOAD_CHUNK_BYTES = 1024 * 1024
CONVERSION_SEMAPHORE = threading.Semaphore(1)
CONVERSION_RESTARTED_DETAIL = (
    "Server dimulai ulang saat file ini diproses. Hapus materi ini lalu unggah "
    "ulang filenya."
)
# Materi gagal dihapus lewat DELETE /teacher/materials/{id}; aplikasi
# menghapusnya sendiri setelah menampilkan pesan gagal di layar unggah.
CONVERSION_FAILED_DETAIL = "Server gagal memproses file ini. Coba unggah lagi."

STEP_WAITING = "Menunggu giliran diproses."
STEPS = {
    "pdf": "Membaca PDF dan memecahnya per halaman.",
    "docx": "Membaca dokumen Word.",
    "pptx": "Membaca slide PowerPoint.",
    "xlsx": "Membaca tabel Excel.",
    "csv": "Membaca tabel CSV.",
    "txt": "Membaca teks.",
    "md": "Membaca teks Markdown.",
    "image": "Membaca tulisan dan mendeskripsikan foto dengan AI.",
    "audio": "Membuat transkrip audio dengan AI. Bisa sampai beberapa menit.",
    "video": "Membuat transkrip suara video dengan AI. Bisa sampai beberapa menit.",
}

# Materi yang file aslinya bisa diputar siswa (GET /materials/{id}/audio).
PLAYABLE_SOURCES = ("audio", "video")


async def save_upload(file: UploadFile) -> tuple[Path, int]:
    """Menyimpan unggahan ke disk sedikit demi sedikit. Berhenti dan menolak
    begitu melewati batas, tanpa pernah memuat file utuh ke memori."""
    UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
    path = UPLOAD_DIR / f"{uuid4()}.upload"
    size = 0
    try:
        with open(path, "wb") as out:
            while chunk := await file.read(UPLOAD_CHUNK_BYTES):
                size += len(chunk)
                if size > MAX_UPLOAD_BYTES:
                    raise UnsupportedFile(
                        f"Ukuran file maksimal {MAX_UPLOAD_BYTES // MB} MB.", 413
                    )
                out.write(chunk)
    except BaseException:
        path.unlink(missing_ok=True)
        raise
    return path, size


def audio_duration_seconds(path: Path) -> int:
    try:
        info = mutagen.File(str(path))
    except Exception:
        info = None
    length = getattr(getattr(info, "info", None), "length", None)
    if not length:
        raise UnsupportedFile(
            "Durasi audio tidak bisa dibaca. Simpan ulang sebagai .mp3 atau .m4a "
            "lalu unggah lagi."
        )
    if length > MAX_AUDIO_SECONDS:
        minutes = round(length / 60)
        raise UnsupportedFile(
            f"Audio terlalu panjang ({minutes} menit). Maksimal "
            f"{MAX_AUDIO_SECONDS // 60} menit; potong menjadi beberapa file.",
            413,
        )
    return max(1, round(length))


def video_duration_seconds(path: Path, extension: str) -> int:
    length = video_duration(path, extension)
    if not length:
        raise UnsupportedFile(
            "Durasi video tidak bisa dibaca. Simpan ulang sebagai .mp4 lalu "
            "unggah lagi."
        )
    if length > MAX_VIDEO_SECONDS:
        minutes = round(length / 60)
        raise UnsupportedFile(
            f"Video terlalu panjang ({minutes} menit). Maksimal "
            f"{MAX_VIDEO_SECONDS // 60} menit; potong menjadi beberapa file.",
            413,
        )
    return max(1, round(length))


def media_duration_seconds(path: Path, detected) -> int | None:
    if detected.kind == "audio":
        return audio_duration_seconds(path)
    if detected.kind == "video":
        return video_duration_seconds(path, detected.extension)
    return None


def material_conversion(material) -> dict:
    """Status konversi materi. Materi lama (sebelum migrasi 008) selalu siap."""
    return {
        "material_id": material["id"],
        "source_type": material.get("source_type") or "pdf",
        "status": material.get("conversion_status") or "ready",
        "step": material.get("conversion_step"),
        "error": material.get("conversion_error"),
    }


def set_conversion(material_id, **changes):
    supabase_admin.table("materials").update(
        {f"conversion_{key}": value for key, value in changes.items()}
    ).eq("id", material_id).execute()


@app.post("/teacher/materials/files", status_code=202)
async def upload_material_file(
    background_tasks: BackgroundTasks,
    title: str = Form(...),
    subject_id: str = Form(...),
    file: UploadFile = File(...),
    auth=Depends(require_teacher),
):
    teacher_id = auth["user_id"]
    get_owned_subject(subject_id, teacher_id)
    title = title.strip()
    if not title:
        raise HTTPException(status_code=422, detail="Judul materi wajib diisi.")
    path = None
    try:
        path, size = await save_upload(file)
        detected = detect(path, file.filename or "")
        check_size(detected, size)
        duration = media_duration_seconds(path, detected)
        if detected.kind in ("image", "audio", "video"):
            require_gemini()
    except UnsupportedFile as error:
        if path is not None:
            path.unlink(missing_ok=True)
        raise HTTPException(status_code=error.status_code, detail=str(error)) from None
    except BaseException:
        if path is not None:
            path.unlink(missing_ok=True)
        raise
    try:
        material = (
            supabase_admin.table("materials")
            .insert(
                {
                    "title": title,
                    "file_url": "",
                    "teacher_id": teacher_id,
                    "subject_id": subject_id,
                    "is_published": False,
                    "source_type": detected.kind,
                    "conversion_status": "processing",
                    "conversion_step": STEP_WAITING,
                    "audio_duration_seconds": duration,
                }
            )
            .execute()
        ).data[0]
    except APIError as error:
        path.unlink(missing_ok=True)
        # Dicari di log Render dengan "UPLOAD_GAGAL".
        logger.error(
            "UPLOAD_GAGAL simpan materi %s: code=%s pesan=%s",
            detected.kind,
            error.code,
            error.message,
        )
        if is_missing_column(error):
            raise HTTPException(
                status_code=503,
                detail=(
                    "Server belum siap menerima unggahan: database belum "
                    "memuat migrasi 008_format_materi.sql. Hubungi pengelola "
                    "server."
                ),
            ) from None
        if "materials_source_type_check" in str(error.message or ""):
            raise HTTPException(
                status_code=503,
                detail=(
                    "Server belum siap menerima video: database belum memuat "
                    "migrasi 009_video_materi.sql. Hubungi pengelola server."
                ),
            ) from None
        raise HTTPException(
            status_code=500,
            detail=(
                f"Materi gagal disimpan di database (kode {error.code or '-'}). "
                "Coba lagi, atau hubungi pengelola server."
            ),
        ) from None
    background_tasks.add_task(run_conversion, material, detected, path, teacher_id)
    return {
        "material": {**material, "section_count": 0},
        "conversion": material_conversion(material),
    }


@app.get("/teacher/materials/{material_id}/conversion")
def get_material_conversion(material_id: str, auth=Depends(require_teacher)):
    """Dipantau aplikasi setiap beberapa detik selama status "processing"."""
    material = get_owned_material(material_id, auth["user_id"])
    info = material_conversion(material)
    info["section_count"] = section_counts([material_id]).get(material_id, 0)
    return info


def _source_path(teacher_id, material_id, detected):
    return f"{teacher_id}/{material_id}/source.{detected.extension}"


def _photo_material(path: Path, title: str) -> Converted:
    data = path.read_bytes()
    reading = read_photo(data)
    builder = PageBuilder(title)
    builder.new_page(reading.title or title)
    for line in reading.lines:
        if line.startswith("## "):
            builder.subheading(line[3:])
        elif line.startswith("- "):
            builder.item(line[2:])
        else:
            builder.paragraph(line)
    # Foto aslinya ikut disimpan sebagai gambar, dengan deskripsi dari Gemini
    # sebagai isian awal yang bisa diperbaiki guru.
    builder.image(data, "foto", reading.description or None)
    return builder.build()


def _audio_material(path: Path, title: str, content_type: str) -> Converted:
    transcript = transcribe_audio(path, content_type)
    builder = PageBuilder(title)
    builder.new_page("Transkrip")
    if transcript.strip() == "(tidak ada ucapan)":
        kind = "Video" if content_type.startswith("video/") else "Rekaman"
        builder.paragraph(f"{kind} ini tidak berisi ucapan.")
    else:
        for paragraph in re.split(r"\n\s*\n", transcript):
            builder.paragraph(" ".join(paragraph.split()))
    return builder.build()


def convert_upload(material, detected, path: Path, title: str) -> Converted:
    kind = detected.kind
    if kind == "docx":
        return convert_docx(path, title)
    if kind == "pptx":
        return convert_pptx(path, title)
    if kind == "xlsx":
        return convert_xlsx(path, title)
    if kind == "csv":
        return convert_csv(path, title)
    if kind in ("txt", "md"):
        return convert_text_file(path, title, markdown=kind == "md")
    if kind == "image":
        return _photo_material(path, title)
    if kind in PLAYABLE_SOURCES:
        return _audio_material(path, title, detected.content_type)
    raise ConversionError(f"Jenis file {kind} belum didukung.")


def store_converted(material_id, teacher_id, converted: Converted, uploaded_images):
    """Gambar ke bucket material-images dan baris material_images, lalu
    halaman ke material_sections. Path gambar dicatat di uploaded_images supaya
    bisa dibersihkan kalau ada yang gagal."""
    for image in converted.images:
        image_path = f"{teacher_id}/{material_id}/images/{image.key}.{image.extension}"
        supabase_admin.storage.from_("material-images").upload(
            path=image_path,
            file=image.data,
            file_options={"content-type": image.content_type, "upsert": "true"},
        )
        uploaded_images.append(image_path)
        supabase_admin.table("material_images").insert(
            {
                "material_id": material_id,
                "image_key": image.key,
                "page_number": image.page_number,
                "image_url": image_path,
                "description": image.description,
                "is_decorative": image.decorative,
                "audio_url": None,
            }
        ).execute()
    rows = [
        section.as_row(material_id, position)
        for position, section in enumerate(converted.sections, start=1)
    ]
    if rows:
        supabase_admin.table("material_sections").insert(rows).execute()


def convert_pdf_upload(material, path: Path, teacher_id, uploaded_images):
    """Sama seperti POST /teacher/materials/upload, tetapi di latar belakang."""
    data = path.read_bytes()
    try:
        sections = split_pdf_bytes(data)
    except Exception as error:
        raise ConversionError("PDF tidak dapat diproses.") from error
    store_converted(material["id"], teacher_id, Converted(sections=sections), [])
    with pymupdf.open(stream=data, filetype="pdf") as pdf:
        store_page_images(pdf, material["id"], teacher_id, set(), uploaded_images)
    # PDF asli disimpan terakhir: kalau langkah sebelumnya gagal, tidak ada PDF
    # yatim di Storage.
    file_path = f"{teacher_id}/{uuid4()}.pdf"
    supabase_admin.storage.from_("materials-pdf").upload(
        path=file_path,
        file=data,
        file_options={"content-type": "application/pdf", "upsert": "false"},
    )
    supabase_admin.table("materials").update({"file_url": file_path}).eq(
        "id", material["id"]
    ).execute()
    images = sum(section.image_count for section in sections)
    return len(sections), images, []


def conversion_summary(pages, images, notes):
    parts = [f"Selesai: {pages} halaman"]
    if images:
        parts.append(f"{images} gambar")
    text = ", ".join(parts) + "."
    return " ".join([text, *notes])


def conversion_failure(error) -> str:
    if isinstance(error, (ConversionError, UnsupportedFile)):
        return str(error)
    text = str(error).lower()
    if is_missing_bucket(error):
        return (
            "Penyimpanan file belum siap: bucket material-files belum ada di "
            "Supabase. Hubungi pengelola server."
        )
    if "mime type" in text or "invalid_mime_type" in text:
        return (
            "Penyimpanan Supabase menolak jenis file ini. Hubungi pengelola "
            "server untuk memeriksa bucket material-files."
        )
    if "exceeded the maximum allowed size" in text or "payload too large" in text:
        return "File melebihi batas ukuran penyimpanan Supabase. Hubungi pengelola server untuk memeriksa batas bucket material-files (migrasi 009)."
    if is_missing_column(error):
        return (
            "Database belum memuat migrasi 008_format_materi.sql. Hubungi "
            "pengelola server."
        )
    if "materials_source_type_check" in text:
        return (
            "Database belum memuat migrasi 009_video_materi.sql, jadi video "
            "belum bisa disimpan. Hubungi pengelola server."
        )
    if isinstance(error, GeminiKeyMissing):
        return GEMINI_KEY_MISSING_DETAIL
    if is_rate_limited(error):
        return "Batas pemakaian Gemini tercapai. Hapus materi ini lalu unggah lagi beberapa menit lagi."
    return CONVERSION_FAILED_DETAIL


def material_still_wanted(material) -> bool:
    """Kelas belum dihapus dan materinya masih ada."""
    if subject_is_deleted(material.get("subject_id")):
        return False
    return bool(
        (
            supabase_admin.table("materials")
            .select("id")
            .eq("id", material["id"])
            .execute()
        ).data
    )


def discard_partial(material_id, uploaded_images, source_path):
    try:
        remove_from_storage("material-images", uploaded_images)
        if source_path:
            remove_from_storage(MATERIAL_FILES_BUCKET, [source_path])
        delete_rows("material_images", "material_id", [material_id], ())
        delete_rows("material_sections", "material_id", [material_id], ())
    except Exception:
        logger.exception("Gagal membersihkan sisa konversi materi %s", material_id)


def run_conversion(material, detected, path: Path, teacher_id):
    """Dijalankan di latar belakang setelah endpoint unggah menjawab."""
    material_id = material["id"]
    uploaded_images: list[str] = []
    source_path = None
    try:
        with CONVERSION_SEMAPHORE:
            if not material_still_wanted(material):
                return
            set_conversion(material_id, step=STEPS[detected.kind])
            if detected.kind == "pdf":
                pages, images, notes = convert_pdf_upload(
                    material, path, teacher_id, uploaded_images
                )
            else:
                # File asli disimpan dulu (dibaca dari disk oleh klien
                # Storage), lalu diubah ke halaman.
                source_path = _source_path(teacher_id, material_id, detected)
                supabase_admin.storage.from_(MATERIAL_FILES_BUCKET).upload(
                    path=source_path,
                    file=str(path),
                    file_options={"content-type": detected.content_type, "upsert": "true"},
                )
                supabase_admin.table("materials").update(
                    {"source_path": source_path}
                ).eq("id", material_id).execute()
                converted = require_content(
                    convert_upload(material, detected, path, material["title"])
                )
                store_converted(material_id, teacher_id, converted, uploaded_images)
                pages, images, notes = (
                    len(converted.sections),
                    len(converted.images),
                    converted.notes,
                )
            if not material_still_wanted(material):
                # Kelas dihapus selama proses: hasilnya dibuang.
                discard_partial(material_id, uploaded_images, source_path)
                return
            set_conversion(
                material_id,
                status="ready",
                step=conversion_summary(pages, images, notes),
                error=None,
            )
    except Exception as error:
        if not isinstance(error, (ConversionError, UnsupportedFile)):
            # Dicari di log Render dengan "KONVERSI_GAGAL".
            logger.exception(
                "KONVERSI_GAGAL materi %s (%s): %s",
                material_id,
                detected.kind,
                " ".join(str(error).split())[:300],
            )
        discard_partial(material_id, uploaded_images, source_path)
        try:
            supabase_admin.table("materials").update(
                {
                    "conversion_status": "failed",
                    "conversion_step": None,
                    "conversion_error": conversion_failure(error),
                    "source_path": None,
                }
            ).eq("id", material_id).execute()
        except Exception:
            logger.exception("Status gagal materi %s tidak tersimpan", material_id)
    finally:
        path.unlink(missing_ok=True)


# ---- Materi dari kurikulum (AI) ------------------------------------------------
#
# Gemini menyusun materi baru dari satu CP (ai_materi.py). Memakai jalur
# konversi yang sama dengan unggah file: materi draf berstatus "processing",
# background job satu per satu, dan status dipantau lewat
# GET /teacher/materials/{id}/conversion.

CURRICULUM_STEP = "Menyusun materi dengan AI dari Capaian Pembelajaran. Bisa sampai satu menit."
MIGRATION_010_MISSING = (
    "Server belum siap membuat materi dari kurikulum: database belum memuat "
    "migrasi 010_bank_materi.sql. Hubungi pengelola server."
)


class CurriculumMaterialRequest(BaseModel):
    subject_id: str
    cp_kode: str
    panjang: Literal["singkat", "sedang", "lengkap"] = "sedang"
    topik: Optional[str] = Field(default=None, max_length=ai_materi.MAX_TOPIC_LENGTH)
    # Kosong: judul dari AI.
    judul: Optional[str] = Field(default=None, max_length=200)


def curriculum_placeholder_title(cp) -> str:
    return f"{cp.mapel_nama} Fase {cp.fase}: {cp.elemen}"


@app.post("/teacher/materials/curriculum", status_code=202)
def create_curriculum_material(
    data: CurriculumMaterialRequest,
    background_tasks: BackgroundTasks,
    auth=Depends(require_teacher),
):
    teacher_id = auth["user_id"]
    get_owned_subject(data.subject_id, teacher_id)
    cp = curriculum.CP_BY_CODE.get(data.cp_kode)
    if cp is None:
        raise HTTPException(status_code=404, detail="Capaian Pembelajaran tidak ditemukan")
    require_gemini()
    custom_title = " ".join((data.judul or "").split())
    try:
        material = (
            supabase_admin.table("materials")
            .insert(
                {
                    "title": custom_title or curriculum_placeholder_title(cp),
                    "file_url": "",
                    "teacher_id": teacher_id,
                    "subject_id": data.subject_id,
                    "is_published": False,
                    "source_type": "curriculum",
                    "conversion_status": "processing",
                    "conversion_step": STEP_WAITING,
                    "curriculum_cp_kode": cp.kode,
                    "ai_generated": True,
                }
            )
            .execute()
        ).data[0]
    except APIError as error:
        if is_missing_column(error) or "materials_source_type_check" in str(
            error.message or ""
        ):
            raise HTTPException(status_code=503, detail=MIGRATION_010_MISSING) from None
        raise
    background_tasks.add_task(
        run_curriculum_material,
        material,
        cp,
        data.panjang,
        data.topik or "",
        teacher_id,
        keep_title=bool(custom_title),
    )
    return {
        "material": {**material, "section_count": 0},
        "conversion": material_conversion(material),
    }


def run_curriculum_material(material, cp, length, topic, teacher_id, keep_title):
    material_id = material["id"]
    try:
        with CONVERSION_SEMAPHORE:
            if not material_still_wanted(material):
                return
            set_conversion(material_id, step=CURRICULUM_STEP)
            title, converted = ai_materi.generate_material(cp, length, topic)
            if not material_still_wanted(material):
                return
            store_converted(material_id, teacher_id, converted, [])
            changes = {
                "conversion_status": "ready",
                "conversion_step": conversion_summary(len(converted.sections), 0, []),
                "conversion_error": None,
            }
            if not keep_title:
                changes["title"] = title[:200]
            supabase_admin.table("materials").update(changes).eq(
                "id", material_id
            ).execute()
    except Exception as error:
        if not isinstance(error, ConversionError):
            logger.exception(
                "KONVERSI_GAGAL materi kurikulum %s (%s): %s",
                material_id,
                cp.kode,
                " ".join(str(error).split())[:300],
            )
        discard_partial(material_id, [], None)
        try:
            set_conversion(material_id, status="failed", step=None, error=conversion_failure(error))
        except Exception:
            logger.exception("Status gagal materi %s tidak tersimpan", material_id)


def mark_interrupted_conversions():
    """File sementara hilang saat backend menyala ulang, jadi konversi yang
    tertinggal "processing" tidak bisa dilanjutkan."""
    try:
        supabase_admin.table("materials").update(
            {
                "conversion_status": "failed",
                "conversion_step": None,
                "conversion_error": CONVERSION_RESTARTED_DETAIL,
            }
        ).eq("conversion_status", "processing").execute()
    except Exception:
        # Migrasi 008 belum dijalankan, atau Supabase belum bisa dihubungi.
        logger.warning("Status konversi lama tidak bisa diperiksa saat start")


@app.delete("/teacher/materials/{material_id}")
def delete_draft_material(material_id: str, auth=Depends(require_teacher)):
    """Menghapus materi draf (termasuk yang gagal diproses) beserta halaman,
    gambar, kuis, soal, jawaban siswa, dan berkasnya di Storage. Hanya guru
    pemilik kelas. Materi yang sudah terbit atau masih diproses ditolak."""
    teacher_id = auth["user_id"]
    material = get_owned_material(material_id, teacher_id)
    if material.get("subject_id"):
        # Pemilik materi juga harus pemilik kelasnya.
        get_owned_subject(material["subject_id"], teacher_id)
    status = material.get("conversion_status") or "ready"
    if material.get("is_published") and status != "failed":
        raise HTTPException(
            status_code=409,
            detail=(
                "Materi yang sudah terbit tidak bisa dihapus. Hanya materi draf "
                "yang bisa dihapus."
            ),
        )
    if status == "processing":
        raise HTTPException(
            status_code=409,
            detail="Materi masih diproses. Tunggu sampai selesai, lalu hapus.",
        )
    try:
        purge_materials([material])
    except Exception as error:
        logger.exception("Gagal menghapus materi %s", material_id)
        raise HTTPException(
            status_code=500, detail="Materi belum terhapus sepenuhnya. Coba lagi"
        ) from error
    return {
        "message": "Materi dihapus",
        "material_id": material_id,
        "title": material.get("title"),
    }


class SectionTextUpdate(BaseModel):
    title: Optional[str] = Field(default=None, max_length=200)
    content: Optional[str] = Field(default=None, max_length=MAX_TEXT_LENGTH)


def marker_lines(content: str) -> list[str]:
    return [
        line.strip()
        for line in content.split("\n")
        if IMAGE_MARKER_RE.match(line.strip()) or TABLE_MARKER_RE.match(line.strip())
    ]


@app.patch("/teacher/materials/{material_id}/sections/{section_id}")
def update_section_text(
    material_id: str,
    section_id: str,
    data: SectionTextUpdate,
    auth=Depends(require_teacher),
):
    """Guru memperbaiki judul dan teks satu halaman (hasil foto, transkrip,
    atau format lain). Penanda gambar dan tabel harus tetap ada dan urut sama;
    isinya diedit di menu masing-masing."""
    get_owned_material(material_id, auth["user_id"])
    section = (
        (
            supabase_admin.table("material_sections")
            .select("id, material_id, title, content")
            .eq("id", section_id)
            .eq("material_id", material_id)
            .execute()
        ).data
        or [None]
    )[0]
    if section is None:
        raise HTTPException(status_code=404, detail="Halaman tidak ditemukan")
    changes = {}
    if data.title is not None:
        changes["title"] = " ".join(data.title.split())
    if data.content is not None:
        lines = [line.rstrip() for line in data.content.replace("\r", "").split("\n")]
        content = normalize_content("\n".join(line for line in lines if line.strip()))
        if marker_lines(content) != marker_lines(section.get("content") or ""):
            raise HTTPException(
                status_code=422,
                detail=(
                    "Gambar dan tabel di halaman ini tidak boleh dihapus atau "
                    "dipindah dari editor teks. Kembalikan barisnya, lalu simpan lagi."
                ),
            )
        changes["content"] = content
    if not changes:
        raise HTTPException(status_code=400, detail="Tidak ada perubahan")
    updated = (
        supabase_admin.table("material_sections")
        .update(changes)
        .eq("id", section_id)
        .execute()
    ).data[0]
    return {
        "section": {
            "id": updated["id"],
            "title": updated["title"],
            "content": updated["content"],
        }
    }


AUDIO_URL_SECONDS = 3600


@app.get("/materials/{material_id}/audio")
def get_material_audio(material_id: str, auth=Depends(get_current_profile)):
    """Alamat sementara (1 jam) untuk memutar file asli materi audio atau
    video. Video diputar dengan pemutar yang sama (tombol Putar/Jeda/Mundur/
    Maju), jadi namanya tetap /audio supaya APK lama ikut bisa memutarnya."""
    material = get_readable_material(material_id, auth)
    source_type = material.get("source_type")
    if source_type not in PLAYABLE_SOURCES or not material.get("source_path"):
        raise HTTPException(status_code=404, detail="Materi ini tidak punya audio")
    signed = supabase_admin.storage.from_(MATERIAL_FILES_BUCKET).create_signed_url(
        material["source_path"], AUDIO_URL_SECONDS
    )
    url = signed.get("signedURL") or signed.get("signedUrl")
    if not url:
        raise HTTPException(status_code=502, detail="Audio belum bisa diputar. Coba lagi")
    return {
        "url": url,
        "expires_in": AUDIO_URL_SECONDS,
        "duration_seconds": material.get("audio_duration_seconds"),
        "media_type": source_type,
    }


ACCESS_CODE_LETTERS = string.ascii_uppercase
ACCESS_CODE_RE = re.compile(r"^[A-Z]{6}$")


def generate_access_code():
    return "".join(secrets.choice(ACCESS_CODE_LETTERS) for _ in range(6))


def normalize_access_code(code: str) -> str:
    """Huruf kecil, spasi, dan strip dari input siswa diabaikan."""
    return re.sub(r"[\s-]", "", code).upper()


class SubjectCreateRequest(BaseModel):
    name: str = Field(min_length=1, max_length=120)


class PronunciationRequest(BaseModel):
    term: str = Field(min_length=2, max_length=12)
    reading: str = Field(min_length=1, max_length=60)


class ChooseRoleRequest(BaseModel):
    role: Literal["teacher", "student"]


class JoinSubjectRequest(BaseModel):
    code: str


class MaterialUpdateRequest(BaseModel):
    title: Optional[str] = Field(default=None, min_length=1)
    is_published: Optional[bool] = None


class QuizScheduleRequest(BaseModel):
    available_from: datetime
    deadline_at: datetime


class QuizCreateRequest(QuizScheduleRequest):
    kind: Literal["pre", "post"]
    title: Optional[str] = None
    attempt_limit: Optional[int] = Field(default=None, ge=1)


class GenerateQuizRequest(BaseModel):
    total_questions: int = Field(ge=1, le=30)
    quiz_type: Literal["multiple_choice", "true_false", "text", "ordering"]


class GenerateQuestionsRequest(GenerateQuizRequest):
    test_kind: Literal["pre", "post"]


def validate_schedule(data: QuizScheduleRequest):
    for value in (data.available_from, data.deadline_at):
        if value.tzinfo is None:
            raise HTTPException(
                status_code=400, detail="Waktu harus menyertakan zona waktu"
            )
    if data.deadline_at <= data.available_from:
        raise HTTPException(
            status_code=400, detail="Waktu tutup harus setelah waktu buka"
        )


def quizzes_by_material(material_ids):
    if not material_ids:
        return {}
    quizzes_response = (
        supabase_admin.table("quizzes")
        .select(
            "id, title, material_id, kind, attempt_limit, available_from, deadline_at"
        )
        .in_("material_id", material_ids)
        .is_("deleted_at", "null")
        .execute()
    )
    grouped = {material_id: [] for material_id in material_ids}
    for quiz in quizzes_response.data or []:
        grouped[quiz["material_id"]].append(quiz)
    for quizzes in grouped.values():
        quizzes.sort(key=lambda quiz: {"pre": 0, "post": 1}.get(quiz["kind"], 2))
    return grouped


def section_counts(material_ids):
    if not material_ids:
        return {}
    sections_response = (
        supabase_admin.table("material_sections")
        .select("material_id")
        .in_("material_id", material_ids)
        .execute()
    )
    counts = {material_id: 0 for material_id in material_ids}
    for row in sections_response.data or []:
        counts[row["material_id"]] += 1
    return counts


@app.post("/me/role")
def choose_role(data: ChooseRoleRequest, auth=Depends(get_current_user)):
    """Peran akun Google yang baru pertama kali masuk. Hanya tersimpan sekali: kalau
    baris akun sudah ada, peran lamanya yang dikembalikan."""
    user = auth["user"]
    user_id = str(user.id)
    profile = read_profile(user_id)
    if profile is None:
        metadata = user.user_metadata or {}
        name = str(metadata.get("name") or metadata.get("full_name") or "").strip()
        try:
            supabase_admin.table("users").insert(
                {
                    "id": user_id,
                    "name": name or (user.email or "").split("@")[0] or "Pengguna",
                    "role": data.role,
                }
            ).execute()
        except APIError as error:
            # 23505: permintaan lain baru saja menyimpan peran akun ini.
            if error.code != "23505":
                raise
        profile = read_profile(user_id)
    return {"name": profile["name"], "role": profile["role"]}


@app.post("/teacher/subjects")
def create_subject(data: SubjectCreateRequest, auth=Depends(require_teacher)):
    name = data.name.strip()
    if not name:
        raise HTTPException(status_code=400, detail="Nama kelas wajib diisi")
    for _ in range(5):
        try:
            response = (
                supabase_admin.table("subjects")
                .insert(
                    {
                        "name": name,
                        "access_code": generate_access_code(),
                        "teacher_id": auth["user_id"],
                    }
                )
                .execute()
            )
            return {"message": "Kelas berhasil dibuat", "subject": response.data[0]}
        except APIError as error:
            # 23505: kode akses sudah dipakai, coba kode lain.
            if error.code != "23505":
                raise
    raise HTTPException(status_code=500, detail="Gagal membuat kode akses unik")


# ---- Pelafalan singkatan per kelas --------------------------------------------------
#
# Daftar bawaan ada di aplikasi (lib/services/pronunciation.dart). Tabel
# subject_pronunciations (migrasi 012_pelafalan.sql) menyimpan tambahan atau
# perubahan dari guru per kelas. Pelafalan ikut di daftar kelas guru dan siswa
# supaya aplikasi bisa memakainya di semua label TalkBack.

PRONUNCIATION_TERM = re.compile(r"^[A-Z][A-Za-z0-9]{1,11}$")
PRONUNCIATION_READING = re.compile(r"^[A-Za-z' -]+$")
PRONUNCIATION_MIGRATION_DETAIL = (
    "Pelafalan singkatan belum aktif di server. Jalankan migrasi "
    "012_pelafalan.sql di Supabase."
)


def pronunciation_missing_table(error) -> bool:
    code = str(getattr(error, "code", "") or "")
    text = str(getattr(error, "message", "") or error).lower()
    return code in ("42P01", "PGRST205") or (
        "subject_pronunciations" in text
        and ("does not exist" in text or "schema cache" in text)
    )


def pronunciations_by_subject(subject_ids) -> dict:
    """{subject_id: [{term, reading}]}, urut menurut singkatan. Kalau migrasi
    012 belum dijalankan, semua kelas tanpa pelafalan (daftar kelas tetap
    jalan)."""
    result = {subject_id: [] for subject_id in subject_ids}
    if not subject_ids:
        return result
    try:
        rows = (
            supabase_admin.table("subject_pronunciations")
            .select("subject_id, term, reading")
            .in_("subject_id", list(subject_ids))
            .execute()
        ).data or []
    except APIError as error:
        if pronunciation_missing_table(error):
            return result
        raise
    for row in sorted(rows, key=lambda row: row["term"]):
        result.setdefault(row["subject_id"], []).append(
            {"term": row["term"], "reading": row["reading"]}
        )
    return result


def pronunciation_query(run):
    try:
        return run()
    except APIError as error:
        if pronunciation_missing_table(error):
            raise HTTPException(
                status_code=503, detail=PRONUNCIATION_MIGRATION_DETAIL
            ) from None
        raise


def clean_pronunciation(data: PronunciationRequest):
    """Singkatan dan cara baca yang sudah diperiksa, atau 422 dengan pesan
    bahasa Indonesia."""
    term = data.term.strip()
    reading = " ".join(data.reading.split())
    if not PRONUNCIATION_TERM.match(term) or sum(c.isupper() for c in term) < 2:
        raise HTTPException(
            status_code=422,
            detail=(
                "Singkatan harus 2 sampai 12 huruf atau angka, diawali huruf "
                "besar, dan punya paling sedikit dua huruf besar. Contoh: TIK "
                "atau PPKn."
            ),
        )
    if not reading or len(reading) > 60 or not PRONUNCIATION_READING.match(reading):
        raise HTTPException(
            status_code=422,
            detail="Cara baca hanya boleh berisi huruf, spasi, dan strip. Contoh: te i ka.",
        )
    return term, reading


@app.get("/teacher/subjects/{subject_id}/pronunciations")
def list_subject_pronunciations(subject_id: str, auth=Depends(require_teacher)):
    get_owned_subject(subject_id, auth["user_id"])
    rows = pronunciation_query(
        lambda: (
            supabase_admin.table("subject_pronunciations")
            .select("term, reading")
            .eq("subject_id", subject_id)
            .execute()
        ).data
        or []
    )
    return {
        "pronunciations": sorted(
            ({"term": r["term"], "reading": r["reading"]} for r in rows),
            key=lambda row: row["term"],
        )
    }


@app.put("/teacher/subjects/{subject_id}/pronunciations")
def save_subject_pronunciation(
    subject_id: str, data: PronunciationRequest, auth=Depends(require_teacher)
):
    """Menambah atau mengubah satu pelafalan (kunci: singkatan)."""
    get_owned_subject(subject_id, auth["user_id"])
    term, reading = clean_pronunciation(data)
    pronunciation_query(
        lambda: supabase_admin.table("subject_pronunciations")
        .upsert(
            {
                "subject_id": subject_id,
                "term": term,
                "reading": reading,
                "updated_by": auth["user_id"],
                "updated_at": datetime.now(timezone.utc).isoformat(),
            },
            on_conflict="subject_id,term",
        )
        .execute()
    )
    return {
        "message": "Pelafalan disimpan",
        "pronunciation": {"term": term, "reading": reading},
    }


@app.delete("/teacher/subjects/{subject_id}/pronunciations/{term}")
def delete_subject_pronunciation(
    subject_id: str, term: str, auth=Depends(require_teacher)
):
    get_owned_subject(subject_id, auth["user_id"])
    deleted = pronunciation_query(
        lambda: (
            supabase_admin.table("subject_pronunciations")
            .delete()
            .eq("subject_id", subject_id)
            .eq("term", term)
            .execute()
        ).data
        or []
    )
    if not deleted:
        raise HTTPException(status_code=404, detail="Pelafalan tidak ditemukan")
    return {"message": "Pelafalan dihapus", "term": term}


@app.get("/teacher/subjects")
def list_teacher_subjects(auth=Depends(require_teacher)):
    subjects_response = (
        supabase_admin.table("subjects")
        .select("id, name, access_code, created_at")
        .eq("teacher_id", auth["user_id"])
        .is_("deleted_at", "null")
        .order("created_at")
        .execute()
    )
    subjects = subjects_response.data or []
    subject_ids = [subject["id"] for subject in subjects]
    student_counts = {subject_id: 0 for subject_id in subject_ids}
    material_counts = {subject_id: 0 for subject_id in subject_ids}
    if subject_ids:
        members_response = (
            supabase_admin.table("subject_students")
            .select("subject_id")
            .in_("subject_id", subject_ids)
            .execute()
        )
        for row in members_response.data or []:
            student_counts[row["subject_id"]] += 1
        materials_response = (
            supabase_admin.table("materials")
            .select("subject_id")
            .in_("subject_id", subject_ids)
            .execute()
        )
        for row in materials_response.data or []:
            material_counts[row["subject_id"]] += 1
    deleted = (
        supabase_admin.table("subjects")
        .select("id, name")
        .eq("teacher_id", auth["user_id"])
        .not_.is_("deleted_at", "null")
        .execute()
    ).data or []
    leftovers = subjects_with_leftovers([row["id"] for row in deleted])
    pronunciations = pronunciations_by_subject(subject_ids)
    return {
        "subjects": [
            {
                **subject,
                "student_count": student_counts[subject["id"]],
                "material_count": material_counts[subject["id"]],
                "pronunciations": pronunciations[subject["id"]],
            }
            for subject in subjects
        ],
        # Penghapusan yang berhenti di tengah, untuk dilanjutkan guru.
        "unfinished_deletions": [row for row in deleted if row["id"] in leftovers],
    }


@app.get("/teacher/subjects/{subject_id}/materials")
def list_teacher_subject_materials(subject_id: str, auth=Depends(require_teacher)):
    subject = get_owned_subject(subject_id, auth["user_id"])
    materials_response = (
        supabase_admin.table("materials")
        # "*" supaya kolom migrasi 008 terbaca kalau sudah ada.
        .select("*")
        .eq("subject_id", subject_id)
        .order("created_at")
        .execute()
    )
    materials = materials_response.data or []
    material_ids = [material["id"] for material in materials]
    quizzes = quizzes_by_material(material_ids)
    counts = section_counts(material_ids)
    return {
        "subject": subject,
        "materials": [
            {
                **{
                    key: material.get(key)
                    for key in ("id", "title", "is_published", "created_at")
                },
                "source_type": material.get("source_type") or "pdf",
                # Kolom migrasi 010. Materi dari AI ditandai di editor guru.
                "ai_generated": bool(material.get("ai_generated")),
                "curriculum_cp_kode": material.get("curriculum_cp_kode"),
                "conversion": material_conversion(material),
                "section_count": counts.get(material["id"], 0),
                "hidden_image_count": (
                    hidden_image_count(material["id"]) if material["is_published"] else 0
                ),
                "quizzes": [
                    {**quiz, "status": quiz_status(quiz)}
                    for quiz in quizzes.get(material["id"], [])
                ],
            }
            for material in materials
        ],
    }


@app.patch("/teacher/materials/{material_id}")
def update_material(
    material_id: str, data: MaterialUpdateRequest, auth=Depends(require_teacher)
):
    material = get_owned_material(material_id, auth["user_id"])
    changes = data.model_dump(exclude_none=True)
    if not changes:
        raise HTTPException(status_code=400, detail="Tidak ada perubahan")
    if changes.get("is_published"):
        status = material.get("conversion_status") or "ready"
        if status != "ready":
            raise HTTPException(
                status_code=409,
                detail=(
                    "Materi belum bisa diterbitkan: file masih diproses."
                    if status == "processing"
                    else "Materi belum bisa diterbitkan: file gagal diproses. "
                    "Hapus materi ini lalu unggah ulang."
                ),
            )
        pages = undescribed_image_pages(material_id)
        if pages:
            known = sorted({page for page in pages if page})
            where = f" (halaman {', '.join(map(str, known))})" if known else ""
            raise HTTPException(
                status_code=409,
                detail=(
                    f"Materi belum bisa diterbitkan: {len(pages)} gambar{where} "
                    "belum punya deskripsi atau tanda dekoratif. Lengkapi di "
                    "menu Gambar dan deskripsi"
                ),
            )
    response = (
        supabase_admin.table("materials")
        .update(changes)
        .eq("id", material_id)
        .execute()
    )
    return {"message": "Materi berhasil diperbarui", "material": response.data[0]}


@app.post("/teacher/materials/{material_id}/quizzes")
def create_quiz(
    material_id: str, data: QuizCreateRequest, auth=Depends(require_teacher)
):
    get_owned_material(material_id, auth["user_id"])
    validate_schedule(data)
    title = (data.title or "").strip() or (
        "Pre-test" if data.kind == "pre" else "Post-test"
    )
    try:
        response = (
            supabase_admin.table("quizzes")
            .insert(
                {
                    "title": title,
                    "material_id": material_id,
                    "teacher_id": auth["user_id"],
                    "kind": data.kind,
                    "attempt_limit": data.attempt_limit,
                    "available_from": data.available_from.isoformat(),
                    "deadline_at": data.deadline_at.isoformat(),
                }
            )
            .execute()
        )
    except APIError as error:
        if error.code == "23505":
            raise HTTPException(
                status_code=409,
                detail=f"Materi ini sudah punya {title.lower()}",
            )
        raise
    return {"message": "Kuis berhasil dibuat", "quiz": response.data[0]}


GEMINI_KEY_MISSING_DETAIL = (
    "Fitur AI belum aktif karena GEMINI_API_KEY belum diatur di backend/.env. "
    "Hubungi pengelola server."
)


def require_gemini():
    """Endpoint AI menolak dengan 503 kalau kunci Gemini belum diatur."""
    try:
        gemini_client()
    except GeminiKeyMissing as error:
        raise HTTPException(status_code=503, detail=GEMINI_KEY_MISSING_DETAIL) from error


def material_plain_text(material_id):
    """Teks seluruh halaman materi hasil konversi, untuk AI soal."""
    sections_result = (
        supabase_admin.table("material_sections")
        .select("position, content")
        .eq("material_id", material_id)
        .order("position")
        .execute()
    )
    return "\n\n".join(
        plain_text(section.get("content") or "") for section in sections_result.data or []
    ).strip()


@app.post("/teacher/materials/{material_id}/generate-quiz")
def generate_material_quiz(
    material_id: str, data: GenerateQuizRequest, auth=Depends(require_teacher)
):
    get_owned_material(material_id, auth["user_id"])
    require_gemini()
    materi = material_plain_text(material_id)
    if not materi:
        raise HTTPException(
            status_code=422, detail="Materi belum memiliki teks yang dapat digunakan."
        )
    try:
        result = generate_quiz(
            materi=materi,
            total_questions=data.total_questions,
            quiz_type=data.quiz_type,
        )
    except ValueError as error:
        raise HTTPException(status_code=422, detail=str(error)) from error
    except Exception as error:
        logger.exception("Gagal menghasilkan kuis dengan Gemini")
        raise HTTPException(
            status_code=502, detail="Gagal menghasilkan kuis. Silakan coba lagi."
        ) from error
    return {
        "material_id": material_id,
        "total_questions": len(result.questions),
        "quiz_type": data.quiz_type,
        "questions": [question.model_dump() for question in result.questions],
    }


# Format yang disimpan apa adanya. Format lain (JPEG 2000, JBIG2, TIFF, dll.)
# diubah ke PNG supaya bisa dibuka Pillow dan dikirim ke Gemini.
IMAGE_MIME_TYPES = {
    "png": "image/png",
    "jpg": "image/jpeg",
    "jpeg": "image/jpeg",
    "jpe": "image/jpeg",
    "jfif": "image/jpeg",
    "webp": "image/webp",
    "gif": "image/gif",
    "bmp": "image/bmp",
}
IMAGE_PREVIEW_SECONDS = 60 * 60


def image_file(pdf, xref):
    """Berkas gambar dari PDF: (bytes, ekstensi, content type)."""
    extracted = pdf.extract_image(xref)
    extension = (extracted.get("ext") or "").lower().lstrip(".")
    if extension in IMAGE_MIME_TYPES:
        return extracted["image"], extension, IMAGE_MIME_TYPES[extension]
    pixmap = pymupdf.Pixmap(pdf, xref)
    if pixmap.colorspace is not None and pixmap.colorspace.n > 3:
        pixmap = pymupdf.Pixmap(pymupdf.csRGB, pixmap)
    return pixmap.tobytes("png"), "png", "image/png"


def store_page_images(
    pdf, material_id, teacher_id, known_keys, uploaded_paths, stopped=None
):
    """Menyimpan gambar PDF yang belum punya baris di material_images.

    Gambar baru belum punya deskripsi. Ikon kecil dan latar penuh langsung
    ditandai dekoratif sehingga tidak perlu dideskripsikan.
    """
    for page_number, page in enumerate(pdf, start=1):
        for image in page_images(page, page_number):
            if image.key in known_keys:
                continue
            if stopped is not None and stopped():
                raise AiJobCancelled
            known_keys.add(image.key)
            data, extension, content_type = image_file(pdf, image.xref)
            image_path = (
                f"{teacher_id}/{material_id}/images/"
                f"page-{page_number}-{image.key}.{extension}"
            )
            supabase_admin.storage.from_("material-images").upload(
                path=image_path,
                file=data,
                file_options={"content-type": content_type, "upsert": "true"},
            )
            uploaded_paths.append(image_path)
            supabase_admin.table("material_images").insert(
                {
                    "material_id": material_id,
                    "image_key": image.key,
                    "page_number": page_number,
                    "image_url": image_path,
                    "description": None,
                    "is_decorative": image.decorative,
                    "audio_url": None,
                }
            ).execute()


def material_image_rows(material_id):
    response = (
        supabase_admin.table("material_images")
        .select("id, image_key, page_number, image_url, description, is_decorative")
        .eq("material_id", material_id)
        .execute()
    )
    rows = [row for row in (response.data or []) if row.get("image_key")]
    return sorted(rows, key=lambda row: (row.get("page_number") or 0, row["image_key"]))


def needs_description(row):
    return not row.get("is_decorative") and not (row.get("description") or "").strip()


def public_image(row):
    return {
        "id": row["id"],
        "image_key": row["image_key"],
        "page_number": row.get("page_number"),
        "description": row.get("description"),
        "is_decorative": bool(row.get("is_decorative")),
        "needs_description": needs_description(row),
    }


def material_content_image_keys(material_id):
    """Kunci gambar yang dirujuk isi halaman materi."""
    response = (
        supabase_admin.table("material_sections")
        .select("content")
        .eq("material_id", material_id)
        .execute()
    )
    keys = []
    for section in response.data or []:
        for key in image_keys(section.get("content") or ""):
            if key not in keys:
                keys.append(key)
    return keys


def ordered_image_rows(material_id):
    """Gambar materi menurut urutan baca: urutan penanda di isi halaman,
    lalu gambar yang tidak dirujuk menurut halamannya."""
    order = {key: i for i, key in enumerate(material_content_image_keys(material_id))}
    return sorted(
        material_image_rows(material_id),
        key=lambda row: (order.get(row["image_key"], len(order)), row.get("page_number") or 0),
    )


def undescribed_image_pages(material_id):
    """Halaman yang masih punya gambar tanpa deskripsi dan bukan dekoratif.
    Semua baris gambar dihitung, sama dengan daftar yang dilihat guru. Gambar
    di isi halaman yang belum punya baris sama sekali juga dihitung."""
    rows = material_image_rows(material_id)
    pages = [row.get("page_number") for row in rows if needs_description(row)]
    known = {row["image_key"] for row in rows}
    pages += [None for key in material_content_image_keys(material_id) if key not in known]
    return pages


def hidden_image_count(material_id):
    """Gambar di isi halaman yang disembunyikan dari siswa karena belum punya
    deskripsi. Terjadi di materi yang terbit sebelum syarat terbit berlaku."""
    rows = {row["image_key"]: row for row in material_image_rows(material_id)}
    return sum(
        1
        for key in material_content_image_keys(material_id)
        if key not in rows or needs_description(rows[key])
    )


# Jeda antar panggilan Gemini. Versi gratis membatasi jumlah permintaan per
# menit, jadi gambar dideskripsikan satu per satu dengan jeda.
GEMINI_DELAY_SECONDS = float(os.getenv("GEMINI_DELAY_SECONDS") or "4")
# Jeda tambahan setelah Gemini menjawab "batas pemakaian tercapai".
GEMINI_RATE_LIMIT_PAUSE_SECONDS = float(
    os.getenv("GEMINI_RATE_LIMIT_PAUSE_SECONDS") or "30"
)


@dataclass
class DescribeJob:
    """Progres pembuatan deskripsi gambar satu materi.

    Disimpan di memori proses backend. Kalau backend dimulai ulang, progresnya
    hilang, tetapi deskripsi yang sudah dibuat tetap tersimpan di database
    dan gambar sisanya bisa diproses lagi.
    """

    total: int = 0
    done: int = 0
    running: bool = True
    error: Optional[str] = None
    # image_id -> pesan kegagalan, untuk dicoba ulang satu per satu.
    failed: dict = field(default_factory=dict)
    subject_id: Optional[str] = None
    cancelled: bool = False


DESCRIBE_JOBS: dict[str, DescribeJob] = {}
DESCRIBE_JOBS_LOCK = threading.Lock()


class AiJobCancelled(Exception):
    """Kelasnya dihapus selama proses AI berjalan. Hasilnya dibuang."""


def job_stopped(job) -> bool:
    """`deleted_at` ikut diperiksa untuk proses yang terdaftar tepat setelah
    `cancel_ai_jobs` berjalan, atau yang berjalan di proses backend lain."""
    return job.cancelled or (
        job.subject_id is not None and subject_is_deleted(job.subject_id)
    )


def is_rate_limited(error: Exception) -> bool:
    text = str(error)
    return "429" in text or "RESOURCE_EXHAUSTED" in text or "quota" in text.lower()


def describe_failure_message(error: Exception) -> str:
    if isinstance(error, GeminiKeyMissing):
        return GEMINI_KEY_MISSING_DETAIL
    if is_rate_limited(error):
        return "Batas pemakaian Gemini tercapai. Coba lagi beberapa menit lagi"
    return "AI gagal mendeskripsikan gambar ini. Coba lagi"


def describe_one(row, stopped=None):
    """Mendeskripsikan satu gambar dan menyimpannya. Melempar error asli
    kalau gagal, supaya pemanggil bisa menilai jenis kegagalannya.

    Panggilan Gemini yang sudah berjalan tidak bisa diputus, jadi `stopped`
    diperiksa setelahnya, dan hasilnya dibuang kalau kelasnya sudah dihapus."""
    image_bytes = supabase_admin.storage.from_("material-images").download(
        row["image_url"]
    )
    description = describe_image(image_bytes).strip()
    if not description:
        raise ValueError("Deskripsi kosong")
    if stopped is not None and stopped():
        raise AiJobCancelled
    # Hanya mengisi yang masih kosong: kalau guru menulis deskripsi selama
    # Gemini bekerja, tulisan guru yang dipertahankan.
    response = (
        supabase_admin.table("material_images")
        .update({"description": description})
        .eq("id", row["id"])
        .is_("description", "null")
        .execute()
    )
    if response.data:
        return response.data[0]
    return fresh_image_row(row["id"]) or {**row, "description": description}


def fresh_image_row(image_id):
    """Keadaan terbaru satu gambar, karena guru bisa mengubahnya selama
    proses deskripsi berjalan."""
    response = (
        supabase_admin.table("material_images")
        .select("id, image_key, page_number, image_url, description, is_decorative")
        .eq("id", image_id)
        .execute()
    )
    return (response.data or [None])[0]


def prepare_image_rows(material, teacher_id, stopped=None):
    """Materi lama yang gambarnya belum tersimpan diproses dari PDF-nya. Kalau
    kelasnya dihapus di tengah proses, berkas yang baru disimpan ikut dihapus,
    karena penghapusan kelas tidak tahu soal berkas itu."""
    material_id = material["id"]
    known_keys = {row["image_key"] for row in material_image_rows(material_id)}
    missing = set(material_content_image_keys(material_id)) - known_keys
    if missing and material.get("file_url"):
        pdf_bytes = supabase_admin.storage.from_("materials-pdf").download(
            material["file_url"]
        )
        uploaded = []
        try:
            with pymupdf.open(stream=pdf_bytes, filetype="pdf") as pdf:
                store_page_images(
                    pdf, material_id, teacher_id, known_keys, uploaded, stopped
                )
            if stopped is not None and stopped():
                raise AiJobCancelled
        except Exception:
            if stopped is None or not stopped():
                raise
            remove_from_storage("material-images", uploaded)
            delete_rows("material_images", "image_url", uploaded, ())
            raise AiJobCancelled from None


def run_describe_job(job: DescribeJob, material, teacher_id):
    """Dijalankan di latar belakang setelah endpoint menjawab."""
    stopped = lambda: job_stopped(job)
    try:
        if stopped():
            return
        prepare_image_rows(material, teacher_id, stopped)
        rows = [
            row for row in ordered_image_rows(material["id"]) if needs_description(row)
        ]
        job.total = len(rows)
        called = False
        for row in rows:
            # Guru mungkin sudah menulis deskripsi atau menandai dekoratif
            # sejak proses dimulai; gambar itu tidak perlu Gemini lagi.
            current = fresh_image_row(row["id"])
            if current is None or not needs_description(current):
                job.done += 1
                continue
            if called:
                time.sleep(GEMINI_DELAY_SECONDS)
            called = True
            if stopped():
                return
            try:
                describe_one(current, stopped)
                job.done += 1
            except AiJobCancelled:
                return
            except Exception as error:
                logger.exception("Gagal mendeskripsikan %s", row["image_key"])
                job.failed[str(row["id"])] = describe_failure_message(error)
                # Gambar lain tetap diproses; setelah kena batas pemakaian,
                # tunggu lebih lama sebelum lanjut.
                if is_rate_limited(error):
                    time.sleep(GEMINI_RATE_LIMIT_PAUSE_SECONDS)
    except AiJobCancelled:
        logger.info("Deskripsi gambar materi %s dihentikan", material["id"])
    except Exception:
        logger.exception("Proses deskripsi gambar materi %s berhenti", material["id"])
        job.error = "Proses deskripsi berhenti karena kesalahan server. Coba lagi"
    finally:
        job.running = False


def describe_status(material_id):
    rows = {str(row["id"]): row for row in material_image_rows(material_id)}
    job = DESCRIBE_JOBS.get(material_id)
    failed = []
    if job is not None:
        for image_id, message in job.failed.items():
            row = rows.get(image_id)
            # Gambar yang sudah berhasil dicoba ulang tidak lagi gagal.
            if row is not None and needs_description(row):
                failed.append(
                    {
                        "image_id": image_id,
                        "page_number": row.get("page_number"),
                        "message": message,
                    }
                )
    return {
        "material_id": material_id,
        "running": bool(job and job.running),
        "total": job.total if job else 0,
        "done": job.done if job else 0,
        "failed": failed,
        "error": job.error if job else None,
        "pending": sum(needs_description(row) for row in rows.values()),
    }


@app.post(
    "/teacher/materials/{material_id}/generate-image-description",
    status_code=202,
)
def generate_material_image_description(
    material_id: str,
    background_tasks: BackgroundTasks,
    auth=Depends(require_teacher),
):
    """Memulai pembuatan deskripsi gambar di latar belakang.

    Langsung menjawab dengan status awal. Progresnya dibaca lewat
    GET .../image-description. Gambar yang sudah berdeskripsi atau dekoratif
    dilewati, jadi aman dipanggil ulang.
    """
    material = get_owned_material(material_id, auth["user_id"])
    require_gemini()
    # Diperiksa dan dibuat di bawah kunci: dua klik yang hampir bersamaan
    # tidak boleh memulai dua proses untuk materi yang sama.
    with DESCRIBE_JOBS_LOCK:
        job = DESCRIBE_JOBS.get(material_id)
        start_new = job is None or not job.running
        if start_new:
            job = DescribeJob(subject_id=material.get("subject_id"))
            DESCRIBE_JOBS[material_id] = job
    if start_new:
        pending = [row for row in material_image_rows(material_id) if needs_description(row)]
        job.total = len(pending)
        background_tasks.add_task(run_describe_job, job, material, auth["user_id"])
    return describe_status(material_id)


@app.get("/teacher/materials/{material_id}/image-description")
def get_image_description_status(material_id: str, auth=Depends(require_teacher)):
    """Progres pembuatan deskripsi, misalnya 3 dari 12 gambar selesai."""
    get_owned_material(material_id, auth["user_id"])
    return describe_status(material_id)


# Satu panggilan Gemini membuat paling banyak sebanyak ini soal.
QUESTION_BATCH_SIZE = 10
# Panggilan gagal berturut-turut sebelum proses menyerah.
QUESTION_MAX_FAILURES = 2


@dataclass
class QuestionDraftJob:
    """Pembuatan draf soal satu kuis.

    Hasilnya disimpan di memori proses backend sampai diambil aplikasi. Kalau
    backend dimulai ulang sebelum diambil, hasilnya hilang dan harus dibuat
    ulang.
    """

    job_id: str
    quiz_type: str
    total: int
    questions: list = field(default_factory=list)
    running: bool = True
    error: Optional[str] = None
    subject_id: Optional[str] = None
    cancelled: bool = False


QUESTION_JOBS: dict[tuple[str, str], QuestionDraftJob] = {}
QUESTION_JOBS_LOCK = threading.Lock()


def cancel_ai_jobs(material_ids):
    """Menghentikan proses AI materi ini dan membuang hasilnya. Prosesnya berhenti
    sendiri sebelum panggilan Gemini berikutnya."""
    wanted = set(material_ids)
    with DESCRIBE_JOBS_LOCK:
        for material_id in wanted:
            job = DESCRIBE_JOBS.pop(material_id, None)
            if job is not None:
                job.cancelled = True
    with QUESTION_JOBS_LOCK:
        for key in [key for key in QUESTION_JOBS if key[0] in wanted]:
            QUESTION_JOBS.pop(key).cancelled = True


def question_failure_message(error: Exception) -> str:
    if isinstance(error, GeminiKeyMissing):
        return GEMINI_KEY_MISSING_DETAIL
    if is_rate_limited(error):
        return "Batas pemakaian Gemini tercapai. Coba lagi beberapa menit lagi"
    return "AI gagal membuat soal. Coba lagi"


def run_question_job(job: QuestionDraftJob, materi: str):
    """Dijalankan di latar belakang setelah endpoint menjawab. Soal yang sudah
    jadi tetap disimpan kalau panggilan berikutnya gagal."""
    seen = set()
    failures = 0
    called = False
    try:
        while len(job.questions) < job.total:
            if called:
                time.sleep(GEMINI_DELAY_SECONDS)
            called = True
            if job_stopped(job):
                return
            try:
                result = generate_quiz(
                    materi=materi,
                    total_questions=min(
                        job.total - len(job.questions), QUESTION_BATCH_SIZE
                    ),
                    quiz_type=job.quiz_type,
                    avoid_questions=[q["question"] for q in job.questions],
                )
            except Exception as error:
                logger.exception("Gagal membuat soal dengan Gemini")
                failures += 1
                if isinstance(error, GeminiKeyMissing) or failures >= QUESTION_MAX_FAILURES:
                    job.error = question_failure_message(error)
                    return
                if is_rate_limited(error):
                    time.sleep(GEMINI_RATE_LIMIT_PAUSE_SECONDS)
                continue
            added = 0
            for question in result.questions:
                key = question.question.strip().casefold()
                if key not in seen:
                    seen.add(key)
                    job.questions.append(question.model_dump())
                    added += 1
            # Semua soal kembar: panggilan ini tidak menghasilkan apa-apa.
            failures = 0 if added else failures + 1
            if failures >= QUESTION_MAX_FAILURES:
                job.error = "AI hanya membuat soal yang sama. Coba lagi"
                return
    except Exception:
        logger.exception("Proses pembuatan soal berhenti")
        job.error = "Proses pembuatan soal berhenti karena kesalahan server. Coba lagi"
    finally:
        job.running = False


def question_job_status(material_id, test_kind):
    job = QUESTION_JOBS.get((material_id, test_kind))
    if job is None:
        return {
            "job_id": None,
            "test_kind": test_kind,
            "running": False,
            "total": 0,
            "done": 0,
            "quiz_type": None,
            "questions": [],
            "error": None,
        }
    return {
        "job_id": job.job_id,
        "test_kind": test_kind,
        "running": job.running,
        "total": job.total,
        "done": len(job.questions),
        "quiz_type": job.quiz_type,
        # Soal baru dikirim setelah selesai, supaya tidak terbaca setengah jadi.
        "questions": [] if job.running else job.questions,
        "error": job.error,
    }


def check_question_request(material_id, data: GenerateQuestionsRequest):
    """Kuis harus sudah punya jadwal, dan satu materi memakai satu jenis soal."""
    quizzes = quizzes_by_material([material_id])[material_id]
    if not any(quiz["kind"] == data.test_kind for quiz in quizzes):
        label = "pre-test" if data.test_kind == "pre" else "post-test"
        raise HTTPException(
            status_code=409, detail=f"Atur dulu jadwal {label} materi ini"
        )
    saved = (
        supabase_admin.table("questions")
        .select("type")
        .in_("quiz_id", [quiz["id"] for quiz in quizzes])
        .execute()
    ).data or []
    if any(row["type"] != data.quiz_type for row in saved):
        raise HTTPException(
            status_code=409, detail="Materi ini sudah memakai jenis soal lain"
        )
    for kind in ("pre", "post"):
        other = QUESTION_JOBS.get((material_id, kind))
        if other and other.running and other.quiz_type != data.quiz_type:
            raise HTTPException(
                status_code=409, detail="Materi ini sedang dibuatkan jenis soal lain"
            )


@app.post("/teacher/materials/{material_id}/generate-questions")
def start_generate_questions(
    material_id: str,
    data: GenerateQuestionsRequest,
    background_tasks: BackgroundTasks,
    auth=Depends(require_teacher),
):
    """Memulai pembuatan draf soal di latar belakang. Status dan hasilnya dibaca
    lewat GET di alamat yang sama. Hasil lama kuis ini yang belum diambil diganti."""
    material = get_owned_material(material_id, auth["user_id"])
    require_gemini()
    check_question_request(material_id, data)
    materi = material_plain_text(material_id)
    if not materi:
        raise HTTPException(
            status_code=422, detail="Materi belum memiliki teks yang dapat digunakan."
        )
    key = (material_id, data.test_kind)
    with QUESTION_JOBS_LOCK:
        job = QUESTION_JOBS.get(key)
        started = job is None or not job.running
        if started:
            job = QuestionDraftJob(
                job_id=str(uuid4()),
                quiz_type=data.quiz_type,
                total=data.total_questions,
                subject_id=material.get("subject_id"),
            )
            QUESTION_JOBS[key] = job
    if started:
        background_tasks.add_task(run_question_job, job, materi)
    # Status dibaca sebelum proses berjalan: jawaban selalu "sedang berjalan".
    return question_job_status(material_id, data.test_kind)


@app.get("/teacher/materials/{material_id}/generate-questions")
def generate_questions_status(
    material_id: str,
    test_kind: Literal["pre", "post"],
    auth=Depends(require_teacher),
):
    get_owned_material(material_id, auth["user_id"])
    return question_job_status(material_id, test_kind)


@app.delete("/teacher/materials/{material_id}/generate-questions")
def clear_generated_questions(
    material_id: str,
    test_kind: Literal["pre", "post"],
    auth=Depends(require_teacher),
):
    """Aplikasi sudah mengambil hasilnya sebagai draf."""
    get_owned_material(material_id, auth["user_id"])
    key = (material_id, test_kind)
    with QUESTION_JOBS_LOCK:
        job = QUESTION_JOBS.get(key)
        if job is not None and job.running:
            raise HTTPException(status_code=409, detail="Soal masih dibuat")
        QUESTION_JOBS.pop(key, None)
    return {"message": "Hasil dihapus"}


@app.post("/teacher/materials/{material_id}/images/{image_id}/describe")
def describe_single_image(material_id: str, image_id: str, auth=Depends(require_teacher)):
    """Mencoba ulang deskripsi satu gambar. Cukup satu panggilan Gemini,
    jadi dijawab langsung tanpa proses latar belakang."""
    material = get_owned_material(material_id, auth["user_id"])
    require_gemini()
    job = DESCRIBE_JOBS.get(material_id)
    if job is not None and job.running:
        raise HTTPException(
            status_code=409,
            detail="Deskripsi gambar lain sedang dibuat. Tunggu sampai selesai",
        )
    row = next(
        (r for r in material_image_rows(material_id) if str(r["id"]) == image_id),
        None,
    )
    if row is None:
        raise HTTPException(status_code=404, detail="Gambar tidak ditemukan")
    try:
        saved = describe_one(
            row, lambda: subject_is_deleted(material.get("subject_id"))
        )
    except AiJobCancelled as error:
        raise HTTPException(status_code=404, detail="Materi tidak ditemukan") from error
    except Exception as error:
        logger.exception("Gagal mendeskripsikan ulang %s", row["image_key"])
        message = describe_failure_message(error)
        if job is not None:
            job.failed[image_id] = message
        status = 429 if is_rate_limited(error) else 502
        raise HTTPException(status_code=status, detail=message) from error
    if job is not None:
        job.failed.pop(image_id, None)
    return {"message": "Deskripsi gambar dibuat", "image": public_image(saved)}


@app.get("/teacher/materials/{material_id}/images")
def list_material_images(material_id: str, auth=Depends(require_teacher)):
    """Gambar materi untuk diperiksa guru, dengan tautan pratinjau sementara."""
    get_owned_material(material_id, auth["user_id"])
    images = []
    for row in ordered_image_rows(material_id):
        preview_url = None
        try:
            signed = supabase_admin.storage.from_("material-images").create_signed_url(
                row["image_url"], IMAGE_PREVIEW_SECONDS
            )
            preview_url = signed.get("signedURL") or signed.get("signedUrl")
        except Exception as error:
            print("Gagal membuat tautan pratinjau gambar:", repr(error))
        images.append({**public_image(row), "preview_url": preview_url})
    return {"material_id": material_id, "images": images}


class MaterialImageUpdateRequest(BaseModel):
    description: Optional[str] = Field(default=None, max_length=2000)
    is_decorative: Optional[bool] = None


@app.patch("/teacher/materials/{material_id}/images/{image_id}")
def update_material_image(
    material_id: str,
    image_id: str,
    data: MaterialImageUpdateRequest,
    auth=Depends(require_teacher),
):
    """Guru memperbaiki deskripsi AI atau menandai gambar dekoratif."""
    material = get_owned_material(material_id, auth["user_id"])
    changes = {}
    if data.description is not None:
        changes["description"] = data.description.strip() or None
    if data.is_decorative is not None:
        changes["is_decorative"] = data.is_decorative
    if not changes:
        raise HTTPException(status_code=400, detail="Tidak ada perubahan.")
    current = next(
        (row for row in material_image_rows(material_id) if str(row["id"]) == image_id),
        None,
    )
    if current is None:
        raise HTTPException(status_code=404, detail="Gambar tidak ditemukan")
    # Siswa tidak boleh menemui gambar tanpa deskripsi di materi yang terbit.
    if material.get("is_published") and needs_description({**current, **changes}):
        raise HTTPException(
            status_code=409,
            detail=(
                "Materi sudah terbit, jadi gambar ini harus punya deskripsi "
                "atau ditandai dekoratif"
            ),
        )
    response = (
        supabase_admin.table("material_images")
        .update(changes)
        .eq("id", image_id)
        .eq("material_id", material_id)
        .execute()
    )
    if not response.data:
        raise HTTPException(status_code=404, detail="Gambar tidak ditemukan")
    return {"message": "Gambar disimpan", "image": public_image(response.data[0])}


class MaterialTableUpdateRequest(BaseModel):
    title: str = Field(default="", max_length=200)
    columns: list[str]
    rows: list[list[str]]


@app.patch("/teacher/materials/{material_id}/sections/{section_id}/tables/{table_index}")
def update_material_table(
    material_id: str,
    section_id: str,
    table_index: int,
    data: MaterialTableUpdateRequest,
    auth=Depends(require_teacher),
):
    """Guru memperbaiki isi tabel hasil PDF."""
    get_owned_material(material_id, auth["user_id"])
    columns = [name.strip() for name in data.columns]
    rows = [[cell.strip() for cell in row] for row in data.rows]
    if len(columns) < 2 or not all(columns):
        raise HTTPException(status_code=400, detail="Semua kolom tabel harus punya nama.")
    if any(len(row) != len(columns) for row in rows):
        raise HTTPException(
            status_code=400, detail="Jumlah sel tiap baris harus sama dengan jumlah kolom."
        )
    if not any(any(row) for row in rows):
        raise HTTPException(status_code=400, detail="Tabel harus punya isi.")
    if any(len(cell) > 2000 for cell in [*columns, *(c for row in rows for c in row)]):
        raise HTTPException(status_code=400, detail="Isi sel tabel terlalu panjang.")
    sections = (
        supabase_admin.table("material_sections")
        .select("id, content")
        .eq("material_id", material_id)
        .execute()
    ).data or []
    section = next((row for row in sections if str(row["id"]) == section_id), None)
    if section is None:
        raise HTTPException(status_code=404, detail="Halaman tidak ditemukan")
    table = {"title": data.title.strip(), "columns": columns, "rows": rows}
    content = replace_table(section.get("content") or "", table_index, table)
    if content is None:
        raise HTTPException(status_code=404, detail="Tabel tidak ditemukan")
    supabase_admin.table("material_sections").update({"content": content}).eq(
        "id", section["id"]
    ).execute()
    return {"message": "Tabel disimpan", "table": table}


@app.patch("/teacher/quizzes/{quiz_id}/schedule")
def update_quiz_schedule(
    quiz_id: str, data: QuizScheduleRequest, auth=Depends(require_teacher)
):
    validate_schedule(data)
    if quiz_subject_is_deleted(quiz_id):
        raise HTTPException(status_code=404, detail="Kuis tidak ditemukan")
    response = (
        supabase_admin.table("quizzes")
        .update(
            {
                "available_from": data.available_from.isoformat(),
                "deadline_at": data.deadline_at.isoformat(),
            }
        )
        .eq("id", quiz_id)
        .eq("teacher_id", auth["user_id"])
        .is_("deleted_at", "null")
        .execute()
    )
    if not response.data:
        raise HTTPException(status_code=404, detail="Kuis tidak ditemukan")
    return {"message": "Jadwal kuis berhasil diperbarui", "quiz": response.data[0]}


def subject_member_rows(subject_id):
    """Anggota kelas beserta namanya, urut nama."""
    members = (
        supabase_admin.table("subject_students")
        .select("student_id, joined_at")
        .eq("subject_id", subject_id)
        .execute()
    ).data or []
    if not members:
        return []
    users = (
        supabase_admin.table("users")
        .select("id, name")
        .in_("id", [row["student_id"] for row in members])
        .execute()
    ).data or []
    names = {row["id"]: row["name"] for row in users}
    rows = [
        {
            "id": row["student_id"],
            "name": names.get(row["student_id"], "Tanpa nama"),
            "joined_at": row.get("joined_at"),
        }
        for row in members
    ]
    return sorted(rows, key=lambda row: row["name"].casefold())


def student_email(student_id):
    """Email ada di Supabase Auth, bukan di tabel users. Kalau gagal diambil,
    daftar anggota tetap tampil tanpa email siswa itu."""
    try:
        return supabase_admin.auth.admin.get_user_by_id(student_id).user.email
    except Exception:
        logger.exception("Gagal mengambil email siswa %s", student_id)
        return None


@app.get("/teacher/subjects/{subject_id}/members")
def list_subject_members(subject_id: str, auth=Depends(require_teacher)):
    subject = get_owned_subject(subject_id, auth["user_id"])
    rows = subject_member_rows(subject_id)
    # Satu permintaan per siswa: dibuat bersamaan supaya kelas besar tidak lama.
    with ThreadPoolExecutor(max_workers=8) as pool:
        emails = list(pool.map(student_email, [row["id"] for row in rows]))
    return {
        "subject": {"id": subject["id"], "name": subject["name"]},
        "student_count": len(rows),
        "students": [{**row, "email": email} for row, email in zip(rows, emails)],
    }


@app.delete("/teacher/subjects/{subject_id}/members/{student_id}")
def remove_subject_member(
    subject_id: str, student_id: str, auth=Depends(require_teacher)
):
    """Mengeluarkan siswa dari kelas. Nilainya tetap tersimpan, dan muncul lagi
    kalau siswa bergabung kembali dengan kode akses."""
    get_owned_subject(subject_id, auth["user_id"])
    if not is_subject_member(subject_id, student_id):
        raise HTTPException(status_code=404, detail="Siswa bukan anggota kelas ini")
    materials = (
        supabase_admin.table("materials")
        .select("id")
        .eq("subject_id", subject_id)
        .execute()
    ).data or []
    # material_access lama juga memberi akses, jadi ikut dicabut.
    if materials:
        supabase_admin.table("material_access").delete().eq(
            "student_id", student_id
        ).in_("material_id", [row["id"] for row in materials]).execute()
    supabase_admin.table("subject_students").delete().eq("subject_id", subject_id).eq(
        "student_id", student_id
    ).execute()
    return {
        "message": "Siswa dikeluarkan dari kelas",
        "student_count": len(subject_member_rows(subject_id)),
    }


# Isi satu materi dalam urutan aman untuk foreign key: anak dihapus sebelum
# induknya, dan jawaban sebelum soal yang dirujuknya. Bentuk tiap baris:
# (tabel, kolom yang menunjuk ke induk, anak-anaknya). material_images dan
# materials tidak ada di sini: keduanya menyimpan alamat berkas Storage, jadi
# dihapus paling akhir.
MATERIAL_CHILD_TABLES = (
    ("material_access", "material_id", ()),
    (
        "quizzes",
        "material_id",
        (
            (
                "quiz_attempts",
                "quiz_id",
                (
                    (
                        "answers",
                        "attempt_id",
                        (
                            ("answer_options", "answer_id", ()),
                            ("answer_boolean", "answer_id", ()),
                            ("answer_text", "answer_id", ()),
                            ("answer_order_items", "answer_id", ()),
                        ),
                    ),
                ),
            ),
            (
                "questions",
                "quiz_id",
                (
                    ("question_options", "question_id", ()),
                    ("question_answers", "question_id", ()),
                    ("question_items", "question_id", ()),
                ),
            ),
        ),
    ),
    ("material_sections", "material_id", ()),
)
# Alamat permintaan punya batas panjang, dan select dibatasi 1000 baris.
DELETE_CHUNK_SIZE = 100
DELETE_PAGE_SIZE = 500


def chunks(values, size=DELETE_CHUNK_SIZE):
    return [values[i : i + size] for i in range(0, len(values), size)]


def delete_rows(table, column, values, children):
    """Menghapus baris yang `column`-nya ada di `values`, anak-anaknya lebih
    dulu. Baris tanpa anak dihapus langsung, karena sebagian tabel jawaban
    tidak punya kolom id."""
    for chunk in chunks(values):
        if not children:
            supabase_admin.table(table).delete().in_(column, chunk).execute()
            continue
        while True:
            rows = (
                supabase_admin.table(table)
                .select("id")
                .in_(column, chunk)
                .limit(DELETE_PAGE_SIZE)
                .execute()
            ).data or []
            if not rows:
                break
            ids = [row["id"] for row in rows]
            for child_table, child_column, grandchildren in children:
                delete_rows(child_table, child_column, ids, grandchildren)
            supabase_admin.table(table).delete().in_("id", ids).execute()


def subject_material_rows(subject_id):
    return (
        supabase_admin.table("materials")
        .select("*")
        .eq("subject_id", subject_id)
        .execute()
    ).data or []


def remove_from_storage(bucket, paths):
    for chunk in chunks(paths):
        supabase_admin.storage.from_(bucket).remove(chunk)


@app.get("/teacher/subjects/{subject_id}/delete-summary")
def subject_delete_summary(subject_id: str, auth=Depends(require_teacher)):
    """Apa saja yang ikut terhapus, untuk dialog konfirmasi guru."""
    get_owned_subject(subject_id, auth["user_id"])
    material_ids = [row["id"] for row in subject_material_rows(subject_id)]
    quizzes = quizzes_by_material(material_ids)
    return {
        "material_count": len(material_ids),
        "quiz_count": sum(len(group) for group in quizzes.values()),
        "student_count": len(subject_member_rows(subject_id)),
    }


def subjects_with_leftovers(subject_ids):
    """Kelas terhapus yang isinya belum habis. Baris materials dan anggota
    hanya tersisa kalau penghapusan berhenti di tengah."""
    if not subject_ids:
        return set()
    left = set()
    for table in ("materials", "subject_students", "attendance_sessions"):
        rows = (
            supabase_admin.table(table)
            .select("subject_id")
            .in_("subject_id", subject_ids)
            .execute()
        ).data or []
        left |= {row["subject_id"] for row in rows}
    return left


def purge_materials(materials):
    """Menghapus materi beserta seluruh isinya: proses AI, akses, kuis, soal,
    jawaban, halaman, berkas Storage, gambar, lalu barisnya sendiri.
    material_images dan materials terakhir karena hanya di sanalah alamat
    berkas tersimpan: kalau Storage gagal, alamatnya masih ada untuk diulang."""
    material_ids = [row["id"] for row in materials]
    if not material_ids:
        return
    cancel_ai_jobs(material_ids)
    for table, column, children in MATERIAL_CHILD_TABLES:
        delete_rows(table, column, material_ids, children)
    remove_from_storage(
        "material-images",
        [
            row["image_url"]
            for material_id in material_ids
            for row in material_image_rows(material_id)
            if row.get("image_url")
        ],
    )
    remove_from_storage(
        "materials-pdf",
        [row["file_url"] for row in materials if row.get("file_url")],
    )
    remove_from_storage(
        MATERIAL_FILES_BUCKET,
        [row["source_path"] for row in materials if row.get("source_path")],
    )
    delete_rows("material_images", "material_id", material_ids, ())
    delete_rows("materials", "id", material_ids, ())
    # Sekali lagi untuk proses yang terdaftar selagi materi dihapus.
    cancel_ai_jobs(material_ids)


@app.delete("/teacher/subjects/{subject_id}")
def delete_subject(subject_id: str, auth=Depends(require_teacher)):
    """Menghapus kelas beserta seluruh isinya, dan melanjutkan penghapusan yang
    berhenti di tengah.

    Urutannya: tandai `deleted_at` supaya kelas langsung hilang dari guru dan
    siswa, hapus data, hapus berkas Storage, lalu hapus material_images dan
    materials. Dua tabel itu terakhir karena hanya di sanalah alamat berkas
    tersimpan: kalau Storage gagal, alamatnya masih ada untuk diulang. Baris kelas
    tetap ada, tanpa isi apa pun, supaya siswa yang membuka kelas ini mendapat
    penjelasan.
    """
    subject = (
        supabase_admin.table("subjects")
        .select("id, name, teacher_id, deleted_at")
        .eq("id", subject_id)
        .eq("teacher_id", auth["user_id"])
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    ).data
    if subject is None or (
        subject.get("deleted_at") and subject_id not in subjects_with_leftovers([subject_id])
    ):
        raise HTTPException(status_code=404, detail="Kelas tidak ditemukan")
    try:
        if not subject.get("deleted_at"):
            supabase_admin.table("subjects").update(
                {"deleted_at": datetime.now(timezone.utc).isoformat()}
            ).eq("id", subject_id).execute()
        # Anggota lebih dulu supaya siswa langsung kehilangan akses.
        supabase_admin.table("subject_students").delete().eq(
            "subject_id", subject_id
        ).execute()
        # Catatan dulu, lalu sesinya. Kalau berhenti di tengah, sesi yang
        # tersisa membuat penghapusan bisa dilanjutkan.
        session_ids = [row["id"] for row in subject_sessions(subject_id)]
        delete_rows("attendance_records", "session_id", session_ids, ())
        delete_rows("attendance_sessions", "id", session_ids, ())
        try:
            supabase_admin.table("subject_pronunciations").delete().eq(
                "subject_id", subject_id
            ).execute()
        except APIError as error:
            if not pronunciation_missing_table(error):
                raise
        materials = subject_material_rows(subject_id)
        material_ids = [row["id"] for row in materials]
        purge_materials(materials)
    except Exception as error:
        logger.exception("Gagal menghapus kelas %s", subject_id)
        raise HTTPException(
            status_code=500, detail="Kelas belum terhapus sepenuhnya. Coba lagi"
        ) from error
    # Sekali lagi untuk proses yang terdaftar selagi kelas dihapus.
    cancel_ai_jobs(material_ids)
    return {
        "message": "Kelas dihapus",
        "subject": {"id": subject["id"], "name": subject["name"]},
    }


@app.get("/teacher/subjects/{subject_id}/results")
def get_subject_results(subject_id: str, auth=Depends(require_teacher)):
    subject = get_owned_subject(subject_id, auth["user_id"])
    members_response = (
        supabase_admin.table("subject_students")
        .select("student_id, joined_at")
        .eq("subject_id", subject_id)
        .execute()
    )
    student_ids = [row["student_id"] for row in (members_response.data or [])]
    students = []
    if student_ids:
        users_response = (
            supabase_admin.table("users")
            .select("id, name")
            .in_("id", student_ids)
            .execute()
        )
        students = sorted(users_response.data or [], key=lambda row: row["name"])

    materials_response = (
        supabase_admin.table("materials")
        .select("id, title, is_published, created_at")
        .eq("subject_id", subject_id)
        .order("created_at")
        .execute()
    )
    materials = materials_response.data or []
    quizzes = quizzes_by_material([material["id"] for material in materials])
    quiz_ids = [quiz["id"] for group in quizzes.values() for quiz in group]

    # Percobaan terakhir yang sudah dikumpulkan per (kuis, siswa).
    latest = {}
    attempt_counts = {}
    if quiz_ids and student_ids:
        attempts_response = (
            supabase_admin.table("quiz_attempts")
            .select(
                "id, quiz_id, student_id, correct_count, total_questions, submitted_at"
            )
            .in_("quiz_id", quiz_ids)
            .in_("student_id", student_ids)
            .not_.is_("submitted_at", "null")
            .order("submitted_at")
            .execute()
        )
        for attempt in attempts_response.data or []:
            key = (attempt["quiz_id"], attempt["student_id"])
            latest[key] = attempt
            attempt_counts[key] = attempt_counts.get(key, 0) + 1

    result_materials = []
    for material in materials:
        result_quizzes = []
        for quiz in quizzes.get(material["id"], []):
            rows = []
            percents = []
            for student in students:
                key = (quiz["id"], student["id"])
                attempt = latest.get(key)
                if attempt and attempt["total_questions"]:
                    percents.append(
                        attempt["correct_count"] / attempt["total_questions"] * 100
                    )
                rows.append(
                    {
                        "student_id": student["id"],
                        "name": student["name"],
                        "attempt_count": attempt_counts.get(key, 0),
                        "latest_attempt": (
                            {
                                "attempt_id": attempt["id"],
                                "correct_count": attempt["correct_count"],
                                "total_questions": attempt["total_questions"],
                                "submitted_at": attempt["submitted_at"],
                            }
                            if attempt
                            else None
                        ),
                    }
                )
            result_quizzes.append(
                {
                    **quiz,
                    "status": quiz_status(quiz),
                    "submitted_count": len(percents),
                    "average_percent": (
                        round(sum(percents) / len(percents), 1) if percents else None
                    ),
                    "students": rows,
                }
            )
        result_materials.append({**material, "quizzes": result_quizzes})
    return {
        "subject": subject,
        "student_count": len(students),
        "materials": result_materials,
    }


# ---- Progres siswa
#
# Nilai = persen benar, dibulatkan ke bilangan bulat terdekat (setengah ke atas).
# Pre-test memakai percobaan PERTAMA yang dikumpulkan (kemampuan awal),
# post-test memakai percobaan TERAKHIR. Jumlah percobaan tetap dilaporkan.
# Kenaikan = post-test - pre-test, hanya kalau keduanya ada.


def score_percent(correct, total):
    if not total:
        return None
    return (correct * 200 + total) // (2 * total)


def stars_for(correct, total):
    """Sama dengan `starsFor` di aplikasi."""
    if not total or correct <= 0:
        return 0
    ratio = correct / total
    if ratio >= 0.85:
        return 3
    if ratio >= 0.6:
        return 2
    return 1


def average_of(values):
    values = [value for value in values if value is not None]
    return round(sum(values) / len(values), 1) if values else None


def subject_quiz_materials(subject_id):
    """Materi kelas yang punya minimal satu kuis, urut waktu dibuat, beserta
    kuisnya per materi."""
    materials = (
        supabase_admin.table("materials")
        .select("id, title, is_published, created_at")
        .eq("subject_id", subject_id)
        .order("created_at")
        .execute()
    ).data or []
    quizzes = quizzes_by_material([row["id"] for row in materials])
    return [row for row in materials if quizzes.get(row["id"])], quizzes


def submitted_attempts(quiz_ids, student_ids):
    """Percobaan yang sudah dikumpulkan per (kuis, siswa), urut waktu kumpul."""
    grouped = {}
    if not quiz_ids or not student_ids:
        return grouped
    for quiz_chunk in chunks(list(quiz_ids)):
        for student_chunk in chunks(list(student_ids)):
            rows = (
                supabase_admin.table("quiz_attempts")
                .select(
                    "id, quiz_id, student_id, correct_count, total_questions, "
                    "submitted_at"
                )
                .in_("quiz_id", quiz_chunk)
                .in_("student_id", student_chunk)
                .not_.is_("submitted_at", "null")
                .execute()
            ).data or []
            for row in rows:
                key = (row["quiz_id"], row["student_id"])
                grouped.setdefault(key, []).append(row)
    for attempts in grouped.values():
        attempts.sort(key=lambda row: parse_time(row["submitted_at"]))
    return grouped


def quiz_progress(quiz, attempts):
    """Nilai satu siswa di satu kuis. `None` kalau kuisnya belum dibuat;
    `score` `None` kalau belum dikerjakan."""
    if quiz is None:
        return None
    attempts = attempts or []
    base = {
        "quiz_id": quiz["id"],
        "kind": quiz["kind"],
        "attempt_count": len(attempts),
    }
    if not attempts:
        return {
            **base,
            "attempt_id": None,
            "score": None,
            "correct_count": None,
            "total_questions": None,
            "stars": None,
            "submitted_at": None,
        }
    chosen = attempts[0] if quiz["kind"] == "pre" else attempts[-1]
    correct = chosen["correct_count"] or 0
    total = chosen["total_questions"] or 0
    return {
        **base,
        "attempt_id": chosen["id"],
        "score": score_percent(correct, total),
        "correct_count": correct,
        "total_questions": total,
        "stars": stars_for(correct, total),
        "submitted_at": chosen["submitted_at"],
    }


def progress_gain(pre, post):
    if pre is None or post is None:
        return None
    if pre["score"] is None or post["score"] is None:
        return None
    return post["score"] - pre["score"]


def material_progress(quizzes, student_id, attempts):
    """Pre-test, post-test, dan kenaikan satu siswa di satu materi."""
    by_kind = {quiz["kind"]: quiz for quiz in quizzes}
    result = {}
    for kind in ("pre", "post"):
        quiz = by_kind.get(kind)
        result[kind] = quiz_progress(
            quiz, attempts.get((quiz["id"], student_id)) if quiz else None
        )
    result["gain"] = progress_gain(result["pre"], result["post"])
    return result


def gain_direction_counts(gains_per_student):
    """Berapa siswa naik, tetap, atau turun menurut rata-rata kenaikannya."""
    counts = {"improved": 0, "same": 0, "declined": 0}
    for gains in gains_per_student:
        average = average_of(gains)
        if average is None:
            continue
        if average > 0:
            counts["improved"] += 1
        elif average < 0:
            counts["declined"] += 1
        else:
            counts["same"] += 1
    return counts


def quiz_ids_of(materials, quizzes):
    return [quiz["id"] for row in materials for quiz in quizzes[row["id"]]]


@app.get("/teacher/subjects/{subject_id}/progress")
def get_subject_progress(subject_id: str, auth=Depends(require_teacher)):
    """Tabel nilai tiap siswa di tiap materi: pre-test, post-test, kenaikan,
    beserta ringkasan kelas."""
    subject = get_owned_subject(subject_id, auth["user_id"])
    students = subject_member_rows(subject_id)
    materials, quizzes = subject_quiz_materials(subject_id)
    attempts = submitted_attempts(
        quiz_ids_of(materials, quizzes), [student["id"] for student in students]
    )
    gains_per_student = {student["id"]: [] for student in students}
    all_pre, all_post, all_gain = [], [], []
    result_materials = []
    for material in materials:
        rows = []
        pre_scores, post_scores, gains = [], [], []
        for student in students:
            row = material_progress(quizzes[material["id"]], student["id"], attempts)
            if row["pre"] and row["pre"]["score"] is not None:
                pre_scores.append(row["pre"]["score"])
            if row["post"] and row["post"]["score"] is not None:
                post_scores.append(row["post"]["score"])
            if row["gain"] is not None:
                gains.append(row["gain"])
                gains_per_student[student["id"]].append(row["gain"])
            rows.append({"student_id": student["id"], "name": student["name"], **row})
        all_pre += pre_scores
        all_post += post_scores
        all_gain += gains
        kinds = {quiz["kind"] for quiz in quizzes[material["id"]]}
        result_materials.append(
            {
                "id": material["id"],
                "title": material["title"],
                "is_published": material["is_published"],
                "has_pre": "pre" in kinds,
                "has_post": "post" in kinds,
                "average_pre": average_of(pre_scores),
                "average_post": average_of(post_scores),
                "average_gain": average_of(gains),
                "rows": rows,
            }
        )
    return {
        "subject": {"id": subject["id"], "name": subject["name"]},
        "summary": {
            "student_count": len(students),
            "material_count": len(materials),
            "average_pre": average_of(all_pre),
            "average_post": average_of(all_post),
            "average_gain": average_of(all_gain),
            "complete_count": len(all_gain),
            **gain_direction_counts(gains_per_student.values()),
        },
        "materials": result_materials,
    }


@app.get("/teacher/subjects/{subject_id}/students/{student_id}/progress")
def get_student_progress(
    subject_id: str, student_id: str, auth=Depends(require_teacher)
):
    """Progres satu siswa di kelas ini: nilai, bintang, waktu mengerjakan, dan
    jumlah percobaan tiap kuis, serta rata-rata kenaikannya."""
    subject = get_owned_subject(subject_id, auth["user_id"])
    student = next(
        (row for row in subject_member_rows(subject_id) if row["id"] == student_id),
        None,
    )
    if student is None:
        raise HTTPException(status_code=404, detail="Siswa bukan anggota kelas ini")
    materials, quizzes = subject_quiz_materials(subject_id)
    attempts = submitted_attempts(quiz_ids_of(materials, quizzes), [student_id])
    result_materials = []
    gains = []
    for material in materials:
        row = material_progress(quizzes[material["id"]], student_id, attempts)
        if row["gain"] is not None:
            gains.append(row["gain"])
        result_materials.append({"id": material["id"], "title": material["title"], **row})
    return {
        "subject": {"id": subject["id"], "name": subject["name"]},
        "student": {
            "id": student["id"],
            "name": student["name"],
            "joined_at": student["joined_at"],
        },
        "average_gain": average_of(gains),
        "complete_count": len(gains),
        "materials": result_materials,
    }


@app.post("/student/subjects/join")
def join_subject(data: JoinSubjectRequest, auth=Depends(require_student)):
    code = normalize_access_code(data.code)
    if not ACCESS_CODE_RE.match(code):
        raise HTTPException(status_code=400, detail="Kode akses harus 6 huruf")
    subject_response = (
        supabase_admin.table("subjects")
        .select("id, name, teacher_id, deleted_at")
        .eq("access_code", code)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    subject = subject_response.data
    if subject is None:
        raise HTTPException(status_code=404, detail="Kode akses tidak ditemukan")
    if subject.get("deleted_at"):
        raise HTTPException(status_code=410, detail=SUBJECT_DELETED_DETAIL)
    already_joined = is_subject_member(subject["id"], auth["user_id"])
    if not already_joined:
        supabase_admin.table("subject_students").upsert(
            {"subject_id": subject["id"], "student_id": auth["user_id"]},
            on_conflict="subject_id,student_id",
            ignore_duplicates=True,
        ).execute()
    return {
        "message": (
            "Kamu sudah bergabung di kelas ini"
            if already_joined
            else "Berhasil bergabung ke kelas"
        ),
        "already_joined": already_joined,
        "subject": {"id": subject["id"], "name": subject["name"]},
    }


@app.get("/student/subjects")
def list_student_subjects(auth=Depends(require_student)):
    members_response = (
        supabase_admin.table("subject_students")
        .select("subject_id, joined_at")
        .eq("student_id", auth["user_id"])
        .execute()
    )
    joined_at = {
        row["subject_id"]: row["joined_at"] for row in (members_response.data or [])
    }
    if not joined_at:
        return {"subjects": []}
    subjects_response = (
        supabase_admin.table("subjects")
        .select("id, name, teacher_id")
        .in_("id", list(joined_at))
        .is_("deleted_at", "null")
        .execute()
    )
    subjects = subjects_response.data or []
    teacher_ids = list({subject["teacher_id"] for subject in subjects})
    teacher_names = {}
    if teacher_ids:
        teachers_response = (
            supabase_admin.table("users")
            .select("id, name")
            .in_("id", teacher_ids)
            .execute()
        )
        teacher_names = {
            row["id"]: row["name"] for row in (teachers_response.data or [])
        }
    material_counts = {subject["id"]: 0 for subject in subjects}
    if subjects:
        materials_response = (
            supabase_admin.table("materials")
            .select("subject_id")
            .in_("subject_id", list(material_counts))
            .eq("is_published", True)
            .execute()
        )
        for row in materials_response.data or []:
            material_counts[row["subject_id"]] += 1
    pronunciations = pronunciations_by_subject([subject["id"] for subject in subjects])
    return {
        "subjects": sorted(
            [
                {
                    "id": subject["id"],
                    "name": subject["name"],
                    "teacher_name": teacher_names.get(subject["teacher_id"]),
                    "material_count": material_counts[subject["id"]],
                    "joined_at": joined_at[subject["id"]],
                    "pronunciations": pronunciations[subject["id"]],
                }
                for subject in subjects
            ],
            key=lambda subject: subject["joined_at"],
        )
    }


@app.get("/student/subjects/{subject_id}/members")
def list_subject_classmates(subject_id: str, auth=Depends(require_student)):
    """Nama guru dan nama teman sekelas. Sengaja tanpa id, email, dan tanggal
    bergabung: siswa hanya perlu tahu namanya."""
    student_id = auth["user_id"]
    subject = get_member_subject(subject_id, student_id)
    teacher = (
        supabase_admin.table("users")
        .select("name")
        .eq("id", subject["teacher_id"])
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    ).data
    rows = subject_member_rows(subject_id)
    return {
        "subject": {"id": subject["id"], "name": subject["name"]},
        "teacher_name": (teacher or {}).get("name"),
        "student_count": len(rows),
        "classmates": [
            {"name": row["name"], "is_me": str(row["id"]) == str(student_id)}
            for row in rows
        ],
    }


@app.get("/student/subjects/{subject_id}/materials")
def list_student_subject_materials(subject_id: str, auth=Depends(require_student)):
    student_id = auth["user_id"]
    subject = get_member_subject(subject_id, student_id)
    materials_response = (
        supabase_admin.table("materials")
        .select("id, title, created_at")
        .eq("subject_id", subject_id)
        .eq("is_published", True)
        .order("created_at")
        .execute()
    )
    materials = materials_response.data or []
    material_ids = [material["id"] for material in materials]
    quizzes = quizzes_by_material(material_ids)
    counts = section_counts(material_ids)
    quiz_ids = [quiz["id"] for group in quizzes.values() for quiz in group]
    attempts_by_quiz = {quiz_id: [] for quiz_id in quiz_ids}
    if quiz_ids:
        attempts_response = (
            supabase_admin.table("quiz_attempts")
            .select("id, quiz_id, correct_count, total_questions, submitted_at")
            .in_("quiz_id", quiz_ids)
            .eq("student_id", student_id)
            .order("started_at")
            .execute()
        )
        for attempt in attempts_response.data or []:
            attempts_by_quiz[attempt["quiz_id"]].append(attempt)

    now = datetime.now(timezone.utc)
    result = []
    for material in materials:
        material_quizzes = quizzes.get(material["id"], [])
        has_pre = any(quiz["kind"] == "pre" for quiz in material_quizzes)
        pre_submitted = any(
            attempt["submitted_at"] is not None
            for quiz in material_quizzes
            if quiz["kind"] == "pre"
            for attempt in attempts_by_quiz[quiz["id"]]
        )
        quiz_rows = []
        for quiz in material_quizzes:
            attempts = attempts_by_quiz[quiz["id"]]
            submitted = [a for a in attempts if a["submitted_at"] is not None]
            unfinished = next((a for a in attempts if a["submitted_at"] is None), None)
            latest = submitted[-1] if submitted else None
            quiz_rows.append(
                {
                    "id": quiz["id"],
                    "kind": quiz["kind"],
                    "title": quiz["title"],
                    "available_from": quiz["available_from"],
                    "deadline_at": quiz["deadline_at"],
                    "status": quiz_status(quiz, now),
                    "attempt_limit": quiz["attempt_limit"],
                    "attempts_used": len(attempts),
                    "unfinished_attempt_id": unfinished["id"] if unfinished else None,
                    "locked": quiz["kind"] == "post" and has_pre and not pre_submitted,
                    "discussion_available": discussion_available(quiz, now),
                    "latest_attempt": (
                        {
                            "attempt_id": latest["id"],
                            "correct_count": latest["correct_count"],
                            "total_questions": latest["total_questions"],
                            "submitted_at": latest["submitted_at"],
                        }
                        if latest
                        else None
                    ),
                }
            )
        result.append(
            {
                "id": material["id"],
                "title": material["title"],
                "section_count": counts.get(material["id"], 0),
                "quizzes": quiz_rows,
            }
        )
    return {"subject": subject, "materials": result}


def get_readable_material(material_id, auth):
    """Materi yang boleh dibaca: milik guru ini, atau terbit dan bisa diakses siswa."""
    material_response = (
        supabase_admin.table("materials")
        .select("*")
        .eq("id", material_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    )
    material = material_response.data
    if material is None:
        raise HTTPException(status_code=404, detail="Materi tidak ditemukan")
    if auth["profile"]["role"] == "teacher":
        if material["teacher_id"] != auth["user_id"] or subject_is_deleted(
            material.get("subject_id")
        ):
            raise HTTPException(status_code=404, detail="Materi tidak ditemukan")
    else:
        if subject_is_deleted(material.get("subject_id")):
            raise HTTPException(status_code=410, detail=SUBJECT_DELETED_DETAIL)
        if not material["is_published"]:
            raise HTTPException(status_code=403, detail="Materi belum dipublikasikan")
        if not student_can_access_material(material, auth["user_id"]):
            raise HTTPException(
                status_code=403, detail="Anda tidak memiliki akses ke materi ini"
            )
    return material


@app.get("/materials/{material_id}/sections")
def get_material_sections(material_id: str, auth=Depends(get_current_profile)):
    material = get_readable_material(material_id, auth)
    sections_response = (
        supabase_admin.table("material_sections")
        .select(
            "id, position, title, content, image_description, image_count, "
            "page_start, page_end"
        )
        .eq("material_id", material_id)
        .order("position")
        .execute()
    )
    sections = sections_response.data or []
    # Materi lama dan teks ketikan guru bisa masih memuat tanda butir.
    for section in sections:
        section["content"] = normalize_content(section.get("content") or "")
    source_type = material.get("source_type") or "pdf"
    return {
        "material": {
            "id": material["id"],
            "title": material["title"],
            "source_type": source_type,
            # Layar baca menampilkan pemutar audio kalau true (lihat
            # GET /materials/{id}/audio).
            # Juga true untuk video, supaya APK lama tetap menampilkan
            # pemutarnya; media_type membedakan label tombol.
            "has_audio": source_type in PLAYABLE_SOURCES
            and bool(material.get("source_path")),
            "media_type": source_type if source_type in PLAYABLE_SOURCES else None,
            # Durasi audio atau video (kolom dari migrasi 008).
            "audio_duration_seconds": material.get("audio_duration_seconds"),
        },
        "sections": sections,
        # Deskripsi untuk penanda [[gambar:...]] di isi halaman.
        "images": [public_image(row) for row in material_image_rows(material_id)],
    }


SEARCH_MIN_LENGTH = 2
SEARCH_MAX_LENGTH = 100


@app.get("/materials/{material_id}/search")
def search_material(material_id: str, q: str = "", auth=Depends(get_current_profile)):
    """Halaman yang memuat kata `q`. Satu hasil per halaman, di blok pertama yang
    cocok. Judul halaman hanya dipakai kalau isinya tidak cocok."""
    get_readable_material(material_id, auth)
    query = plain_words(q)
    needle = query.lower()
    if not SEARCH_MIN_LENGTH <= len(needle) <= SEARCH_MAX_LENGTH:
        raise HTTPException(
            status_code=400,
            detail=(
                f"Kata pencarian harus {SEARCH_MIN_LENGTH} sampai "
                f"{SEARCH_MAX_LENGTH} huruf"
            ),
        )
    sections_response = (
        supabase_admin.table("material_sections")
        .select("id, position, title, content")
        .eq("material_id", material_id)
        .order("position")
        .execute()
    )
    descriptions = {
        row["image_key"]: row.get("description")
        for row in material_image_rows(material_id)
        if not row.get("is_decorative")
    }
    results = []
    # Nomor mengikuti urutan layar baca, dan `line` menunjuk baris di isi yang
    # sama dengan jawaban GET .../sections.
    for page_index, section in enumerate(sections_response.data or []):
        title = section.get("title") or ""
        found = search_content(
            normalize_content(section.get("content") or ""), descriptions, needle
        )
        if found is None and needle in plain_words(title).lower():
            found = {
                "line": None,
                "row": None,
                "snippet": search_snippet(title, needle),
            }
        if found is not None:
            results.append(
                {
                    "section_id": section["id"],
                    "page_index": page_index,
                    "title": title,
                    **found,
                }
            )
    return {"query": query, "results": results}


# ---- Presensi
#
# Status sesi (belum dibuka, terbuka, ditutup) selalu dihitung dengan jam
# server, bukan jam HP. Alpa tidak disimpan oleh tugas terjadwal karena server
# Render bisa tidur: siswa tanpa catatan di sesi yang sudah tutup dihitung alpa
# saat data dibaca.

# Asia/Jakarta tidak memakai waktu musim panas, jadi selisih tetap cukup dan
# tidak bergantung pada data zona waktu sistem (Windows tidak punya).
JAKARTA = timezone(timedelta(hours=7), "WIB")
ATTENDANCE_STATUSES = ("hadir", "izin", "sakit", "alpa")
# Pilihan cepat waktu tutup, dihitung dari jam server saat sesi dibuat.
CLOSE_PRESET_MINUTES = {"15m": 15, "30m": 30, "1h": 60}
ClosePreset = Literal["15m", "30m", "1h", "end_of_day"]
SESSION_COLUMNS = "id, subject_id, title, opens_at, closes_at, created_at"
SESSION_NOT_FOUND = "Sesi presensi tidak ditemukan"


def server_now():
    """Jam server. Diganti di tes."""
    return datetime.now(timezone.utc)


def end_of_day(moment):
    """Pukul 23.59.59 WIB pada hari yang sama dengan `moment`."""
    return moment.astimezone(JAKARTA).replace(
        hour=23, minute=59, second=59, microsecond=0
    )


def as_aware(value):
    """Waktu tanpa zona dianggap WIB, zona sekolah."""
    if value is None:
        return None
    return value if value.tzinfo else value.replace(tzinfo=JAKARTA)


def session_state(session, now):
    if now < parse_time(session["opens_at"]):
        return "upcoming"
    if now >= parse_time(session["closes_at"]):
        return "closed"
    return "open"


def public_session(session, now):
    opens_at = parse_time(session["opens_at"])
    closes_at = parse_time(session["closes_at"])
    state = session_state(session, now)
    return {
        "id": session["id"],
        "subject_id": session["subject_id"],
        "title": session["title"],
        "opens_at": opens_at.isoformat(),
        "closes_at": closes_at.isoformat(),
        "state": state,
        # Aplikasi memuat ulang setelah detik-detik ini, tanpa membaca jam HP.
        "seconds_until_open": (
            max(0, int((opens_at - now).total_seconds()))
            if state == "upcoming"
            else None
        ),
        "seconds_until_close": (
            max(0, int((closes_at - now).total_seconds()))
            if state != "closed"
            else None
        ),
    }


def expected_in_session(member, session):
    """Siswa hanya dihitung di sesi yang tutup setelah ia bergabung."""
    joined = parse_time(member.get("joined_at"))
    return joined is None or joined < parse_time(session["closes_at"])


def effective_status(session, record, now):
    """Status catatan, atau alpa kalau sesi sudah tutup tanpa catatan. None
    berarti belum presensi di sesi yang belum tutup."""
    if record is not None:
        return record["status"]
    return "alpa" if session_state(session, now) == "closed" else None


def empty_counts():
    return {status: 0 for status in ATTENDANCE_STATUSES}


def subject_sessions(subject_id):
    """Sesi kelas, yang terbaru dibuka lebih dulu."""
    rows = (
        supabase_admin.table("attendance_sessions")
        .select(SESSION_COLUMNS)
        .eq("subject_id", subject_id)
        .execute()
    ).data or []
    return sorted(rows, key=lambda row: parse_time(row["opens_at"]), reverse=True)


def session_records(session_ids, student_id=None):
    """Catatan presensi menurut (session_id, student_id)."""
    records = {}
    for chunk in chunks(list(session_ids)):
        query = (
            supabase_admin.table("attendance_records")
            .select("session_id, student_id, status, source, marked_at")
            .in_("session_id", chunk)
        )
        if student_id is not None:
            query = query.eq("student_id", student_id)
        for row in query.execute().data or []:
            records[(row["session_id"], row["student_id"])] = row
    return records


def member_status(session, member, records, now):
    """(dihitung, status) seorang anggota di satu sesi."""
    record = records.get((session["id"], member["id"]))
    if record is None and not expected_in_session(member, session):
        return False, None
    return True, effective_status(session, record, now)


def session_counts(session, members, records, now):
    counts = {**empty_counts(), "belum": 0}
    for member in members:
        counted, status = member_status(session, member, records, now)
        if counted:
            counts[status or "belum"] += 1
    return counts


def find_session(session_id):
    session = (
        supabase_admin.table("attendance_sessions")
        .select(SESSION_COLUMNS)
        .eq("id", session_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    ).data
    if session is None:
        raise HTTPException(status_code=404, detail=SESSION_NOT_FOUND)
    return session


def get_owned_session(session_id, teacher_id):
    """Sesi di kelas milik guru ini. Kelas yang dihapus dijawab 404."""
    session = find_session(session_id)
    try:
        get_owned_subject(session["subject_id"], teacher_id)
    except HTTPException:
        raise HTTPException(status_code=404, detail=SESSION_NOT_FOUND) from None
    return session


def get_member_session(session_id, student_id):
    """Sesi di kelas yang diikuti siswa ini. Kelas yang dihapus dijawab 410."""
    session = find_session(session_id)
    get_member_subject(session["subject_id"], student_id)
    return session


def validate_session_times(opens_at, closes_at, now):
    if closes_at <= opens_at:
        raise HTTPException(
            status_code=422, detail="Waktu tutup harus setelah waktu buka"
        )
    if closes_at <= now:
        raise HTTPException(
            status_code=422, detail="Waktu tutup sudah lewat. Pilih waktu lain"
        )


def clean_title(title):
    title = " ".join(title.split())
    if not title:
        raise HTTPException(status_code=422, detail="Judul sesi wajib diisi")
    return title


def preset_close(preset, opens_at, now):
    """Waktu tutup dari pilihan cepat, dihitung dari waktu buka atau jam
    server, mana yang lebih akhir."""
    start = max(opens_at, now)
    if preset == "end_of_day":
        return end_of_day(start)
    return start + timedelta(minutes=CLOSE_PRESET_MINUTES[preset])


class AttendanceSessionCreate(BaseModel):
    title: str = Field(min_length=1, max_length=100)
    # Kosong berarti dibuka sekarang (jam server).
    opens_at: Optional[datetime] = None
    # Isi salah satu: waktu tutup sendiri, atau pilihan cepat.
    closes_at: Optional[datetime] = None
    close_preset: Optional[ClosePreset] = None


class AttendanceSessionUpdate(BaseModel):
    title: Optional[str] = Field(default=None, min_length=1, max_length=100)
    opens_at: Optional[datetime] = None
    closes_at: Optional[datetime] = None
    close_preset: Optional[ClosePreset] = None
    close_now: bool = False


class AttendanceStatusUpdate(BaseModel):
    status: Literal["hadir", "izin", "sakit", "alpa"]


@app.post("/teacher/subjects/{subject_id}/attendance/sessions")
def create_attendance_session(
    subject_id: str, data: AttendanceSessionCreate, auth=Depends(require_teacher)
):
    get_owned_subject(subject_id, auth["user_id"])
    now = server_now()
    title = clean_title(data.title)
    if (data.closes_at is None) == (data.close_preset is None):
        raise HTTPException(
            status_code=422,
            detail="Pilih waktu tutup: pilihan cepat atau atur sendiri",
        )
    opens_at = as_aware(data.opens_at) or now
    closes_at = (
        preset_close(data.close_preset, opens_at, now)
        if data.close_preset
        else as_aware(data.closes_at)
    )
    validate_session_times(opens_at, closes_at, now)
    row = (
        supabase_admin.table("attendance_sessions")
        .insert(
            {
                "subject_id": subject_id,
                "title": title,
                "opens_at": opens_at.isoformat(),
                "closes_at": closes_at.isoformat(),
                "created_by": auth["user_id"],
            }
        )
        .execute()
    ).data[0]
    # server_time: aplikasi membandingkan waktu tutup dengan jam server, bukan
    # jam HP, saat mengumumkan "ditutup pukul ...".
    return {"server_time": now.isoformat(), "session": public_session(row, now)}


@app.get("/teacher/subjects/{subject_id}/attendance/sessions")
def list_attendance_sessions(subject_id: str, auth=Depends(require_teacher)):
    get_owned_subject(subject_id, auth["user_id"])
    now = server_now()
    sessions = subject_sessions(subject_id)
    members = subject_member_rows(subject_id)
    records = session_records([row["id"] for row in sessions])
    return {
        "server_time": now.isoformat(),
        "sessions": [
            {
                **public_session(row, now),
                "counts": session_counts(row, members, records, now),
            }
            for row in sessions
        ],
    }


@app.get("/teacher/attendance/sessions/{session_id}")
def get_attendance_session(session_id: str, auth=Depends(require_teacher)):
    """Rekap satu sesi: status tiap siswa."""
    session = get_owned_session(session_id, auth["user_id"])
    now = server_now()
    members = subject_member_rows(session["subject_id"])
    records = session_records([session_id])
    students = []
    for member in members:
        counted, status = member_status(session, member, records, now)
        if not counted:
            continue
        record = records.get((session_id, member["id"]))
        students.append(
            {
                "student_id": member["id"],
                "name": member["name"],
                "status": status,
                "source": record["source"] if record else None,
                "marked_at": record["marked_at"] if record else None,
            }
        )
    return {
        "session": {
            **public_session(session, now),
            "counts": session_counts(session, members, records, now),
        },
        "students": students,
    }


@app.patch("/teacher/attendance/sessions/{session_id}")
def update_attendance_session(
    session_id: str, data: AttendanceSessionUpdate, auth=Depends(require_teacher)
):
    session = get_owned_session(session_id, auth["user_id"])
    now = server_now()
    changes = {}
    if data.title is not None:
        changes["title"] = clean_title(data.title)
    old_opens = parse_time(session["opens_at"])
    old_closes = parse_time(session["closes_at"])
    opens_at = as_aware(data.opens_at) or old_opens
    closes_at = old_closes
    if data.close_now:
        state = session_state(session, now)
        if state == "upcoming":
            raise HTTPException(
                status_code=409,
                detail="Sesi belum dibuka. Hapus sesi kalau tidak jadi dipakai",
            )
        if state == "closed":
            raise HTTPException(status_code=409, detail="Sesi sudah ditutup")
        closes_at = now
    else:
        if data.close_preset is not None:
            closes_at = preset_close(data.close_preset, opens_at, now)
        elif data.closes_at is not None:
            closes_at = as_aware(data.closes_at)
        if opens_at != old_opens or closes_at != old_closes:
            validate_session_times(opens_at, closes_at, now)
    if opens_at != old_opens:
        changes["opens_at"] = opens_at.isoformat()
    if closes_at != old_closes:
        changes["closes_at"] = closes_at.isoformat()
    if changes:
        changes["updated_at"] = now.isoformat()
        session = (
            supabase_admin.table("attendance_sessions")
            .update(changes)
            .eq("id", session_id)
            .execute()
        ).data[0]
    return {"session": public_session(session, now)}


@app.delete("/teacher/attendance/sessions/{session_id}")
def delete_attendance_session(session_id: str, auth=Depends(require_teacher)):
    session = get_owned_session(session_id, auth["user_id"])
    supabase_admin.table("attendance_records").delete().eq(
        "session_id", session_id
    ).execute()
    supabase_admin.table("attendance_sessions").delete().eq(
        "id", session_id
    ).execute()
    return {"message": "Sesi presensi dihapus", "session_id": session["id"]}


@app.put("/teacher/attendance/sessions/{session_id}/students/{student_id}")
def set_attendance_status(
    session_id: str,
    student_id: str,
    data: AttendanceStatusUpdate,
    auth=Depends(require_teacher),
):
    session = get_owned_session(session_id, auth["user_id"])
    member = next(
        (
            row
            for row in subject_member_rows(session["subject_id"])
            if row["id"] == student_id
        ),
        None,
    )
    if member is None:
        raise HTTPException(status_code=404, detail="Siswa bukan anggota kelas ini")
    now = server_now()
    record = (
        supabase_admin.table("attendance_records")
        .upsert(
            {
                "session_id": session_id,
                "student_id": student_id,
                "status": data.status,
                "source": "guru",
                "updated_by": auth["user_id"],
                "marked_at": now.isoformat(),
            },
            on_conflict="session_id,student_id",
        )
        .execute()
    ).data[0]
    return {
        "student": {
            "student_id": student_id,
            "name": member["name"],
            "status": record["status"],
            "source": record["source"],
            "marked_at": record["marked_at"],
        }
    }


@app.get("/teacher/subjects/{subject_id}/attendance/summary")
def attendance_summary(subject_id: str, auth=Depends(require_teacher)):
    """Rekap per siswa: jumlah tiap status di semua sesi kelas. Sesi yang
    belum tutup hanya dihitung kalau sudah ada catatannya."""
    get_owned_subject(subject_id, auth["user_id"])
    now = server_now()
    sessions = subject_sessions(subject_id)
    members = subject_member_rows(subject_id)
    records = session_records([row["id"] for row in sessions])
    students = []
    for member in members:
        counts = empty_counts()
        for session in sessions:
            _, status = member_status(session, member, records, now)
            if status is not None:
                counts[status] += 1
        students.append(
            {"student_id": member["id"], "name": member["name"], "counts": counts}
        )
    return {"session_count": len(sessions), "students": students}


def member_joined_at(subject_id, student_id):
    row = (
        supabase_admin.table("subject_students")
        .select("joined_at")
        .eq("subject_id", subject_id)
        .eq("student_id", student_id)
        .maybe_single()
        .execute()
        or EMPTY_RESPONSE
    ).data
    return (row or {}).get("joined_at")


@app.get("/student/subjects/{subject_id}/attendance")
def student_attendance(subject_id: str, auth=Depends(require_student)):
    """Sesi presensi kelas beserta status siswa ini, dan rekapnya."""
    student_id = auth["user_id"]
    get_member_subject(subject_id, student_id)
    now = server_now()
    me = {"id": student_id, "joined_at": member_joined_at(subject_id, student_id)}
    sessions = subject_sessions(subject_id)
    records = session_records([row["id"] for row in sessions], student_id)
    counts = empty_counts()
    items = []
    for session in sessions:
        counted, status = member_status(session, me, records, now)
        if not counted:
            continue
        if status is not None:
            counts[status] += 1
        record = records.get((session["id"], student_id))
        items.append(
            {
                **public_session(session, now),
                "status": status,
                "source": record["source"] if record else None,
                "marked_at": record["marked_at"] if record else None,
            }
        )
    return {"server_time": now.isoformat(), "counts": counts, "sessions": items}


def already_marked(session, record):
    who = " oleh guru" if record["source"] == "guru" else ""
    return HTTPException(
        status_code=409,
        detail=f"Kamu sudah tercatat {record['status']}{who} di {session['title']}",
    )


@app.post("/student/attendance/sessions/{session_id}/present")
def mark_present(session_id: str, auth=Depends(require_student)):
    student_id = auth["user_id"]
    session = get_member_session(session_id, student_id)
    now = server_now()
    state = session_state(session, now)
    if state == "upcoming":
        raise HTTPException(status_code=409, detail="Sesi presensi belum dibuka")
    if state == "closed":
        raise HTTPException(status_code=409, detail="Sesi presensi sudah ditutup")
    key = (session_id, student_id)
    existing = session_records([session_id], student_id).get(key)
    if existing is not None:
        raise already_marked(session, existing)
    try:
        record = (
            supabase_admin.table("attendance_records")
            .insert(
                {
                    "session_id": session_id,
                    "student_id": student_id,
                    "status": "hadir",
                    "source": "siswa",
                    "updated_by": student_id,
                    "marked_at": now.isoformat(),
                }
            )
            .execute()
        ).data[0]
    except APIError as error:
        # Dua ketukan bersamaan: yang kedua kena primary key.
        if getattr(error, "code", None) != "23505":
            raise
        existing = session_records([session_id], student_id).get(key)
        raise already_marked(
            session, existing or {"status": "hadir", "source": "siswa"}
        ) from None
    return {
        "session": {
            **public_session(session, now),
            "status": record["status"],
            "source": record["source"],
            "marked_at": record["marked_at"],
        }
    }


# ---- Bank materi bersama ----------------------------------------------------------
#
# Guru membagikan materi terbit ke bank sebagai salinan (snapshot): halaman,
# gambar, dan file audio/video disalin ke tabel material_bank_* dan ke
# folder bank/<entry_id>/ di Storage. Guru lain mencari, membaca, lalu
# menyalin entri ke kelasnya sebagai draf baru dengan berkasnya sendiri,
# jadi salinan bisa diubah tanpa mengubah bank dan sebaliknya. Hanya pemilik
# entri yang bisa mengubah, memperbarui isi, atau menarik entrinya.
# Migrasi 010_bank_materi.sql wajib.

BANK_IMAGES_BUCKET = "material-images"
BANK_RESULT_LIMIT = 50
BANK_SEARCH_CONTENT_CHARS = 4000
BANK_MIGRATION_MISSING = (
    "Bank materi belum siap: database belum memuat migrasi 010_bank_materi.sql. "
    "Hubungi pengelola server."
)


class BankShareRequest(BaseModel):
    material_id: str
    cp_kode: str
    kelas: int = Field(ge=1, le=12)
    title: Optional[str] = Field(default=None, max_length=200)
    description: str = Field(default="", max_length=1000)


class BankUpdateRequest(BaseModel):
    cp_kode: Optional[str] = None
    kelas: Optional[int] = Field(default=None, ge=1, le=12)
    title: Optional[str] = Field(default=None, min_length=1, max_length=200)
    description: Optional[str] = Field(default=None, max_length=1000)


class BankCopyRequest(BaseModel):
    subject_id: str


def bank_cp(cp_kode: str, kelas: int):
    """CP yang dipilih harus ada dan berlaku untuk kelas itu."""
    cp = curriculum.CP_BY_CODE.get(cp_kode)
    if cp is None:
        raise HTTPException(status_code=404, detail="Capaian Pembelajaran tidak ditemukan")
    if kelas not in cp.kelas:
        raise HTTPException(
            status_code=422,
            detail=f"CP {cp.kode} bukan untuk kelas {kelas}. Pilih elemen lain.",
        )
    return cp


def bank_missing_migration(error) -> bool:
    code = str(getattr(error, "code", "") or "")
    text = str(getattr(error, "message", "") or error).lower()
    return (
        is_missing_column(error)
        or code in ("42P01", "PGRST205")
        or ("material_bank" in text and ("does not exist" in text or "schema cache" in text))
    )


def bank_query(run):
    """Menjalankan query bank; tabel yang belum ada (migrasi 010 belum
    dijalankan) dijawab 503 dengan pesan jelas."""
    try:
        return run()
    except APIError as error:
        if bank_missing_migration(error):
            raise HTTPException(status_code=503, detail=BANK_MIGRATION_MISSING) from None
        raise


def bank_table(name):
    return supabase_admin.table(name)


def get_bank_entry(entry_id: str):
    entry = bank_query(
        lambda: (
            bank_table("material_bank_entries")
            .select("*")
            .eq("id", entry_id)
            .maybe_single()
            .execute()
            or EMPTY_RESPONSE
        ).data
    )
    if entry is None or entry.get("withdrawn_at"):
        raise HTTPException(status_code=404, detail="Materi bank tidak ditemukan")
    return entry


def get_owned_bank_entry(entry_id: str, teacher_id: str):
    entry = get_bank_entry(entry_id)
    if entry["owner_id"] != teacher_id:
        raise HTTPException(
            status_code=403,
            detail="Hanya pembuat materi ini yang bisa mengubah atau menariknya.",
        )
    return entry


def bank_owner_names(owner_ids) -> dict:
    """Nama pembuat saja, tanpa email. Nama yang berupa alamat email diganti
    "Guru APREVO"."""
    ids = sorted(set(owner_ids))
    if not ids:
        return {}
    rows = (
        supabase_admin.table("users").select("id, name").in_("id", ids).execute()
    ).data or []
    names = {}
    for row in rows:
        name = " ".join((row.get("name") or "").split())
        names[row["id"]] = name if name and "@" not in name else "Guru APREVO"
    return names


def bank_summary(entry, names, teacher_id):
    subject = curriculum.SUBJECTS.get(entry["mapel"])
    return {
        "id": entry["id"],
        "title": entry["title"],
        "description": entry.get("description") or "",
        "mapel": entry["mapel"],
        "mapel_nama": subject.nama if subject else entry["mapel"],
        "kelas": entry["kelas"],
        "cp_kode": entry["cp_kode"],
        "elemen": entry["elemen"],
        "owner_name": names.get(entry["owner_id"], "Guru APREVO"),
        "is_mine": entry["owner_id"] == teacher_id,
        "use_count": entry.get("use_count") or 0,
        "page_count": entry.get("page_count") or 0,
        "source_type": entry.get("source_type") or "pdf",
        "ai_generated": bool(entry.get("ai_generated")),
        "created_at": entry.get("created_at"),
        "updated_at": entry.get("updated_at"),
    }


def bank_search_text(title, description, cp, sections) -> str:
    content = " ".join(plain_text(s.get("content") or "") for s in sections)
    parts = [
        title,
        description,
        cp.mapel_nama,
        cp.elemen,
        cp.kode,
        " ".join(s.get("title") or "" for s in sections),
        content[:BANK_SEARCH_CONTENT_CHARS],
    ]
    return " ".join(" ".join(parts).lower().split())


def storage_extension(path: str) -> str:
    name = path.rsplit("/", 1)[-1]
    return name.rsplit(".", 1)[-1] if "." in name else "bin"


def snapshot_images(rows, prefix, copied):
    """Menyalin gambar ke `prefix`/images/ dan mengembalikan baris gambar baru
    (tanpa kolom pemilik). Path yang sudah disalin dicatat di `copied`
    [(bucket, path)] supaya bisa dibersihkan kalau langkah lain gagal."""
    images = []
    for row in rows:
        path = f"{prefix}/images/{row['image_key']}.{storage_extension(row['image_url'])}"
        supabase_admin.storage.from_(BANK_IMAGES_BUCKET).copy(row["image_url"], path)
        copied.append((BANK_IMAGES_BUCKET, path))
        images.append(
            {
                "image_key": row["image_key"],
                "page_number": row.get("page_number"),
                "image_url": path,
                "description": row.get("description"),
                "is_decorative": bool(row.get("is_decorative")),
            }
        )
    return images


def snapshot_source(source_path, prefix, copied):
    """Menyalin file audio/video asli, kalau ada."""
    if not source_path:
        return None
    path = f"{prefix}/source.{storage_extension(source_path)}"
    supabase_admin.storage.from_(MATERIAL_FILES_BUCKET).copy(source_path, path)
    copied.append((MATERIAL_FILES_BUCKET, path))
    return path


def remove_copied(copied):
    for bucket in {bucket for bucket, _ in copied}:
        try:
            remove_from_storage(bucket, [path for b, path in copied if b == bucket])
        except Exception:
            logger.exception("Gagal membersihkan salinan berkas di %s", bucket)


def material_section_rows(material_id):
    return (
        supabase_admin.table("material_sections")
        .select("position, title, content, image_count")
        .eq("material_id", material_id)
        .order("position")
        .execute()
    ).data or []


def bank_section_rows(entry_id):
    return (
        bank_table("material_bank_sections")
        .select("id, position, title, content, image_count")
        .eq("entry_id", entry_id)
        .order("position")
        .execute()
    ).data or []


def bank_image_rows(entry_id):
    rows = (
        bank_table("material_bank_images")
        .select("id, image_key, page_number, image_url, description, is_decorative")
        .eq("entry_id", entry_id)
        .execute()
    ).data or []
    return sorted(rows, key=lambda row: (row.get("page_number") or 0, row["image_key"]))


def shareable_material(material_id, teacher_id):
    """Materi sendiri yang sudah terbit, selesai diproses, dan punya halaman."""
    material = get_owned_material(material_id, teacher_id)
    if material.get("subject_id"):
        get_owned_subject(material["subject_id"], teacher_id)
    if not material.get("is_published"):
        raise HTTPException(
            status_code=409,
            detail="Terbitkan materi ini dulu sebelum membagikannya ke bank materi.",
        )
    if (material.get("conversion_status") or "ready") != "ready":
        raise HTTPException(status_code=409, detail="Materi ini belum selesai diproses.")
    sections = material_section_rows(material_id)
    if not sections:
        raise HTTPException(status_code=409, detail="Materi ini belum punya halaman.")
    return material, sections


def store_bank_content(entry_id, sections, images):
    if sections:
        bank_table("material_bank_sections").insert(
            [
                {
                    "entry_id": entry_id,
                    "position": position,
                    "title": section.get("title") or "",
                    "content": section.get("content") or "",
                    "image_count": section.get("image_count") or 0,
                }
                for position, section in enumerate(sections, start=1)
            ]
        ).execute()
    if images:
        bank_table("material_bank_images").insert(
            [{**image, "entry_id": entry_id} for image in images]
        ).execute()


def clear_bank_content(entry):
    """Menghapus isi snapshot (baris dan berkas) satu entri."""
    images = bank_image_rows(entry["id"])
    remove_from_storage(
        BANK_IMAGES_BUCKET, [row["image_url"] for row in images if row.get("image_url")]
    )
    if entry.get("source_path"):
        remove_from_storage(MATERIAL_FILES_BUCKET, [entry["source_path"]])
    bank_table("material_bank_images").delete().eq("entry_id", entry["id"]).execute()
    bank_table("material_bank_sections").delete().eq("entry_id", entry["id"]).execute()


def snapshot_material(entry_id, material, sections):
    """Menyalin isi materi ke entri bank. Berkas yang sudah tersalin
    dibersihkan kalau ada langkah yang gagal."""
    copied: list = []
    prefix = f"bank/{entry_id}"
    try:
        images = snapshot_images(material_image_rows(material["id"]), prefix, copied)
        source_path = snapshot_source(material.get("source_path"), prefix, copied)
        store_bank_content(entry_id, sections, images)
    except Exception:
        remove_copied(copied)
        bank_table("material_bank_images").delete().eq("entry_id", entry_id).execute()
        bank_table("material_bank_sections").delete().eq("entry_id", entry_id).execute()
        raise
    return source_path


def now_iso():
    return datetime.now(timezone.utc).isoformat()


@app.post("/teacher/bank", status_code=201)
def share_to_bank(data: BankShareRequest, auth=Depends(require_teacher)):
    teacher_id = auth["user_id"]
    material, sections = shareable_material(data.material_id, teacher_id)
    cp = bank_cp(data.cp_kode, data.kelas)
    title = " ".join((data.title or "").split()) or material["title"]
    description = " ".join(data.description.split())
    active = bank_query(
        lambda: (
            bank_table("material_bank_entries")
            .select("id")
            .eq("source_material_id", material["id"])
            .is_("withdrawn_at", "null")
            .execute()
        ).data
        or []
    )
    if active:
        raise HTTPException(
            status_code=409,
            detail=(
                "Materi ini sudah ada di bank materi. Buka bank materi untuk "
                "memperbarui isinya."
            ),
        )
    entry = (
        bank_table("material_bank_entries")
        .insert(
            {
                "owner_id": teacher_id,
                "source_material_id": material["id"],
                "title": title,
                "description": description,
                "mapel": cp.mapel,
                "kelas": data.kelas,
                "cp_kode": cp.kode,
                "elemen": cp.elemen,
                "source_type": material.get("source_type") or "pdf",
                "source_path": None,
                "audio_duration_seconds": material.get("audio_duration_seconds"),
                "ai_generated": bool(material.get("ai_generated")),
                "page_count": len(sections),
                "search_text": bank_search_text(title, description, cp, sections),
                "use_count": 0,
                "withdrawn_at": None,
            }
        )
        .execute()
    ).data[0]
    try:
        source_path = snapshot_material(entry["id"], material, sections)
    except Exception as error:
        logger.exception("Gagal menyalin materi %s ke bank", material["id"])
        bank_table("material_bank_entries").delete().eq("id", entry["id"]).execute()
        raise HTTPException(
            status_code=500, detail="Materi belum masuk bank materi. Coba lagi."
        ) from error
    if source_path:
        entry = (
            bank_table("material_bank_entries")
            .update({"source_path": source_path})
            .eq("id", entry["id"])
            .execute()
        ).data[0]
    return {"entry": bank_summary(entry, bank_owner_names([teacher_id]), teacher_id)}


@app.get("/teacher/bank")
def search_bank(
    mapel: Optional[str] = None,
    kelas: Optional[int] = Query(None, ge=1, le=12),
    elemen: Optional[str] = None,
    q: Optional[str] = Query(None, max_length=200),
    mine: bool = False,
    auth=Depends(require_teacher),
):
    """Materi di bank, disaring mata pelajaran, kelas, elemen CP, dan kata
    kunci (semua kata harus ada di judul, deskripsi, elemen, atau isi).
    Urut dari yang paling sering dipakai, lalu yang terbaru."""
    teacher_id = auth["user_id"]

    def run():
        query = (
            bank_table("material_bank_entries").select("*").is_("withdrawn_at", "null")
        )
        if mapel:
            query = query.eq("mapel", mapel)
        if kelas:
            query = query.eq("kelas", kelas)
        if mine:
            query = query.eq("owner_id", teacher_id)
        return query.execute().data or []

    rows = bank_query(run)
    wanted_element = " ".join((elemen or "").split()).lower()
    words = (q or "").lower().split()
    rows = [
        row
        for row in rows
        if (not wanted_element or row["elemen"].lower() == wanted_element)
        and all(word in (row.get("search_text") or "") for word in words)
    ]
    rows.sort(key=lambda row: str(row.get("updated_at") or ""), reverse=True)
    rows.sort(key=lambda row: row.get("use_count") or 0, reverse=True)
    total = len(rows)
    rows = rows[:BANK_RESULT_LIMIT]
    names = bank_owner_names(row["owner_id"] for row in rows)
    return {
        "total": total,
        "entries": [bank_summary(row, names, teacher_id) for row in rows],
    }


@app.get("/teacher/bank/{entry_id}")
def read_bank_entry(entry_id: str, auth=Depends(require_teacher)):
    entry = get_bank_entry(entry_id)
    sections = bank_section_rows(entry_id)
    for section in sections:
        section["content"] = normalize_content(section.get("content") or "")
    return {
        "entry": bank_summary(entry, bank_owner_names([entry["owner_id"]]), auth["user_id"]),
        "sections": sections,
        "images": [public_image(row) for row in bank_image_rows(entry_id)],
    }


@app.patch("/teacher/bank/{entry_id}")
def update_bank_entry(entry_id: str, data: BankUpdateRequest, auth=Depends(require_teacher)):
    teacher_id = auth["user_id"]
    entry = get_owned_bank_entry(entry_id, teacher_id)
    kelas = data.kelas or entry["kelas"]
    cp = bank_cp(data.cp_kode or entry["cp_kode"], kelas)
    title = " ".join((data.title or entry["title"]).split())
    description = (
        " ".join(data.description.split())
        if data.description is not None
        else entry.get("description") or ""
    )
    sections = bank_section_rows(entry_id)
    updated = (
        bank_table("material_bank_entries")
        .update(
            {
                "title": title,
                "description": description,
                "mapel": cp.mapel,
                "kelas": kelas,
                "cp_kode": cp.kode,
                "elemen": cp.elemen,
                "search_text": bank_search_text(title, description, cp, sections),
                "updated_at": now_iso(),
            }
        )
        .eq("id", entry_id)
        .execute()
    ).data[0]
    return {"entry": bank_summary(updated, bank_owner_names([teacher_id]), teacher_id)}


@app.post("/teacher/bank/{entry_id}/refresh")
def refresh_bank_entry(entry_id: str, auth=Depends(require_teacher)):
    """Mengganti isi entri dengan isi terbaru materi asalnya."""
    teacher_id = auth["user_id"]
    entry = get_owned_bank_entry(entry_id, teacher_id)
    if not entry.get("source_material_id"):
        raise HTTPException(
            status_code=409,
            detail="Materi asal sudah dihapus, jadi isinya tidak bisa diperbarui.",
        )
    material, sections = shareable_material(entry["source_material_id"], teacher_id)
    clear_bank_content(entry)
    try:
        source_path = snapshot_material(entry_id, material, sections)
    except Exception as error:
        logger.exception("Gagal memperbarui isi bank %s", entry_id)
        bank_table("material_bank_entries").update(
            {"source_path": None, "page_count": 0}
        ).eq("id", entry_id).execute()
        raise HTTPException(
            status_code=500, detail="Isi materi bank belum diperbarui. Coba lagi."
        ) from error
    changes = {
        "source_path": source_path,
        "source_type": material.get("source_type") or "pdf",
        "audio_duration_seconds": material.get("audio_duration_seconds"),
        "ai_generated": bool(material.get("ai_generated")),
        "page_count": len(sections),
        "updated_at": now_iso(),
    }
    cp = curriculum.CP_BY_CODE.get(entry["cp_kode"])
    if cp is not None:
        changes["search_text"] = bank_search_text(
            entry["title"], entry.get("description") or "", cp, sections
        )
    updated = (
        bank_table("material_bank_entries").update(changes).eq("id", entry_id).execute()
    ).data[0]
    return {"entry": bank_summary(updated, bank_owner_names([teacher_id]), teacher_id)}


@app.delete("/teacher/bank/{entry_id}")
def withdraw_bank_entry(entry_id: str, auth=Depends(require_teacher)):
    """Menarik entri dari bank. Isi snapshot dihapus; materi asal dan salinan
    yang sudah dibuat guru lain tidak berubah."""
    entry = get_owned_bank_entry(entry_id, auth["user_id"])
    bank_table("material_bank_entries").update({"withdrawn_at": now_iso()}).eq(
        "id", entry_id
    ).execute()
    try:
        clear_bank_content(entry)
        bank_table("material_bank_entries").update({"source_path": None}).eq(
            "id", entry_id
        ).execute()
    except Exception:
        # Entri sudah tidak tampil; sisa berkas tidak mengganggu guru.
        logger.exception("Isi bank %s belum terhapus sepenuhnya", entry_id)
    return {
        "message": "Materi ditarik dari bank",
        "entry_id": entry_id,
        "title": entry["title"],
    }


@app.post("/teacher/bank/{entry_id}/copy", status_code=201)
def copy_bank_entry(entry_id: str, data: BankCopyRequest, auth=Depends(require_teacher)):
    """Menyalin entri bank ke kelas sendiri sebagai materi draf baru dengan
    halaman, gambar, dan berkas sendiri."""
    teacher_id = auth["user_id"]
    entry = get_bank_entry(entry_id)
    get_owned_subject(data.subject_id, teacher_id)
    sections = bank_section_rows(entry_id)
    if not sections:
        raise HTTPException(status_code=409, detail="Materi bank ini tidak punya halaman.")
    material = (
        supabase_admin.table("materials")
        .insert(
            {
                "title": entry["title"],
                "file_url": "",
                "teacher_id": teacher_id,
                "subject_id": data.subject_id,
                "is_published": False,
                "source_type": entry.get("source_type") or "pdf",
                "conversion_status": "ready",
                "conversion_step": None,
                "audio_duration_seconds": entry.get("audio_duration_seconds"),
                "curriculum_cp_kode": entry["cp_kode"],
                "ai_generated": bool(entry.get("ai_generated")),
                "copied_from_bank_id": entry_id,
            }
        )
        .execute()
    ).data[0]
    copied: list = []
    prefix = f"{teacher_id}/{material['id']}"
    try:
        images = snapshot_images(bank_image_rows(entry_id), prefix, copied)
        source_path = snapshot_source(entry.get("source_path"), prefix, copied)
        supabase_admin.table("material_sections").insert(
            [
                {
                    "material_id": material["id"],
                    "position": section["position"],
                    "title": section["title"],
                    "content": section["content"],
                    "image_count": section.get("image_count") or 0,
                    "page_start": section["position"],
                    "page_end": section["position"],
                }
                for section in sections
            ]
        ).execute()
        if images:
            supabase_admin.table("material_images").insert(
                [
                    {**image, "material_id": material["id"], "audio_url": None}
                    for image in images
                ]
            ).execute()
        if source_path:
            supabase_admin.table("materials").update({"source_path": source_path}).eq(
                "id", material["id"]
            ).execute()
            material["source_path"] = source_path
    except Exception as error:
        logger.exception("Gagal menyalin bank %s ke kelas", entry_id)
        remove_copied(copied)
        delete_rows("material_images", "material_id", [material["id"]], ())
        delete_rows("material_sections", "material_id", [material["id"]], ())
        delete_rows("materials", "id", [material["id"]], ())
        raise HTTPException(
            status_code=500, detail="Materi belum tersalin ke kelasmu. Coba lagi."
        ) from error
    # Baca lalu tulis: dua salinan yang benar-benar bersamaan bisa terhitung
    # satu. Untuk angka "dipakai N kali" itu tidak masalah.
    fresh = get_bank_entry(entry_id)
    bank_table("material_bank_entries").update(
        {"use_count": (fresh.get("use_count") or 0) + 1}
    ).eq("id", entry_id).execute()
    return {
        "material": {
            **material,
            "section_count": len(sections),
            "conversion": material_conversion(material),
        },
        "entry_id": entry_id,
    }


# ---- Chat AI siswa (teks dan suara) ------------------------------------------------
#
# Siswa bertanya tentang materi yang sedang dibaca, lewat teks atau rekaman
# suara; Gemini menjawab dari isi materi itu, atau konsep dasarnya (ai_chat.py). Riwayat
# disimpan di chat_history per siswa per materi dan dipakai sebagai konteks
# pesan berikutnya serta untuk insight guru. Migrasi 011_chat_insight.sql
# wajib.

CHAT_DAILY_LIMIT = 30
CHAT_MAX_AUDIO_BYTES = 10 * 1024 * 1024
# Jenis audio yang diterima, dan nama yang dipakai saat dikirim ke Gemini.
CHAT_AUDIO_TYPES = {
    "audio/wav": "audio/wav",
    "audio/x-wav": "audio/wav",
    "audio/wave": "audio/wav",
    "audio/webm": "audio/webm",
    "audio/ogg": "audio/ogg",
    "audio/mpeg": "audio/mp3",
    "audio/mp3": "audio/mp3",
    "audio/mp4": "audio/mp4",
    "audio/m4a": "audio/mp4",
    "audio/x-m4a": "audio/mp4",
    "audio/aac": "audio/aac",
}
CHAT_AUDIO_EXTENSIONS = {
    ".wav": "audio/wav",
    ".webm": "audio/webm",
    ".ogg": "audio/ogg",
    ".mp3": "audio/mpeg",
    ".m4a": "audio/mp4",
    ".aac": "audio/aac",
}
CHAT_LIMIT_DETAIL = (
    "Kamu sudah bertanya {limit} kali hari ini. Istirahat dulu, ya. Besok kamu "
    "bisa bertanya lagi, atau tanyakan ke gurumu."
)
CHAT_MIGRATION_MISSING = (
    "Chat AI belum siap: database belum memuat migrasi "
    "011_chat_insight.sql. Hubungi pengelola server."
)
CHAT_QUOTA_DETAIL = "Kuota AI sedang penuh. Coba lagi 1 menit lagi."
CHAT_FAILED_DETAIL = "AI belum bisa menjawab sekarang. Coba lagi sebentar lagi."
CHAT_NOT_HEARD_DETAIL = (
    "Suaramu belum terdengar. Coba rekam lagi lebih dekat ke HP, atau ketik "
    "pertanyaanmu."
)
# Rekaman WAV yang lebih pendek dari ini, atau yang puncak suaranya di bawah
# ambang (dari 32767, sekitar -44 dBFS), tidak dikirim ke Gemini.
CHAT_MIN_AUDIO_SECONDS = 0.5
CHAT_SILENCE_PEAK = 200
# Gemini sesekali menjawab 500/503 (model sedang penuh). Dicoba sekali lagi.
CHAT_GEMINI_RETRY_CODES = {500, 503, 504}
CHAT_GEMINI_RETRY_DELAY = 1.0


class ChatRequest(BaseModel):
    question_text: str = Field(min_length=1, max_length=ai_chat.MAX_QUESTION_LENGTH)


def chat_query(run):
    try:
        return run()
    except APIError as error:
        code = str(getattr(error, "code", "") or "")
        text = str(getattr(error, "message", "") or error).lower()
        if is_missing_column(error) or code in ("42P01", "PGRST205") or (
            "chat_history" in text and ("does not exist" in text or "schema cache" in text)
        ):
            raise HTTPException(status_code=503, detail=CHAT_MIGRATION_MISSING) from None
        raise


def wib_day_start(now=None):
    moment = (now or server_now()).astimezone(JAKARTA)
    return moment.replace(hour=0, minute=0, second=0, microsecond=0)


def chat_order(row):
    """Urutan waktu pesan. Dibandingkan sebagai waktu, bukan teks:
    "...00+00:00" dan "...00.001+00:00" salah urut kalau dibandingkan teks."""
    created = row.get("created_at")
    return parse_time(created) if created else datetime.min.replace(tzinfo=timezone.utc)


def chat_used_today(student_id, now=None) -> int:
    """Pertanyaan siswa ini sejak pukul 00.00 WIB.

    Batas hari dibandingkan di Python dengan parse_time, bukan hanya lewat
    filter waktu di database: kolom created_at yang dibuat manual sebelum
    migrasi 011 bisa saja tanpa zona waktu. Filter database hanya mempersempit
    (mulai satu hari sebelumnya)."""
    start = wib_day_start(now)
    rough = (start - timedelta(days=1)).astimezone(timezone.utc).isoformat()
    rows = chat_query(
        lambda: (
            supabase_admin.table("chat_history")
            .select("id, created_at")
            .eq("user_id", student_id)
            .eq("role", "user")
            .gte("created_at", rough)
            .execute()
        ).data
        or []
    )
    return sum(
        1
        for row in rows
        if row.get("created_at") and parse_time(row["created_at"]) >= start
    )


def open_quiz_questions(material_id, now=None) -> list:
    """Soal kuis materi ini yang pembahasannya belum terbuka (tenggat belum
    lewat), beserta teks kunci jawabannya. Hanya dipakai di server."""
    quizzes = [
        quiz
        for quiz in quizzes_by_material([material_id])[material_id]
        if not discussion_available(quiz, now)
    ]
    if not quizzes:
        return []
    questions = (
        supabase_admin.table("questions")
        .select("id, type, question, correct_answer")
        .in_("quiz_id", [quiz["id"] for quiz in quizzes])
        .execute()
    ).data or []
    ids = [q["id"] for q in questions]
    options, answers = {}, {}
    if ids:
        for row in (
            supabase_admin.table("question_options")
            .select("question_id, text, is_correct")
            .in_("question_id", ids)
            .execute()
        ).data or []:
            if row.get("is_correct"):
                options.setdefault(row["question_id"], []).append(row["text"])
        for row in (
            supabase_admin.table("question_answers")
            .select("question_id, answer")
            .in_("question_id", ids)
            .execute()
        ).data or []:
            answers.setdefault(row["question_id"], []).append(row["answer"])
    result = []
    for q in questions:
        keys = options.get(q["id"], []) + answers.get(q["id"], [])
        if q["type"] == "text":
            # Isian singkat boleh punya beberapa jawaban dipisah titik koma.
            keys = [part for key in keys for part in str(key).split(";")]
        result.append(
            ai_chat.OpenQuestion(
                text=q.get("question") or "",
                keys=[k.strip() for k in keys if str(k).strip()],
                true_false=q["type"] == "true_false",
            )
        )
    return result


def start_chat(material_id, auth):
    """Pemeriksaan bersama chat teks dan suara. Mengembalikan materi, konteks
    untuk ai_chat, soal kuis yang masih berjalan, dan jumlah pertanyaan hari
    ini."""
    student_id = auth["user_id"]
    material = get_readable_material(material_id, auth)
    require_gemini()
    used = chat_used_today(student_id)
    if used >= CHAT_DAILY_LIMIT:
        raise HTTPException(
            status_code=429, detail=CHAT_LIMIT_DETAIL.format(limit=CHAT_DAILY_LIMIT)
        )
    sections = (
        supabase_admin.table("material_sections")
        .select("position, title, content")
        .eq("material_id", material_id)
        .order("position")
        .execute()
    ).data or []
    if not sections:
        raise HTTPException(status_code=409, detail="Materi ini belum punya halaman.")
    history = chat_query(
        lambda: (
            supabase_admin.table("chat_history")
            .select("role, content, created_at")
            .eq("user_id", student_id)
            .eq("material_id", material_id)
            .execute()
        ).data
        or []
    )
    history.sort(key=chat_order)
    open_questions = open_quiz_questions(material_id)
    context = {
        "material_title": material["title"],
        # Nama kelas ("7A Matematika") membantu Gemini menilai mata pelajaran
        # dan jenjang untuk pertanyaan konsep dasar di luar materi.
        "subject_name": subject_name(material.get("subject_id")),
        "material_text": "\n\n".join(
            f"Halaman {s['position']}: {s.get('title') or ''}\n"
            f"{plain_text(s.get('content') or '')}"
            for s in sections
        ),
        # Dibersihkan dan dibatasi oleh ai_chat.history_turns.
        "history": history,
        "open_questions": open_questions,
    }
    return material, context, open_questions, used


def gemini_error_code(error: Exception):
    """Kode HTTP dari error google-genai (APIError.code), kalau ada."""
    code = getattr(error, "code", None)
    return code if isinstance(code, int) else None


def chat_error_summary(error: Exception) -> str:
    """Pesan error untuk log: satu baris, paling banyak 300 huruf, tanpa kunci
    Gemini. Tidak pernah berisi isi audio."""
    text = " ".join(str(getattr(error, "message", None) or error).split())
    key = os.environ.get("GEMINI_API_KEY")
    if key:
        text = text.replace(key, "[kunci]")
    return text[:300]


def run_chat(material_id, call, *, voice=False, audio_type=None, audio_bytes=None):
    """Memanggil Gemini. 500/503/504 dicoba sekali lagi. Kuota penuh (429)
    menjadi 429 dengan pesan "coba 1 menit lagi", error lain 502. Alasan gagal
    dicatat di log tanpa isi audio atau token."""
    for attempt in (1, 2):
        try:
            return call()
        except GeminiKeyMissing:
            raise HTTPException(status_code=503, detail=GEMINI_KEY_MISSING_DETAIL) from None
        except Exception as error:
            code = gemini_error_code(error)
            logger.warning(
                "CHAT_GAGAL materi=%s jalur=%s percobaan=%d jenis=%s kode=%s "
                "status=%s model=%s audio=%s byte=%s pesan=%s",
                material_id,
                "suara" if voice else "teks",
                attempt,
                type(error).__name__,
                code,
                getattr(error, "status", None),
                gemini_model(),
                audio_type,
                audio_bytes,
                chat_error_summary(error),
            )
            if code == 429 or is_rate_limited(error):
                raise HTTPException(
                    status_code=429,
                    detail=CHAT_QUOTA_DETAIL,
                    headers={"Retry-After": "60"},
                ) from None
            if attempt == 1 and code in CHAT_GEMINI_RETRY_CODES:
                time.sleep(CHAT_GEMINI_RETRY_DELAY)
                continue
            raise HTTPException(status_code=502, detail=CHAT_FAILED_DETAIL) from None


def wav_problem(data: bytes) -> str | None:
    """Rekaman WAV yang jelas tidak berisi suara: "pendek" atau "hening".
    WAV yang tidak bisa dibaca di sini tetap dikirim ke Gemini (None)."""
    try:
        with wave.open(io.BytesIO(data)) as clip:
            rate = clip.getframerate()
            width = clip.getsampwidth()
            frames = clip.getnframes()
            pcm = clip.readframes(frames)
    except (wave.Error, EOFError, ValueError):
        return None
    if not frames or not rate:
        # Header tanpa jumlah frame (penulis WAV yang tidak menutup file):
        # tidak bisa dinilai, kecuali memang hampir tanpa data.
        return "pendek" if len(data) <= 64 else None
    if frames / rate < CHAT_MIN_AUDIO_SECONDS:
        return "pendek"
    if width == 2 and pcm:
        samples = array.array("h")
        samples.frombytes(pcm[: len(pcm) // 2 * 2])
        if sys.byteorder == "big":
            samples.byteswap()
        if samples and max(max(samples), -min(samples)) < CHAT_SILENCE_PEAK:
            return "hening"
    return None


def finish_chat(material, student_id, result, open_questions, used, voice):
    """Menahan jawaban yang membocorkan kunci kuis, menyimpan riwayat, dan
    menyusun jawaban endpoint."""
    answer = result.answer
    blocked = bool(result.question) and ai_chat.leaks_answer(
        result.question, answer, open_questions
    )
    if blocked:
        answer = ai_chat.BLOCKED_ANSWER
    now = server_now()
    base = {
        "user_id": student_id,
        "material_id": material["id"],
        "subject_id": material.get("subject_id"),
        "is_voice": voice,
    }
    chat_query(
        lambda: supabase_admin.table("chat_history")
        .insert(
            [
                {
                    **base,
                    "role": "user",
                    "content": result.question or ai_chat.VOICE_PLACEHOLDER,
                    "blocked": False,
                    "created_at": now.isoformat(),
                },
                {
                    **base,
                    "role": "assistant",
                    "content": answer,
                    "blocked": blocked,
                    "created_at": (now + timedelta(milliseconds=1)).isoformat(),
                },
            ]
        )
        .execute()
    )
    # Dihitung ulang setelah disimpan, supaya sama dengan yang dilihat di
    # riwayat. Kalau hitungan belum memuat pertanyaan ini, pakai hitungan awal
    # ditambah satu.
    try:
        counted = chat_used_today(student_id)
    except Exception:
        logger.exception("CHAT_HITUNG_GAGAL siswa %s", student_id)
        counted = 0
    if counted < used + 1:
        logger.warning(
            "CHAT_HITUNG_TIDAK_COCOK siswa=%s sebelum=%d sesudah=%d",
            student_id,
            used,
            counted,
        )
    return {
        "answer": answer,
        "question": result.question,
        "blocked": blocked,
        "remaining_today": max(CHAT_DAILY_LIMIT - max(counted, used + 1), 0),
        "daily_limit": CHAT_DAILY_LIMIT,
    }


@app.post("/student/materials/{material_id}/chat-text")
def chat_text(material_id: str, req: ChatRequest, auth=Depends(require_student)):
    """Chat berbasis teks."""
    question = " ".join(req.question_text.split())
    if not question:
        raise HTTPException(status_code=422, detail="Pertanyaan belum diisi.")
    material, context, open_questions, used = start_chat(material_id, auth)
    result = run_chat(material_id, lambda: ai_chat.ask_text(question, **context))
    return finish_chat(material, auth["user_id"], result, open_questions, used, voice=False)


def chat_audio_type(audio: UploadFile) -> str | None:
    content_type = (audio.content_type or "").split(";")[0].strip().lower()
    if content_type in CHAT_AUDIO_TYPES:
        return CHAT_AUDIO_TYPES[content_type]
    guessed = CHAT_AUDIO_EXTENSIONS.get(Path(audio.filename or "").suffix.lower())
    return CHAT_AUDIO_TYPES.get(guessed) if guessed else None


@app.post("/student/materials/{material_id}/chat-voice")
def chat_voice(
    material_id: str,
    audio: Optional[UploadFile] = File(None),
    auth=Depends(require_student),
):
    """Chat berbasis suara: rekaman pertanyaan dikirim ke Gemini, yang
    mengembalikan transkrip dan jawabannya."""
    material, context, open_questions, used = start_chat(material_id, auth)
    if audio is None:
        raise HTTPException(status_code=422, detail="Rekaman suara belum dikirim.")
    mime_type = chat_audio_type(audio)
    if mime_type is None:
        raise HTTPException(
            status_code=415,
            detail="Format rekaman tidak dikenali. Gunakan WAV, WEBM, OGG, MP3, atau M4A.",
        )
    data = audio.file.read(CHAT_MAX_AUDIO_BYTES + 1)
    if not data:
        raise HTTPException(status_code=422, detail=CHAT_NOT_HEARD_DETAIL)
    if len(data) > CHAT_MAX_AUDIO_BYTES:
        raise HTTPException(
            status_code=413, detail="Rekaman terlalu panjang. Coba pertanyaan yang lebih singkat."
        )
    if mime_type == "audio/wav":
        problem = wav_problem(data)
        if problem:
            logger.info(
                "CHAT_SUARA_DITOLAK materi=%s alasan=%s byte=%d",
                material_id,
                problem,
                len(data),
            )
            raise HTTPException(status_code=422, detail=CHAT_NOT_HEARD_DETAIL)
    result = run_chat(
        material_id,
        lambda: ai_chat.ask_voice(data, mime_type, **context),
        voice=True,
        audio_type=mime_type,
        audio_bytes=len(data),
    )
    if not result.question and result.answer == ai_chat.NOT_HEARD:
        # Gemini tidak menangkap pertanyaan: tidak disimpan dan tidak
        # mengurangi jatah.
        logger.info("CHAT_SUARA_TIDAK_TERDENGAR materi=%s byte=%d", material_id, len(data))
        raise HTTPException(status_code=422, detail=CHAT_NOT_HEARD_DETAIL)
    return finish_chat(material, auth["user_id"], result, open_questions, used, voice=True)


CHAT_HISTORY_LIMIT = 50


@app.get("/student/materials/{material_id}/chat")
def chat_history(material_id: str, auth=Depends(require_student)):
    """Riwayat chat siswa ini untuk satu materi, urut lama ke baru (paling
    banyak 50 pesan terakhir), dan sisa jatah hari ini."""
    student_id = auth["user_id"]
    get_readable_material(material_id, auth)
    rows = chat_query(
        lambda: (
            supabase_admin.table("chat_history")
            .select("id, role, content, blocked, is_voice, created_at")
            .eq("user_id", student_id)
            .eq("material_id", material_id)
            .execute()
        ).data
        or []
    )
    rows.sort(key=chat_order)
    used = chat_used_today(student_id)
    return {
        "messages": [
            {
                "id": row.get("id"),
                "role": "assistant" if row.get("role") == "assistant" else "user",
                "content": (
                    "Pertanyaan suara"
                    if row.get("content") == ai_chat.VOICE_PLACEHOLDER
                    else row.get("content") or ""
                ),
                "blocked": bool(row.get("blocked")),
                "is_voice": bool(row.get("is_voice")),
                "created_at": row.get("created_at"),
            }
            for row in rows[-CHAT_HISTORY_LIMIT:]
        ],
        "remaining_today": max(CHAT_DAILY_LIMIT - used, 0),
        "daily_limit": CHAT_DAILY_LIMIT,
    }


# ---- Insight AI untuk guru -----------------------------------------------------------
#
# Ringkasan progres kelas atau satu siswa dari Gemini (ai_insight.py), dibuat
# di latar belakang dan dipantau aplikasi lewat GET. Hasilnya disimpan di
# ai_insights beserta tanggalnya, jadi bisa dibaca lagi dan dibuat ulang.
# Migrasi 011_chat_insight.sql wajib.

INSIGHT_JOBS: dict = {}
INSIGHT_JOBS_LOCK = threading.Lock()
INSIGHT_TOP_QUESTIONS = 3
INSIGHT_TOP_QUESTIONS_ASKED = 8
INSIGHT_MIGRATION_MISSING = (
    "Insight AI belum siap: database belum memuat migrasi "
    "011_chat_insight.sql. Hubungi pengelola server."
)
INSIGHT_FAILED_DETAIL = "Insight belum bisa dibuat. Coba lagi beberapa saat lagi."


class InsightRequest(BaseModel):
    student_id: Optional[str] = None


def insight_query(run):
    try:
        return run()
    except APIError as error:
        code = str(getattr(error, "code", "") or "")
        text = str(getattr(error, "message", "") or error).lower()
        if is_missing_column(error) or code in ("42P01", "PGRST205") or (
            "ai_insights" in text and ("does not exist" in text or "schema cache" in text)
        ):
            raise HTTPException(status_code=503, detail=INSIGHT_MIGRATION_MISSING) from None
        raise


def quiz_question_rows(quiz_id):
    return (
        supabase_admin.table("questions")
        .select("id, question")
        .eq("quiz_id", quiz_id)
        .execute()
    ).data or []


def wrong_answer_counts(attempt_ids):
    """(salah, dijawab) per question_id dari percobaan `attempt_ids`."""
    counts = {}
    for chunk in chunks(list(attempt_ids)):
        rows = (
            supabase_admin.table("answers")
            .select("attempt_id, question_id, is_correct")
            .in_("attempt_id", chunk)
            .execute()
        ).data or []
        for row in rows:
            wrong, answered = counts.get(row["question_id"], (0, 0))
            counts[row["question_id"]] = (
                wrong + (0 if row.get("is_correct") else 1),
                answered + 1,
            )
    return counts


def frequent_chat_questions(student_id, material_numbers):
    """Pertanyaan siswa ke chat AI yang paling sering per materi, tanpa nama
    penanya. Pertanyaan suara tanpa transkrip dilewati."""
    material_ids = list(material_numbers)
    if not material_ids:
        return []
    rows = []
    try:
        for chunk in chunks(material_ids):
            query = (
                supabase_admin.table("chat_history")
                .select("material_id, content")
                .eq("role", "user")
                .in_("material_id", chunk)
            )
            if student_id:
                query = query.eq("user_id", student_id)
            rows += query.execute().data or []
    except APIError:
        # Tanpa tabel chat_history, insight tetap dibuat dari nilai dan presensi.
        return []
    grouped = {}
    for row in rows:
        text = " ".join(str(row.get("content") or "").split())
        if not text or text == ai_chat.VOICE_PLACEHOLDER:
            continue
        key = (row["material_id"], ai_chat.normalize(text).strip(" ?.!"))
        entry = grouped.setdefault(
            key,
            {
                "materi": material_numbers.get(row["material_id"]),
                "pertanyaan": text[:200],
                "jumlah": 0,
            },
        )
        entry["jumlah"] += 1
    ranked = sorted(grouped.values(), key=lambda e: e["jumlah"], reverse=True)
    return [e for e in ranked if e["materi"] is not None][:INSIGHT_TOP_QUESTIONS_ASKED]


def build_insight_data(subject, student_id=None) -> ai_insight.InsightData:
    subject_id = subject["id"]
    members = subject_member_rows(subject_id)
    if student_id:
        members = [m for m in members if m["id"] == student_id]
        if not members:
            raise HTTPException(status_code=404, detail="Siswa bukan anggota kelas ini")
    materials, quizzes = subject_quiz_materials(subject_id)
    member_ids = [m["id"] for m in members]
    attempts = submitted_attempts(quiz_ids_of(materials, quizzes), member_ids)
    if not attempts:
        raise HTTPException(
            status_code=409,
            detail=(
                "Belum ada pre-test atau post-test yang dikumpulkan, jadi "
                "insight belum bisa dibuat."
            ),
        )
    firsts = ai_insight.first_names([m["name"] for m in members])
    students = {}
    for index, (member, first) in enumerate(zip(members, firsts), start=1):
        code = f"S{index}"
        students[code] = ai_insight.StudentRef(
            code=code, student_id=member["id"], name=member["name"], first_name=first
        )
    by_id = {s.student_id: s for s in students.values()}

    pages = section_counts([m["id"] for m in materials])
    material_refs, material_payload = {}, []
    gains = {m["id"]: [] for m in members}
    rows_by_student = {m["id"]: [] for m in members}
    for number, material in enumerate(materials, start=1):
        ref = ai_insight.MaterialRef(
            number=number,
            material_id=material["id"],
            title=material["title"],
            page_count=pages.get(material["id"], 0),
        )
        material_refs[number] = ref
        missed = []
        for quiz in quizzes[material["id"]]:
            kind = quiz["kind"]
            questions = quiz_question_rows(quiz["id"])
            chosen = []
            for member in members:
                group = attempts.get((quiz["id"], member["id"]))
                if group:
                    chosen.append((group[0] if kind == "pre" else group[-1])["id"])
            counts = wrong_answer_counts(chosen)
            for position, question in enumerate(questions, start=1):
                text = " ".join((question.get("question") or "").split())[:200]
                ref.questions[(kind, position)] = text
                wrong, answered = counts.get(question["id"], (0, 0))
                if wrong:
                    missed.append(
                        {"kuis": kind, "nomor": position, "soal": text,
                         "salah": wrong, "dijawab": answered}
                    )
        missed.sort(key=lambda m: (m["salah"], m["salah"] / m["dijawab"]), reverse=True)
        pre_scores, post_scores, material_gains = [], [], []
        for member in members:
            row = material_progress(quizzes[material["id"]], member["id"], attempts)
            pre = row["pre"]["score"] if row["pre"] else None
            post = row["post"]["score"] if row["post"] else None
            if pre is not None:
                pre_scores.append(pre)
            if post is not None:
                post_scores.append(post)
            if row["gain"] is not None:
                material_gains.append(row["gain"])
                gains[member["id"]].append(row["gain"])
            if pre is not None or post is not None:
                rows_by_student[member["id"]].append(
                    {"materi": number, "pre": pre, "post": post, "kenaikan": row["gain"]}
                )
        material_payload.append(
            {
                "nomor": number,
                "judul": material["title"],
                "jumlah_halaman": ref.page_count,
                "rata_pre": average_of(pre_scores),
                "rata_post": average_of(post_scores),
                "rata_kenaikan": average_of(material_gains),
                "soal_paling_banyak_salah": missed[:INSIGHT_TOP_QUESTIONS],
            }
        )

    now = server_now()
    sessions = subject_sessions(subject_id)
    records = session_records([row["id"] for row in sessions])
    student_payload = []
    for member in members:
        ref = by_id[member["id"]]
        ref.average_gain = average_of(gains[member["id"]])
        counts = empty_counts()
        for session in sessions:
            _, status = member_status(session, member, records, now)
            if status is not None:
                counts[status] += 1
        student_payload.append(
            {
                "kode": ref.code,
                "nama": ref.first_name,
                "nilai": rows_by_student[member["id"]],
                "rata_kenaikan": ref.average_gain,
                "presensi": counts,
            }
        )
    payload = {
        "kelas": subject["name"],
        "jumlah_siswa": len(members),
        "jumlah_sesi_presensi": len(sessions),
        "aturan_nilai": (
            "Nilai 0 sampai 100. Pre-test memakai percobaan pertama, post-test "
            "percobaan terakhir. Kenaikan = post-test dikurangi pre-test."
        ),
        "materi": material_payload,
        "siswa": student_payload,
        "pertanyaan_siswa_ke_chat_ai": frequent_chat_questions(
            student_id, {ref.material_id: n for n, ref in material_refs.items()}
        ),
    }
    return ai_insight.InsightData(
        scope="student" if student_id else "class",
        payload=payload,
        materials=material_refs,
        students=students,
    )


def insight_key(subject_id, student_id):
    return (subject_id, student_id or "")


def latest_insight(subject_id, student_id):
    def run():
        query = supabase_admin.table("ai_insights").select("*").eq("subject_id", subject_id)
        query = (
            query.eq("student_id", student_id) if student_id else query.is_("student_id", "null")
        )
        return query.execute().data or []

    rows = insight_query(run)
    if not rows:
        return None
    row = max(rows, key=lambda r: str(r.get("created_at") or ""))
    return {
        "id": row["id"],
        "created_at": row.get("created_at"),
        "ai_generated": True,
        **(row.get("data") or {}),
    }


def insight_status(subject_id, student_id):
    with INSIGHT_JOBS_LOCK:
        job = dict(INSIGHT_JOBS.get(insight_key(subject_id, student_id)) or {})
    return {
        "job": {
            "status": job.get("status", "idle"),
            "error": job.get("error"),
        },
        "insight": latest_insight(subject_id, student_id),
    }


def run_insight_job(key, subject_id, student_id, teacher_id, data):
    try:
        result = ai_insight.generate_insight(data)
        insight_query(
            lambda: supabase_admin.table("ai_insights")
            .insert(
                {
                    "subject_id": subject_id,
                    "student_id": student_id,
                    "created_by": teacher_id,
                    "scope": data.scope,
                    "data": result,
                    "created_at": server_now().isoformat(),
                }
            )
            .execute()
        )
        with INSIGHT_JOBS_LOCK:
            INSIGHT_JOBS.pop(key, None)
    except Exception as error:
        if isinstance(error, ai_insight.InsightError):
            message = str(error)
        elif isinstance(error, GeminiKeyMissing):
            message = GEMINI_KEY_MISSING_DETAIL
        elif is_rate_limited(error):
            message = "Batas pemakaian Gemini tercapai. Coba lagi beberapa menit lagi."
        elif isinstance(error, HTTPException):
            message = str(error.detail)
        else:
            logger.exception("INSIGHT_GAGAL kelas %s", subject_id)
            message = INSIGHT_FAILED_DETAIL
        with INSIGHT_JOBS_LOCK:
            INSIGHT_JOBS[key] = {"status": "failed", "error": message}


@app.post("/teacher/subjects/{subject_id}/insight", status_code=202)
def start_insight(
    subject_id: str,
    data: InsightRequest,
    background_tasks: BackgroundTasks,
    auth=Depends(require_teacher),
):
    """Memulai pembuatan insight kelas (atau satu siswa kalau student_id
    diisi) di latar belakang. Status dan hasilnya dibaca lewat GET."""
    teacher_id = auth["user_id"]
    subject = get_owned_subject(subject_id, teacher_id)
    require_gemini()
    insight_data = build_insight_data(subject, data.student_id)
    # Pastikan tabelnya ada sebelum job berjalan.
    latest_insight(subject_id, data.student_id)
    key = insight_key(subject_id, data.student_id)
    with INSIGHT_JOBS_LOCK:
        running = (INSIGHT_JOBS.get(key) or {}).get("status") == "running"
        if not running:
            INSIGHT_JOBS[key] = {"status": "running", "error": None}
    if not running:
        background_tasks.add_task(
            run_insight_job, key, subject_id, data.student_id, teacher_id, insight_data
        )
    # Status dibaca sebelum job berjalan, jadi selalu "running".
    return {
        "job": {"status": "running", "error": None},
        "insight": latest_insight(subject_id, data.student_id),
    }


@app.get("/teacher/subjects/{subject_id}/insight")
def get_insight(
    subject_id: str,
    student_id: Optional[str] = None,
    auth=Depends(require_teacher),
):
    get_owned_subject(subject_id, auth["user_id"])
    if student_id and not any(
        m["id"] == student_id for m in subject_member_rows(subject_id)
    ):
        raise HTTPException(status_code=404, detail="Siswa bukan anggota kelas ini")
    return insight_status(subject_id, student_id)
