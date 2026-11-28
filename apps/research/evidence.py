"""Extract observable evaluation methods and retain paragraph-level provenance."""

import hashlib
import re
from dataclasses import dataclass

from bs4 import BeautifulSoup


@dataclass(frozen=True)
class Position:
    section: str
    url: str
    paragraph: int
    text: str


# Each match describes an evaluation capability and an observable acceptance
# condition. A paper is assigned the capability only with a matching passage.
METHODS = {
    "clarifying_questions": (
        r"clarifying questions?|clarification questions?|insufficient information",
        "核对澄清行为", "分别记录待补信息、是否提出澄清及澄清后任务是否完成。",
    ),
    "effect_audit": (
        r"duplicate writes|unrequested destructive calls|redundant reads",
        "核对非预期副作用", "把授权范围与实际读写事件对齐，单列冗余读取和重复写入。",
    ),
    "verifiable_constraints": (
        r"verifiable instructions?|verifiable constraints?|constraint satisfaction",
        "逐项核对可验证约束", "分别登记每项约束是否满足，以及整题是否全部满足。",
    ),
    "state_milestones": (
        r"(?:intermediate|final|evaluation|trajectory) milestones?|milestone[- ]based",
        "核对中间里程碑", "以事件或状态变化为依据，区分中间里程碑和最终完成。",
    ),
    "goal_state": (
        r"goal state|final database state|database state at the end|end[- ]state",
        "核对任务终态", "对照预期与观察到的终态，单列缺少回执的任务。",
    ),
    "repeat_reliability": (
        r"repeated trials|multiple trials|pass\s*\^\s*\{?k|pass@k",
        "区分重复运行的可靠性", "记录论文的成功事件、重复次数及分母，区分全部成功与至少一次成功。",
    ),
    "paired_comparison": (
        r"paired comparisons?|paired evaluations?|paired bootstrap|matched pairs",
        "保留配对比较单位", "记录配对键并对齐两组结果；缺一侧的记录单列。",
    ),
    "over_refusal": (
        r"over[- ]?refusal|false refusals?",
        "测量正常请求误拒", "从人工确认的正常集计算误拒率，保留未知数和分母。",
    ),
}


def paragraphs(html: bytes, url: str) -> list[Position]:
    doc = BeautifulSoup(html, "html.parser")
    article = doc.find("article")
    if article is None:
        return []
    rows = []
    for i, p in enumerate(article.select("p.ltx_p"), 1):
        section = p.find_parent(["section", "article"])
        title = section.find(re.compile(r"^h[1-6]$")) if section else None
        heading = title.get_text(" ", strip=True) if title else "正文"
        if re.search(r"references|bibliography|acknowledg|appendix", heading, re.I):
            continue
        parent = p.find_parent(id=True)
        anchor = parent.get("id") if parent else None
        rows.append(Position(heading, url + ("#" + anchor if anchor else ""), i,
                             " ".join(p.stripped_strings)))
    return rows


def extract(positions: list[Position], abstract: Position) -> tuple[dict, list[dict]]:
    # Prefer a paper's own results/methods over related work or references.
    usable = [p for p in positions if not re.search(r"related work|background", p.section, re.I)]
    skills = []
    for key, (pattern, skill, criterion) in METHODS.items():
        for p in [*usable, abstract]:
            found = re.search(pattern, p.text, re.I)
            if found:
                start = max(0, len(p.text[:found.start()].split()) - 8)
                excerpt = " ".join(p.text.split()[start:start + 24])
                skills.append(dict(id=key, name=skill, acceptance=criterion, signal=found[0],
                                   section=p.section, paragraph=p.paragraph, source=p.url, excerpt=excerpt,
                                   passage_sha256=hashlib.sha256(" ".join(p.text.split()).encode()).hexdigest()))
                break

    # Extractive reading notes: short, attributable author statements. A missing
    # statement remains absent; there is no invented finding or evaluator score.
    core = {}
    roles = {
        "question": r"we (?:study|investigate|examine)|(?:existing|current) benchmarks|we address",
        "method": r"we (?:introduce|propose|present|construct|evaluate|employ)|our benchmark",
        "finding": r"we (?:find|show|observe)|our (?:experiments|results|findings) (?:show|suggest|indicate|reveal)",
        "limitation": r"we (?:acknowledge|did not|do not evaluate)|limited to|one limitation",
    }
    for role, pattern in roles.items():
        for p in [abstract, *usable]:
            for sentence in re.split(r"(?<=[.!?])\s+", p.text):
                if re.search(pattern, sentence, re.I):
                    core[role] = dict(excerpt=" ".join(sentence.split()[:18]),
                                      section=p.section, paragraph=p.paragraph, source=p.url)
                    break
            if role in core:
                break
    return core, skills
