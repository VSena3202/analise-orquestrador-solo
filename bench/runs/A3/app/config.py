import os
from dataclasses import dataclass, field


@dataclass(frozen=True)
class Settings:
    db_path: str
    llm_base_url: str
    llm_model: str
    llm_api_key: str = field(repr=False)
    retry_delays: tuple[float, ...] = (0.5, 1.0)  # uma nova tentativa por item

    @classmethod
    def from_env(cls) -> "Settings":
        return cls(
            db_path=os.environ.get("DB_PATH") or "chat.db",
            llm_base_url=(os.environ.get("LLM_BASE_URL") or "https://api.deepseek.com").strip(),
            llm_model=(os.environ.get("LLM_MODEL") or "deepseek-chat").strip(),
            llm_api_key=(os.environ.get("LLM_API_KEY") or "").strip(),
        )
