"""Submit the arXiv download and extraction workflow, or serve its Celery queue."""

from celery import chain
from loguru import logger

from apps.tasks.paper.tasks import ExtractArxivPapersTask, FetchArxivPapersTask
from cicadax.queues import research_app


app = research_app("cicadax_papers")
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
