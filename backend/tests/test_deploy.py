"""Kesiapan deploy ke Render."""

import re
from pathlib import Path

import main

ROOT = Path(__file__).resolve().parent.parent.parent


def test_health_tanpa_login_dan_tanpa_database(client, monkeypatch):
    def no_database(*_args):
        raise AssertionError("Health check tidak boleh menyentuh database")

    monkeypatch.setattr(main.supabase_admin, "table", no_database, raising=False)
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


def test_endpoint_debug_mati_di_render_walau_diisi_1(monkeypatch):
    monkeypatch.setenv("ENABLE_DEBUG_ENDPOINTS", "1")
    monkeypatch.setenv("RENDER", "true")
    assert main.debug_endpoints_enabled() is False


def test_endpoint_debug_bisa_dinyalakan_di_luar_render(monkeypatch):
    monkeypatch.setenv("ENABLE_DEBUG_ENDPOINTS", "1")
    monkeypatch.delenv("RENDER", raising=False)
    assert main.debug_endpoints_enabled() is True


def test_endpoint_debug_mati_secara_bawaan(monkeypatch):
    monkeypatch.delenv("ENABLE_DEBUG_ENDPOINTS", raising=False)
    monkeypatch.delenv("RENDER", raising=False)
    assert main.debug_endpoints_enabled() is False


def render_yaml():
    return (ROOT / "render.yaml").read_text(encoding="utf-8")


def test_render_yaml_sesuai_kebutuhan():
    text = render_yaml()
    assert "rootDir: backend" in text
    assert "startCommand: uvicorn main:app --host 0.0.0.0 --port $PORT" in text
    assert "healthCheckPath: /health" in text
    assert re.search(r'key: ENABLE_DEBUG_ENDPOINTS\s+value: "0"', text)


def test_render_di_oregon_bukan_singapore():
    """Gemini menolak server Singapore ("User location is not supported for
    the API use"), jadi backend harus di Oregon."""
    text = render_yaml()
    assert re.search(r"^\s+region: oregon\s*$", text, re.M)
    assert "region: singapore" not in text
    assert re.search(r"^\s+name: aprevo-api\s*$", text, re.M)


def test_alamat_backend_lama_tidak_dipakai_lagi():
    old = "proyek-telematika-aprevo.onrender.com"
    for path in [
        ROOT / ".github" / "workflows" / "keep-alive.yml",
        ROOT / "docs" / "deploy.md",
        ROOT / "lib" / "config" / "api_config.dart",
    ]:
        text = path.read_text(encoding="utf-8")
        assert "aprevo-api.onrender.com" in text, path.name
        if path.name != "api_config.dart":
            assert old not in text, path.name


def test_rahasia_tidak_ditulis_di_render_yaml():
    text = render_yaml()
    for name in (
        "SUPABASE_URL",
        "SUPABASE_KEY",
        "SUPABASE_SERVICE_KEY",
        "GEMINI_API_KEY",
    ):
        assert re.search(rf"key: {name}\s+sync: false", text), name


def test_variabel_yang_dibaca_kode_tercatat_di_panduan():
    guide = (ROOT / "docs" / "deploy.md").read_text(encoding="utf-8")
    backend = ROOT / "backend"
    names = set()
    for path in (backend / "main.py", backend / "ai_client.py"):
        names |= set(
            re.findall(
                r'(?:os\.getenv|env_value)\(\s*"([A-Z_]+)"',
                path.read_text(encoding="utf-8"),
            )
        )
    assert "SUPABASE_SERVICE_KEY" in names
    missing = [name for name in sorted(names) if f"`{name}`" not in guide]
    assert missing == []


def test_file_rahasia_diabaikan_git():
    root = (ROOT / ".gitignore").read_text(encoding="utf-8")
    backend = (ROOT / "backend" / ".gitignore").read_text(encoding="utf-8")
    assert ".env" in backend.splitlines()
    for pattern in ("key.properties", "*.jks", "*.keystore"):
        assert pattern in root.splitlines(), pattern


def preflight(client, origin):
    return client.options(
        "/teacher/subjects",
        headers={
            "Origin": origin,
            "Access-Control-Request-Method": "GET",
            "Access-Control-Request-Headers": "authorization",
        },
    )


def test_versi_web_github_pages_diizinkan_cors(client):
    response = preflight(client, "https://haswium.github.io")
    assert response.status_code == 200
    assert (
        response.headers["access-control-allow-origin"]
        == "https://haswium.github.io"
    )


def test_origin_lain_tidak_diizinkan_cors(client):
    response = preflight(client, "https://situs-lain.example")
    assert "access-control-allow-origin" not in response.headers


def test_workflow_web_memakai_path_repo_dan_secret():
    text = (ROOT / ".github" / "workflows" / "web.yml").read_text(encoding="utf-8")
    assert "--base-href" in text
    assert "secrets.SUPABASE_URL" in text
    assert "secrets.SUPABASE_ANON_KEY" in text
    # Kunci service_role tidak boleh ikut ke aplikasi web.
    assert "SERVICE" not in text


def test_health_db_membaca_satu_baris_tanpa_mengembalikan_data(
    client, fake_db
):
    fake_db["subjects"] = [{"id": "kelas-rahasia", "name": "7A"}]
    response = client.get("/health/db")
    assert response.status_code == 200
    assert response.json() == {"status": "ok"}
    assert "kelas-rahasia" not in response.text


def test_health_db_503_kalau_supabase_gagal(client, monkeypatch):
    class Broken:
        def table(self, _name):
            raise RuntimeError("koneksi putus ke http://rahasia")

    monkeypatch.setattr(main, "supabase_admin", Broken())
    response = client.get("/health/db")
    assert response.status_code == 503
    assert response.json() == {"status": "error"}


def test_workflow_keep_alive_tanpa_kunci():
    text = (ROOT / ".github" / "workflows" / "keep-alive.yml").read_text(
        encoding="utf-8"
    )
    assert 'cron: "0 2 */3 * *"' in text
    assert "/health/db" in text
    assert "secrets." not in text
    assert "SERVICE_KEY" not in text
