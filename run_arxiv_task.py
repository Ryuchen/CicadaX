"""Submit the arXiv download and extraction workflow, or serve its Celery queue."""

from urllib.parse import quote

from celery import Celery, chain
from loguru import logger

from apps.tasks.paper.tasks import ExtractArxivPapersTask, FetchArxivPapersTask
from configs.settings import REDIS_HOST, REDIS_PASSWORD, REDIS_PORT, REDIS_USERNAME


def _redis_url(db: int) -> str:
    host = REDIS_HOST
    if ":" in host and not host.startswith("["):
        host = f"[{host}]"
    auth = ""
    if REDIS_USERNAME or REDIS_PASSWORD:
        auth = f"{quote(REDIS_USERNAME, safe='')}:{quote(REDIS_PASSWORD, safe='')}@"
    return f"redis://{auth}{host}:{REDIS_PORT}/{db}"


app = Celery("cicadax_papers", broker=_redis_url(4), backend=_redis_url(5))
app.config_from_object("configs.envs")
fetch_papers = app.register_task(FetchArxivPapersTask())
extract_papers = app.register_task(ExtractArxivPapersTask())


def main():
    workflow = chain(
        fetch_papers.s(keywords=["large language model", "jailbreak"], days_ago=10, max_results=10),
        extract_papers.s(),
    )
    result = workflow.apply_async()
    logger.info("Queued paper workflow {}", result.id)
    if result.get():
        logger.info("Paper archive complete")
    else:
        logger.info("No matching papers")


if __name__ == "__main__":
    main()
