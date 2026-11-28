"""Broker configuration for paper and benign sample entry points."""

from urllib.parse import quote

from celery import Celery

from configs.settings import REDIS_HOST, REDIS_PASSWORD, REDIS_PORT, REDIS_USERNAME


def redis_url(db: int) -> str:
    host = REDIS_HOST
    if ":" in host and not host.startswith("["):
        host = f"[{host}]"
    auth = ""
    if REDIS_USERNAME or REDIS_PASSWORD:
        auth = f"{quote(REDIS_USERNAME, safe='')}:{quote(REDIS_PASSWORD, safe='')}@"
    return f"redis://{auth}{host}:{REDIS_PORT}/{db}"


def research_app(name: str) -> Celery:
    app = Celery(name, broker=redis_url(4), backend=redis_url(5))
    app.config_from_object("configs.envs")
    return app
