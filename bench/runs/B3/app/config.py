import os
from dataclasses import dataclass, field


@dataclass(frozen=True)
class Settings:
    db_path: str = "chat.db"
    llm_base_url: str = ""
    llm_api_key: str = field(default="", repr=False)
    llm_model: str = ""
    # Uma nova tentativa para cada espera (429/5xx).
    retry_backoffs: tuple[float, ...] = (0.3, 0.6)
    connect_timeout: float = 10.0
    read_timeout: float = 60.0

    @classmethod
    def from_env(cls) -> "Settings":
        return cls(
            db_path=os.environ.get("DB_PATH") or "chat.db",
            llm_base_url=os.environ.get("LLM_BASE_URL", "").strip(),
            llm_api_key=os.environ.get("LLM_API_KEY", "").strip(),
            llm_model=os.environ.get("LLM_MODEL", "").strip(),
        )
