"""Rate-limited arXiv discovery and versioned evidence retrieval."""

import re
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urlsplit
from urllib.request import Request, urlopen
from xml.etree import ElementTree as ET

from bs4 import BeautifulSoup

from .knowledge import BENCHMARK_BRANCH, SCOPES, SECURITY_FOR_AI, clause
from .evidence import Position, extract, paragraphs
from .topics import TOPICS

BASE = "https://arxiv.org"
ATOM = "{http://www.w3.org/2005/Atom}"


class ArxivReader:
    def __init__(self):
        self.last_request = 0.0
        self.warnings = []
        self.records = {}
        self.positions = {}
        self.announcements = None

    def fetch(self, url):
        for attempt in range(3):
            time.sleep(max(0, self.last_request + 3.1 - time.monotonic()))
            self.last_request = time.monotonic()
            try:
                request = Request(url, headers={"User-Agent": "CicadaX-research/1.0 (+https://github.com/Ryuchen/CicadaX)"})
                with urlopen(request, timeout=20) as response:
                    return response.read()
            except (HTTPError, URLError, TimeoutError) as exc:
                if isinstance(exc, HTTPError) and exc.code not in {429, 500, 502, 503, 504}:
                    raise
                if attempt == 2:
                    raise
                delay = (exc.headers.get("Retry-After") if isinstance(exc, HTTPError) else "") or ""
                if delay.isdigit() and int(delay) > 60:
                    raise
                time.sleep(max(3 * (attempt + 1), int(delay) if delay.isdigit() else 0))

    def discover(self, query, limit):
        params = urlencode(dict(search_query=query, max_results=limit,
                                sortBy="submittedDate", sortOrder="descending"))
        xml = ET.fromstring(self.fetch("https://export.arxiv.org/api/query?" + params))
        if xml.tag != ATOM + "feed":
            raise ValueError("Unexpected arXiv feed")
        ids = []
        for entry in xml.findall(ATOM + "entry"):
            path = urlsplit(entry.findtext(ATOM + "id", "")).path
            if not path.startswith("/abs/"):
                raise ValueError("arXiv returned a query error")
            identifier = path.removeprefix("/abs/")
            if re.fullmatch(r"\d{4}\.\d{4,5}(?:v\d+)?", identifier):
                ids.append(identifier)
        return ids

    def paper(self, identifier):
        url = f"{BASE}/abs/{identifier}"
        doc = BeautifulSoup(self.fetch(url), "html.parser")
        title = doc.select_one('meta[name="citation_title"]')
        abstract = doc.select_one("blockquote.abstract")
        if not title or not abstract:
            raise ValueError(f"Incomplete arXiv record: {identifier}")
        if "v" not in identifier.rsplit("/", 1)[-1]:
            versions = doc.select(".submission-history b")
            if not versions:
                raise ValueError(f"Cannot pin arXiv version: {identifier}")
            version = versions[-1].get_text(strip=True).strip("[]")
            if not version.startswith("v") or not version[1:].isdigit():
                raise ValueError(f"Cannot read arXiv version: {identifier}")
            identifier += version
            return self.paper(identifier)
        text = " ".join(abstract.stripped_strings).removeprefix("Abstract:").strip()
        html_url = f"{BASE}/html/{identifier}"
        try:
            body = paragraphs(self.fetch(html_url), html_url)
        except (HTTPError, URLError, TimeoutError) as exc:
            self.warnings.append(f"{identifier}: HTML unavailable ({exc}); using abstract.")
            body = []
        abstract_pos = Position("摘要", url, 0, text)
        self.positions[identifier] = [abstract_pos, *body]
        core, skills = extract(body, abstract_pos)
        return dict(id=identifier, title=title["content"], url=url,
                    depth="HTML 正文与摘要" if body else "摘要", core=core, skills=skills)

    def recent_announcements(self):
        """Fallback to the public security/AI announcement feed once per run."""
        if self.announcements is None:
            self.announcements = []
            try:
                feed = ET.fromstring(self.fetch("https://rss.arxiv.org/rss/cs.CR+cs.AI+cs.CL"))
                if feed.tag != "rss":
                    raise ValueError("Unexpected arXiv RSS feed")
                for item in feed.findall("./channel/item"):
                    path = urlsplit(item.findtext("link", "")).path
                    match = re.fullmatch(r"/abs/(\d{4}\.\d{4,5}(?:v\d+)?)", path)
                    if match:
                        self.announcements.append((match[1], item.findtext("title", "") + " "
                                                   + item.findtext("description", "")))
            except (OSError, ValueError, ET.ParseError) as exc:
                self.warnings.append(f"arXiv announcements unavailable: {exc}")
        return self.announcements

    def search(self, query, limit):
        try:
            return self.discover(query, limit), "ok"
        except (OSError, ValueError, ET.ParseError) as exc:
            self.warnings.append(f"Discovery unavailable for {query}: {exc}")
            return [], "unavailable"

    def read_candidate(self, identifier):
        if identifier not in self.records:
            try:
                paper = self.paper(identifier)
                self.records[paper["id"]] = paper
                self.records[identifier] = paper
            except (OSError, ValueError) as exc:
                self.warnings.append(f"{identifier}: {exc}")
                self.records[identifier] = None
        return self.records[identifier]

    def collect(self, topics, limit):
        records, coverage = {}, {}
        for key in topics:
            topic = TOPICS[key]
            query = f"({topic.query}) AND {clause(SCOPES[SECURITY_FOR_AI])}"
            candidates, status = self.search(query, limit)
            linked = []
            for identifier in dict.fromkeys([topic.reference, *candidates]):
                paper = self.read_candidate(identifier)
                if paper:
                    records[paper["id"]] = paper
                    linked.append(paper["id"])
            if not linked:
                self.warnings.append(f"No readable benchmark evidence for {key}")
            coverage[key] = dict(track=SECURITY_FOR_AI, concept=BENCHMARK_BRANCH[key], question=topic.question, query=query,
                                 discovery=status, candidates=candidates,
                                 reference=topic.reference, papers=list(dict.fromkeys(linked)))
        return records, coverage
