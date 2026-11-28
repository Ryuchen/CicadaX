"""Filesystem operations for the versioned local arXiv archive."""

import re
from pathlib import Path
from tempfile import TemporaryDirectory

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
