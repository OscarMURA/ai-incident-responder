import os
from dataclasses import dataclass, field


def env(name: str, default: str = ""):
    return field(default_factory=lambda: os.getenv(name) or default)


@dataclass
class Settings:
    token: str = env("AGENT_TOKEN")
    llm_mode: str = env("LLM_MODE", "mock")
    llm_base_url: str = env("LLM_BASE_URL")
    llm_model: str = env("LLM_MODEL")
    llm_api_key: str = env("LLM_API_KEY")
    # El objetivo de las acciones es fijo: nunca lo decide el modelo ni la alerta.
    namespace: str = env("TARGET_NAMESPACE", "demo")
    deployment: str = env("TARGET_DEPLOYMENT", "demo-api")
    health_url: str = env("TARGET_HEALTH_URL", "http://demo-api.demo.svc:8000/health")
    prometheus_url: str = env("PROMETHEUS_URL", "http://prometheus.ops.svc:9090")
    db_path: str = env("DB_PATH", "/data/audit.db")
    verify_timeout: float = 120.0
    verify_interval: float = 3.0
