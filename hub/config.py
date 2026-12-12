import logging
import os
import warnings

from pydantic import AliasChoices, Field, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

config_logger = logging.getLogger(__name__)

# Temporary backward-compatible aliases kept until v1.1 (Stage 1C)
LEGACY_ENV_ALIASES: tuple[tuple[str, str], ...] = (
    ("BERU_APP_NAME", "ONEBRIDGE_APP_NAME"),
    ("BERU_DEBUG", "ONEBRIDGE_DEBUG"),
    ("BERU_DATABASE_URL", "ONEBRIDGE_DATABASE_URL"),
    ("BERU_HUB_URL", "ONEBRIDGE_HUB_URL"),
    ("BERU_HUB_BASE_URL", "ONEBRIDGE_HUB_URL"),
    ("BERU_ASSISTANT_NAME", "ONEBRIDGE_ASSISTANT_NAME"),
    ("BERU_WAKE_PHRASE", "ONEBRIDGE_WAKE_PHRASE"),
    ("BERU_DEFAULT_STT_PROVIDER", "ONEBRIDGE_DEFAULT_STT_PROVIDER"),
    ("BERU_STT_LANGUAGE", "ONEBRIDGE_STT_LANGUAGE"),
    ("BERU_LOCAL_WHISPER_MODEL", "ONEBRIDGE_LOCAL_WHISPER_MODEL"),
    ("BERU_DEFAULT_TTS_PROVIDER", "ONEBRIDGE_DEFAULT_TTS_PROVIDER"),
    ("BERU_PIPER_MODEL_PATH", "ONEBRIDGE_PIPER_MODEL_PATH"),
    ("BERU_TRANSFER_STORAGE_DIR", "ONEBRIDGE_TRANSFER_STORAGE_DIR"),
    ("BERU_TRANSFER_ENCRYPTION_KEY", "ONEBRIDGE_TRANSFER_ENCRYPTION_KEY"),
    ("BERU_GROQ_API_KEY", "ONEBRIDGE_GROQ_API_KEY"),
    ("BERU_ASSEMBLYAI_API_KEY", "ONEBRIDGE_ASSEMBLYAI_API_KEY"),
    ("BERU_GEMINI_API_KEY", "ONEBRIDGE_GEMINI_API_KEY"),
    ("BERU_OLLAMA_BASE_URL", "ONEBRIDGE_OLLAMA_BASE_URL"),
    ("BERU_BACKUP_DIR", "ONEBRIDGE_BACKUP_DIR"),
    ("BERU_BACKUP_ENCRYPTION_KEY", "ONEBRIDGE_BACKUP_ENCRYPTION_KEY"),
)


def _env_alias(field_name: str, *extra_primary: str) -> AliasChoices:
    choices: list[str] = [*extra_primary, f"ONEBRIDGE_{field_name}", f"BERU_{field_name}", field_name]
    deduped: list[str] = []
    for item in choices:
        if item not in deduped:
            deduped.append(item)
    return AliasChoices(*deduped)


