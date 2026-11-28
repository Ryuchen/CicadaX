"""Celery tasks for downloading and archiving arXiv papers."""

import json
from contextlib import closing
from datetime import datetime, timedelta, timezone
from pathlib import Path

import arxiv
from celery import Task
from loguru import logger

from apps.core.database.mongodb import MongoDBBase
from apps.core.database.mongodb.research import upsert_paper
from .files import _download_pdf, _extract_pdf


class FetchArxivPapersTask(Task):
    """Search arXiv and return JSON-serializable metadata and local PDF paths."""

    name = "fetch_arxiv_papers_task"
    queue = "paper_processing_queue"
    acks_late = True

    def run(self, keywords: list[str] | str, days_ago: int = 1, max_results: int = 10,
            categories: list[str] | None = None,
            sort_by=arxiv.SortCriterion.SubmittedDate, sort_order=arxiv.SortOrder.Descending):
        if days_ago < 0 or max_results < 0:
            raise ValueError("days_ago and max_results must be nonnegative")
        end = datetime.now(timezone.utc)
        start = end - timedelta(days=days_ago)
        parts = [f"submittedDate:[{start:%Y%m%d%H%M} TO {end:%Y%m%d%H%M}]"]
        if isinstance(keywords, str):
            keywords = [keywords]
        terms = ["all:" + json.dumps(word.strip(), ensure_ascii=False) for word in keywords if word.strip()]
        if terms:
            parts.append("(" + " OR ".join(terms) + ")")
        if categories:
            parts.append("(" + " OR ".join(f"cat:{cat}" for cat in categories) + ")")

        search = arxiv.Search(
            query=" AND ".join(parts),
            max_results=max_results,
            sort_by=arxiv.SortCriterion(sort_by),
            sort_order=arxiv.SortOrder(sort_order),
        )
        results = []
        for paper in arxiv.Client().results(search):
            paper_id = paper.get_short_id()
            pdf_path = None
            if paper.pdf_url:
                try:
                    pdf_path = str(_download_pdf(paper, paper_id))
                except (OSError, ValueError) as exc:
                    logger.warning("Failed to download {}: {}", paper_id, exc)
            results.append({
                "arxiv_id": paper_id,
                "title": paper.title,
                "authors": [author.name for author in paper.authors],
                "summary": paper.summary,
                "published": paper.published.strftime("%Y-%m-%d %H:%M:%S"),
                "updated": paper.updated.strftime("%Y-%m-%d %H:%M:%S"),
                "primary_category": paper.primary_category,
                "categories": paper.categories,
                "pdf_url": paper.pdf_url,
                "pdf_path": pdf_path,
            })
        return results


class ExtractArxivPapersTask(Task):
    """Publish converted files before recording their paths in MongoDB."""

    name = "extract_arxiv_papers_task"
    queue = "paper_processing_queue"
    acks_late = True

    def run(self, papers) -> bool:
        if not papers:
            return False

        from marker.converters.pdf import PdfConverter
        from marker.models import create_model_dict

        failures = []
        with closing(MongoDBBase()) as database:
            collection = database.get_collection("arxiv_papers")
            converter = PdfConverter(artifact_dict=create_model_dict())
            for paper in papers:
                paper_id = paper["arxiv_id"]
                try:
                    if not paper.get("pdf_path") or not Path(paper["pdf_path"]).is_file():
                        raise FileNotFoundError(f"Missing PDF for {paper_id}")
                    markdown, images = _extract_pdf(Path(paper["pdf_path"]), paper_id, converter)
                    upsert_paper(collection, paper, markdown, images)
                except Exception:
                    logger.exception("Failed to archive {}", paper_id)
                    failures.append(paper_id)
        if failures:
            raise RuntimeError("Failed to archive: " + ", ".join(failures))
        return True
