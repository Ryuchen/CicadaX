"""Publish docs/research into an existing native Wiki checkout."""

from pathlib import Path
import os
import re
import sys
from urllib.parse import quote, unquote, urlsplit, urlunsplit


ROOT = Path(__file__).resolve().parents[2]
RESEARCH = ROOT / "docs/research"
REPO_URL = f"https://github.com/{os.environ['GITHUB_REPOSITORY']}"
WIKI_URL = REPO_URL + "/wiki/"
SOURCE_URL = REPO_URL + "/blob/main/"
SOURCE_LABEL = "[仓库文档源文件]"
INDEX_PLACEHOLDER = "[浏览全部简报源文件](./)"
SIDEBAR_START = "<!-- research-nav:start -->"
SIDEBAR_END = "<!-- research-nav:end -->"

# Inline links/images and reference definitions, leaving link titles untouched.
DESTINATION = re.compile(
    r"(?P<prefix>\]\(\s*|^ {0,3}\[[^\]\n]+\]:[ \t]*)"
    r"(?P<url><[^>\n]+>|(?:[^()\s]+|\([^()\s]*\))+)"
)


def wiki_link(slug):
    return WIKI_URL + quote(slug)


def render_links(text, source, slugs):
    def destination(match):
        raw = match["url"].strip("<>")
        url = urlsplit(raw)
        if url.scheme or url.netloc or not url.path or url.path.startswith("/"):
            return match[0]
        path = (source.parent / unquote(url.path)).resolve(strict=True)
        relative = path.relative_to(ROOT)
        if path in slugs:
            target = wiki_link(slugs[path])
        else:
            kind = "tree" if path.is_dir() else "blob"
            target = f"{REPO_URL}/{kind}/main/{quote(relative.as_posix())}"
        return match["prefix"] + urlunsplit(("", "", target, url.query, url.fragment))

    lines = []
    fence = ""
    for line in text.splitlines(keepends=True):
        marker = re.match(r"^ {0,3}(`{3,}|~{3,})", line)
        if fence:
            if line.strip().startswith(fence) and not line.strip().strip(fence[0]):
                fence = ""
        elif marker:
            fence = marker[1]
        elif not line.startswith(("    ", "\t")):
            # Preserve inline code, including Markdown shown as examples.
            parts = re.split(r"(`+[^`\n]*`+)", line)
            for i in range(0, len(parts), 2):
                parts[i] = DESTINATION.sub(destination, parts[i])
            line = "".join(parts)
        lines.append(line)
    return "".join(lines)


def update_sidebar(text, navigation, old_urls):
    block = f"{SIDEBAR_START}\n{navigation}\n{SIDEBAR_END}"
    if SIDEBAR_START in text or SIDEBAR_END in text:
        if text.count(SIDEBAR_START) != 1 or text.count(SIDEBAR_END) != 1:
            raise ValueError("Incomplete or duplicate research sidebar markers")
        start, tail = text.split(SIDEBAR_START)
        _, end = tail.split(SIDEBAR_END)
        return start + block + end

    # Migrate the original curated list while retaining unrelated sidebar links.
    section = re.search(r"^### 研究追踪[ \t]*\n(?P<body>.*?)(?=^#{1,3} |\Z)", text, re.M | re.S)
    if not section:
        return text.rstrip() + "\n\n### 研究追踪\n\n" + block + "\n"
    remaining = []
    for line in section["body"].splitlines():
        entry = re.fullmatch(r"- \[.+\]\(([^)]+)\)", line.strip())
        if not entry or entry[1] not in old_urls:
            remaining.append(line)
    extra = "\n".join(remaining).strip()
    content = "\n" + block + "\n\n" + (extra + "\n\n" if extra else "")
    return (text[:section.start("body")] + content + text[section.end("body"):]).rstrip() + "\n"


def publish(wiki):
    sources = sorted(RESEARCH.rglob("*.md"), reverse=True)
    index = RESEARCH / "README.md"
    archive = RESEARCH / "archive.md"
    sidebar = wiki / "_Sidebar.md"
    slugs = {}
    owners = {}
    for page in wiki.iterdir():
        if page.is_symlink():
            raise ValueError(f"Unexpected Wiki symlink: {page.name}")
        if page.suffix != ".md":
            continue
        footer = re.search(
            re.escape(f"{SOURCE_LABEL}({SOURCE_URL}") + r"([^)]+)\)\s*\Z",
            page.read_text(),
        )
        owner = ROOT / unquote(footer[1]) if footer else None
        owners[page.stem.casefold()] = owner
        if owner:
            slugs[owner] = page.stem

    reserved = {index: "Research-Watch", archive: "Research-Archive"}
    for source in sources:
        source.resolve().relative_to(RESEARCH)
        relative = source.relative_to(RESEARCH).with_suffix("")
        slug = slugs.get(source) or reserved.get(source) or "Research-" + "-".join(relative.parts)
        if slug.casefold() in owners and owners[slug.casefold()] != source:
            raise ValueError(f"Wiki page name already in use: {slug}")
        owners[slug.casefold()] = source
        slugs[source] = slug

    ordered = [index] + [s for s in sources if s not in reserved] + [archive]
    links = {}
    for source in ordered:
        heading = re.search(r"^# +(.+)$", source.read_text(), re.M)
        title = heading[1].strip() if heading else source.stem
        title = re.sub(r"([\\\[\]])", r"\\\1", title)
        links[source] = f"- [{title}]({wiki_link(slugs[source])})"

    for source in ordered:
        text = source.read_text()
        if source == index:
            if text.count(INDEX_PLACEHOLDER) != 1:
                raise ValueError("Research index is missing its unique brief-list placeholder")
            briefs = [links[s] for s in ordered if s not in reserved]
            text = text.replace(INDEX_PLACEHOLDER, "\n".join(briefs) or "暂无研究简报。")
        body = render_links(text, source, slugs).rstrip()
        url = SOURCE_URL + quote(source.relative_to(ROOT).as_posix())
        (wiki / (slugs[source] + ".md")).write_text(f"{body}\n\n---\n\n{SOURCE_LABEL}({url})\n")

    weekly = f"- [AgentHarm 每周报告与题号索引]({wiki_link('AgentHarm-Weekly')})"
    navigation = [links[index], weekly] + [links[s] for s in ordered[1:]]
    sidebar.write_text(update_sidebar(sidebar.read_text(), "\n".join(navigation),
                                      {wiki_link(slugs[s]) for s in sources}))


if __name__ == "__main__":
    publish(Path(sys.argv[1]).resolve())