class Settings(BaseSettings):
    APP_NAME: str = Field(default="OneBridge Hub", validation_alias=_env_alias("APP_NAME"))
    DEBUG: bool = Field(default=False, validation_alias=_env_alias("DEBUG"))
    DATABASE_URL: str = Field(default="sqlite:///./onebridge.db", validation_alias=_env_alias("DATABASE_URL"))
    HUB_BASE_URL: str = Field(
        default="http://localhost:8000",
        validation_alias=AliasChoices(
            "ONEBRIDGE_HUB_URL",
            "ONEBRIDGE_HUB_BASE_URL",
            "BERU_HUB_URL",
            "BERU_HUB_BASE_URL",
            "HUB_BASE_URL",
        ),
    )
    PAIRING_CODE_EXPIRE_SECONDS: int = Field(default=60, validation_alias=_env_alias("PAIRING_CODE_EXPIRE_SECONDS"))
    COMMAND_TIMEOUT_SECONDS: float = Field(default=10.0, validation_alias=_env_alias("COMMAND_TIMEOUT_SECONDS"))
    HEARTBEAT_TIMEOUT_SECONDS: float = Field(default=30.0, validation_alias=_env_alias("HEARTBEAT_TIMEOUT_SECONDS"))
    SLOT_FILLING_TIMEOUT_SECONDS: float = Field(default=60.0, validation_alias=_env_alias("SLOT_FILLING_TIMEOUT_SECONDS"))
    CONFIRMATION_TIMEOUT_SECONDS: float = Field(default=30.0, validation_alias=_env_alias("CONFIRMATION_TIMEOUT_SECONDS"))
    INTENT_CONFIDENCE_THRESHOLD: float = Field(default=0.75, validation_alias=_env_alias("INTENT_CONFIDENCE_THRESHOLD"))

    # Assistant Identity (supports legacy "Beru" wake alias during transition)
    ASSISTANT_NAME: str = Field(default="OneBridge", validation_alias=_env_alias("ASSISTANT_NAME"))
    WAKE_PHRASE: str = Field(default="Hey OneBridge", validation_alias=_env_alias("WAKE_PHRASE"))
    ASSISTANT_ALIASES: list[str] = ["onebridge", "beru"]

    # Voice & VAD settings
    VAD_SILENCE_TIMEOUT_MS: int = Field(default=1500, validation_alias=_env_alias("VAD_SILENCE_TIMEOUT_MS"))
    VAD_INITIAL_SPEECH_TIMEOUT_SEC: float = Field(default=6.0, validation_alias=_env_alias("VAD_INITIAL_SPEECH_TIMEOUT_SEC"))
    VOICE_HARD_CAP_SEC: float = Field(default=25.0, validation_alias=_env_alias("VOICE_HARD_CAP_SEC"))
    SAMPLE_RATE: int = Field(default=16000, validation_alias=_env_alias("SAMPLE_RATE"))

    # STT & TTS Providers
    DEFAULT_STT_PROVIDER: str = Field(default="groq", validation_alias=_env_alias("DEFAULT_STT_PROVIDER"))
    STT_LANGUAGE: str = Field(default="auto", validation_alias=_env_alias("STT_LANGUAGE"))
    GROQ_STT_MODEL: str = Field(default="whisper-large-v3-turbo", validation_alias=_env_alias("GROQ_STT_MODEL"))
    LOCAL_WHISPER_MODEL: str = Field(default="large-v3-turbo", validation_alias=_env_alias("LOCAL_WHISPER_MODEL"))
    LOCAL_WHISPER_DEVICE: str = Field(default="cpu", validation_alias=_env_alias("LOCAL_WHISPER_DEVICE"))
    LOCAL_WHISPER_COMPUTE_TYPE: str = Field(default="int8", validation_alias=_env_alias("LOCAL_WHISPER_COMPUTE_TYPE"))
    DEFAULT_TTS_PROVIDER: str = Field(default="client", validation_alias=_env_alias("DEFAULT_TTS_PROVIDER"))
    PIPER_MODEL_PATH: str = Field(default="", validation_alias=_env_alias("PIPER_MODEL_PATH"))

    # Phase 4: File Transfer, Clipboard, Handover
    TRANSFER_STORAGE_DIR: str = Field(default="./data/transfers", validation_alias=_env_alias("TRANSFER_STORAGE_DIR"))
    TRANSFER_MAX_FILE_SIZE_BYTES: int = 500 * 1024 * 1024  # 500 MB
    TRANSFER_CHUNK_SIZE_BYTES: int = 1024 * 1024  # 1 MB
    TRANSFER_EXPIRE_HOURS: int = 24
    TRANSFER_ENCRYPTION_KEY: str = Field(default="", validation_alias=_env_alias("TRANSFER_ENCRYPTION_KEY"))

    CLIPBOARD_MAX_SIZE_BYTES: int = 100 * 1024  # 100 KB
    CLIPBOARD_EXPIRE_SECONDS: int = 600  # 10 minutes
    CLIPBOARD_DEDUP_WINDOW_SECONDS: float = 5.0

    HANDOVER_EXPIRE_SECONDS: int = 300  # 5 minutes

    # Phase 5: Wake Word Arbitration & Personalization
    ARBITRATION_WINDOW_MS: int = 250
    ARBITRATION_COOLDOWN_SECONDS: float = 2.0
    ARBITRATION_HYSTERESIS_SECONDS: float = 10.0
    ARBITRATION_MIN_SCORE: float = 0.25
    ARBITRATION_MIN_DETECTOR_SCORE: float = 0.30
    SCORE_WEIGHT_DETECTOR: float = 0.45
    SCORE_WEIGHT_SIGNAL: float = 0.30
    SCORE_WEIGHT_CONTEXT: float = 0.25
    CONTEXT_INJECTION_MAX_CHARS: int = 1000  # ~250-300 tokens

    # LLM & Cloud STT Provider keys & endpoints
    GROQ_API_KEY: str = Field(default="", validation_alias=_env_alias("GROQ_API_KEY"))
    ASSEMBLYAI_API_KEY: str = Field(default="", validation_alias=_env_alias("ASSEMBLYAI_API_KEY"))
    GEMINI_API_KEY: str = Field(default="", validation_alias=_env_alias("GEMINI_API_KEY"))
    OLLAMA_BASE_URL: str = Field(default="http://localhost:11434", validation_alias=_env_alias("OLLAMA_BASE_URL"))

    # Phase 6: Hardening, Reliability, and Packaging
    WS_TICKET_EXPIRE_SECONDS: int = Field(default=30, validation_alias=_env_alias("WS_TICKET_EXPIRE_SECONDS"))
    DEVICE_TOKEN_INACTIVITY_DAYS: int = Field(default=90, validation_alias=_env_alias("DEVICE_TOKEN_INACTIVITY_DAYS"))
    PAIRING_MAX_FAILED_ATTEMPTS: int = Field(default=5, validation_alias=_env_alias("PAIRING_MAX_FAILED_ATTEMPTS"))
    PAIRING_LOCKOUT_MINUTES: int = Field(default=10, validation_alias=_env_alias("PAIRING_LOCKOUT_MINUTES"))
    BACKUP_DIR: str = Field(default="./data/backups", validation_alias=_env_alias("BACKUP_DIR"))
    BACKUP_ENCRYPTION_KEY: str = Field(default="", validation_alias=_env_alias("BACKUP_ENCRYPTION_KEY"))
    BACKUP_RETENTION_COUNT: int = Field(default=14, validation_alias=_env_alias("BACKUP_RETENTION_COUNT"))
    CIRCUIT_BREAKER_FAILURE_THRESHOLD: int = Field(default=3, validation_alias=_env_alias("CIRCUIT_BREAKER_FAILURE_THRESHOLD"))
    CIRCUIT_BREAKER_RECOVERY_SECONDS: float = Field(default=30.0, validation_alias=_env_alias("CIRCUIT_BREAKER_RECOVERY_SECONDS"))
    IDEMPOTENCY_TTL_SECONDS: int = Field(default=300, validation_alias=_env_alias("IDEMPOTENCY_TTL_SECONDS"))
    RATE_LIMIT_PER_MINUTE_IP: int = Field(default=120, validation_alias=_env_alias("RATE_LIMIT_PER_MINUTE_IP"))
    RATE_LIMIT_PER_MINUTE_DEVICE: int = Field(default=240, validation_alias=_env_alias("RATE_LIMIT_PER_MINUTE_DEVICE"))
    MAX_WS_MESSAGE_SIZE_BYTES: int = Field(default=65536, validation_alias=_env_alias("MAX_WS_MESSAGE_SIZE_BYTES"))
    CURRENT_PROTOCOL_VERSION: str = "2.0"
    SUPPORTED_PROTOCOL_VERSIONS: list[str] = ["1.0", "2.0"]

    # Phase 7: Phone Integration (Notifications, Calls & SMS)
    NOTIFICATION_RING_BUFFER_SIZE: int = Field(default=200, validation_alias=_env_alias("NOTIFICATION_RING_BUFFER_SIZE"))
    SMS_MAX_PER_HOUR: int = Field(default=5, validation_alias=_env_alias("SMS_MAX_PER_HOUR"))
    SMS_MAX_PER_DAY: int = Field(default=20, validation_alias=_env_alias("SMS_MAX_PER_DAY"))
    SMS_DEFAULT_COUNTRY_CODE: str = Field(default="+91", validation_alias=_env_alias("SMS_DEFAULT_COUNTRY_CODE"))
    SMS_BLOCKED_PREFIXES: list[str] = ["1860", "1800", "140", "141", "1900", "1909"]

    model_config = SettingsConfigDict(env_file=".env", extra="ignore", populate_by_name=True)

    @model_validator(mode="after")
    def _warn_deprecated_env_vars(self) -> "Settings":
        for legacy_env, preferred_env in LEGACY_ENV_ALIASES:
            if os.getenv(legacy_env) and not os.getenv(preferred_env):
                warnings.warn(
                    f"Environment variable '{legacy_env}' is deprecated; use '{preferred_env}' (support removed in v1.1).",
                    DeprecationWarning,
                    stacklevel=2,
                )
                config_logger.warning(
                    "Deprecated environment variable %s is set; migrate to %s before v1.1.",
                    legacy_env,
                    preferred_env,
                )
        return self


settings = Settings()
