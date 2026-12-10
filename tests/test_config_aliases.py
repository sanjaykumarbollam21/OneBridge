import warnings

from hub.config import Settings


def _clear_stage1c_env(monkeypatch):
    for prefix in ("ONEBRIDGE_", "BERU_", ""):
        for suffix in (
            "APP_NAME",
            "ASSISTANT_NAME",
            "WAKE_PHRASE",
            "HUB_URL",
            "HUB_BASE_URL",
            "DATABASE_URL",
            "GROQ_API_KEY",
            "GEMINI_API_KEY",
            "OLLAMA_BASE_URL",
            "PIPER_MODEL_PATH",
            "TRANSFER_STORAGE_DIR",
            "TRANSFER_ENCRYPTION_KEY",
            "BACKUP_DIR",
            "BACKUP_ENCRYPTION_KEY",
            "DEFAULT_STT_PROVIDER",
            "DEFAULT_TTS_PROVIDER",
            "DEBUG",
        ):
            monkeypatch.delenv(f"{prefix}{suffix}", raising=False)


def test_onebridge_env_vars_primary_no_warning(monkeypatch):
    _clear_stage1c_env(monkeypatch)
    monkeypatch.setenv("ONEBRIDGE_APP_NAME", "OneBridge Lab Hub")
    monkeypatch.setenv("ONEBRIDGE_ASSISTANT_NAME", "OneBridge")
    monkeypatch.setenv("ONEBRIDGE_HUB_URL", "https://192.168.1.50:8443")
    monkeypatch.setenv("ONEBRIDGE_DATABASE_URL", "sqlite:///./onebridge.db")
    monkeypatch.setenv("ONEBRIDGE_GROQ_API_KEY", "gsk_test_123")

    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always", DeprecationWarning)
        cfg = Settings(_env_file=None)

    assert cfg.APP_NAME == "OneBridge Lab Hub"
    assert cfg.ASSISTANT_NAME == "OneBridge"
    assert cfg.HUB_BASE_URL == "https://192.168.1.50:8443"
    assert cfg.DATABASE_URL == "sqlite:///./onebridge.db"
    assert cfg.GROQ_API_KEY == "gsk_test_123"
    dep_warnings = [w for w in caught if issubclass(w.category, DeprecationWarning)]
    assert dep_warnings == []


def test_legacy_beru_env_vars_work_with_deprecation_warning(monkeypatch):
    _clear_stage1c_env(monkeypatch)
    monkeypatch.setenv("BERU_APP_NAME", "Legacy Beru Hub")
    monkeypatch.setenv("BERU_HUB_URL", "http://192.168.1.25:8000")
    monkeypatch.setenv("BERU_ASSISTANT_NAME", "Beru")

    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always", DeprecationWarning)
        cfg = Settings(_env_file=None)

    assert cfg.APP_NAME == "Legacy Beru Hub"
    assert cfg.HUB_BASE_URL == "http://192.168.1.25:8000"
    assert cfg.ASSISTANT_NAME == "Beru"
    msgs = [str(w.message) for w in caught if issubclass(w.category, DeprecationWarning)]
    assert any("BERU_HUB_URL" in m and "ONEBRIDGE_HUB_URL" in m for m in msgs)
    assert any("BERU_APP_NAME" in m and "ONEBRIDGE_APP_NAME" in m for m in msgs)


def test_onebridge_env_precedence_and_preserved_db_default(monkeypatch):
    _clear_stage1c_env(monkeypatch)
    monkeypatch.setenv("ONEBRIDGE_HUB_URL", "https://onebridge.local")
    monkeypatch.setenv("BERU_HUB_URL", "http://legacy.local")
    monkeypatch.setenv("HUB_BASE_URL", "http://unprefixed.local")
    monkeypatch.setenv("DATABASE_URL", "sqlite:///./custom_keep.db")

    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always", DeprecationWarning)
        cfg = Settings(_env_file=None)

    assert cfg.HUB_BASE_URL == "https://onebridge.local"
    assert cfg.DATABASE_URL == "sqlite:///./custom_keep.db"
    assert [w for w in caught if issubclass(w.category, DeprecationWarning)] == []

    # Default DATABASE_URL uses onebridge.db filename after Stage 1B cutover
    monkeypatch.delenv("DATABASE_URL", raising=False)
    default_cfg = Settings(_env_file=None)
    assert default_cfg.DATABASE_URL == "sqlite:///./onebridge.db"
