"""Celery tasks for downloading and archiving arXiv papers."""

import json
import re
from contextlib import closing
from datetime import datetime, timedelta, timezone
from pathlib import Path
from tempfile import TemporaryDirectory

import arxiv
from celery import Task
from loguru import logger
from pymongo.errors import DuplicateKeyError

from apps.core.database.mongodb import MongoDBBase
from configs.settings import RESOURCES_DIR


def _file_stem(paper_id: str) -> str:
    # Early arXiv IDs include an archive name, e.g. math/0309136v1.
    if not re.fullmatch(r"[A-Za-z0-9][\w.-]*(?:/[A-Za-z0-9][\w.-]*)?", paper_id):
        raise ValueError(f"Invalid arXiv identifier: {paper_id!r}")
    return paper_id.replace("/", "_")


def _download_pdf(paper, paper_id: str) -> Path:
    papers_dir = RESOURCES_DIR / "papers"
    download_dir = papers_dir / "download"
    filename = f"{_file_stem(paper_id)}.pdf"
    destination = download_dir / filename
    for cached in (destination, papers_dir / filename):
        if cached.is_file() and cached.stat().st_size:
            return cached

    download_dir.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=download_dir) as staging:
        downloaded = Path(paper.download_pdf(dirpath=staging, filename=filename))
        if not downloaded.stat().st_size:
            raise ValueError(f"Empty PDF for {paper_id}")
        downloaded.replace(destination)
    return destination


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


def _extract_pdf(pdf: Path, paper_id: str, converter) -> tuple[Path, list[str]]:
    from marker.output import save_output

    stem = _file_stem(paper_id)
    output = RESOURCES_DIR / "papers" / "extract" / stem
    markdown = output / f"{stem}.md"
    if not markdown.is_file():
        output.parent.mkdir(parents=True, exist_ok=True)
        with TemporaryDirectory(dir=output.parent) as staging:
            ready = Path(staging) / "output"
            ready.mkdir()
            rendered = converter(str(pdf))
            if any(name != Path(name).name or name in {"", ".", ".."} for name in rendered.images):
                raise ValueError(f"Invalid image filename in {paper_id}")
            save_output(rendered, str(ready), stem)
            try:
                ready.rename(output)
            except OSError:
                # Another worker may have published the same paper version first.
                if not markdown.is_file():
                    raise
    images = sorted(str(p) for p in output.iterdir() if p.is_file() and p.suffix.lower() not in {".md", ".json"})
    return markdown, images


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
                    record = {
                        **paper,
                        "processed_at": datetime.now(timezone.utc),
                        "local_markdown_path": str(markdown),
                        "local_image_paths": images,
                        "status": "converted_successfully",
                    }
                    record.pop("_id", None)
                    query = {"arxiv_id": paper_id}
                    try:
                        # Match old ObjectId-based records; give new records a stable primary key.
                        collection.update_one(query, {"$set": record, "$setOnInsert": {"_id": paper_id}}, upsert=True)
                    except DuplicateKeyError:
                        if not collection.update_one(query, {"$set": record}).matched_count:
                            raise
                except Exception:
                    logger.exception("Failed to archive {}", paper_id)
                    failures.append(paper_id)
        if failures:
            raise RuntimeError("Failed to archive: " + ", ".join(failures))
        return True
