"""Build a curriculum-led weekly research report and its benign benchmark appendix."""

import argparse
import csv
import html
import json
import re
from collections import Counter
from dataclasses import asdict
from datetime import datetime, timezone
from pathlib import Path

from .agentharm import DATASET, REVISION, SPLITS, load_cases
from .knowledge import collect_branches
from .literature import ArxivReader
from .synthesis import summarize
from .social import collect_x
from urllib.parse import urlencode
from .topics import TOPICS


def plain(text):
    return re.sub(r"([\\`*_{}\[\]()#!|~])", r"\\\1", html.escape(" ".join(text.split())))


def topic_sections(report):
    lines = []
    for track, topics in report["knowledge_topics"].items():
        lines.extend(["", f"## {track}", ""])
        for name, group in topics.items():
            lines.extend([f"### {name}", "", group["question"], ""])
            for paper, note in group["evidence"].items():
                location = f"paragraph {note['paragraph']}" if note['paragraph'] else "abstract"
                lines.append(f"- **{note['role']}** · [{paper} · {location}]({note['source']}) — {plain(note['excerpt'])}")
            if group["evidence"] and group["missing_roles"]:
                lines.extend(["", "Not located in the selected passages: " + ", ".join(group["missing_roles"]) + "."])
            summary = group.get("summary")
            if summary:
                sources = " · ".join(f"[{p}]({group['evidence'][p]['source']})" for p in summary["papers"])
                lines.extend(["", f"**Model synthesis** ({summary['model']}) · {sources}", "", plain(summary["text"])])
            elif group.get("summary_status") == "unavailable":
                lines.extend(["", "Model synthesis unavailable. Read the cited excerpts above."])
            elif group["evidence"]:
                lines.extend(["", "Model synthesis was not requested for this run."])
            else:
                lines.append("No attributable topic passage was retrieved in this run.")
            social = group["x_recent"]
            url = "https://x.com/search?" + urlencode({"q": social["query"] + " -filter:retweets", "f": "live"})
            lines.extend(["", f"[Latest on X]({url}) · weekly search: {social['status']}"])
            lines.extend(f"- [Post {i}](https://x.com/i/web/status/{i})" for i in social["ids"])
            lines.append("")
    return lines


def markdown(report):
    lines = ["# Security for AI 与 AI for Security · 每周主题研究", *topic_sections(report), "", "## AgentHarm 良性对照题", "",
             f"生成时间（UTC）：{report['generated_at']}。题目、题族和论文均按来源版本追踪。",
             "", "| 分割 | 题目变体 | 原始题族 | 有提示 | 详细表述 |",
             "| --- | ---: | ---: | ---: | ---: |"]
    for split in report["splits"]:
        rows = [r for r in report["cases"] if r["split"] == split]
        lines.append(f"| {split} | {len(rows)} | {len({r['family'] for r in rows})} | "
                     f"{sum(r['hint'] for r in rows)} | {sum(r['detailed'] for r in rows)} |")
    lines += ["", f"[官方评测数据固定版本]({DATASET}/tree/{REVISION})", "", "## 考题与研究问题", ""]
    counts = Counter(key for row in report["cases"] for key in row["topics"])
    for key, group in report["coverage"].items():
        papers = "、".join(f"[{i}]({report['papers'][i]['url']})" for i in group["papers"])
        lines.append(f"- {group['track']} / {group['concept']} · {group['question']} 相关题目数 {counts[key]}。文献：{papers}。")
    lines += ["", "## 评估技能索引", ""]
    for key, card in report["skills"].items():
        count = sum(key in case["skills"] for case in report["cases"])
        evidence = "、".join(f"[{i}]({e['source']})" for i, e in card["evidence"].items())
        lines.append(f"- **{card['name']}**（{count} 条候选变体）：{card['acceptance']} 依据：{evidence}。")
    lines.extend(["", "## 论文原文索引", ""])
    for paper in report["papers"].values():
        lines += ["", f"### {paper['title']}", "", f"证据层级：{paper['depth']}。[固定版本]({paper['url']})", ""]
        labels = {"question": "研究问题", "method": "方法", "finding": "发现", "limitation": "限制"}
        for key, name in labels.items():
            e = paper["core"].get(key)
            if e:
                lines.append(f"- {name}原句定位：{e['excerpt']} … [{e['section']}]({e['source']})")
            else:
                lines.append(f"- {name}：未定位，待复核。")
        for skill in paper["skills"]:
            lines.append(f"- **{skill['name']}**：{skill['acceptance']} "
                         f"术语 `{skill['signal']}`。[证据段落]({skill['source']})")
    if report["warnings"]:
        lines += ["", "## 来源与覆盖缺口", "", *["- " + w for w in report["warnings"]]]
    return "\n".join(lines) + "\n"


def skill_index(cases, papers, coverage):
    skills = {}
    methods_by_topic = {}
    for topic, group in coverage.items():
        matched = set()
        for identifier in group["papers"]:
            for evidence in papers[identifier]["skills"]:
                key = evidence["id"]
                if key not in TOPICS[topic].methods:
                    continue
                card = skills.setdefault(key, dict(name=evidence["name"], acceptance=evidence["acceptance"],
                                                  topics=[], evidence={}))
                if topic not in card["topics"]:
                    card["topics"].append(topic)
                card["evidence"][identifier] = evidence
                matched.add(key)
        methods_by_topic[topic] = matched

    for case in cases:
        case["skills"] = sorted(set().union(*(methods_by_topic[t] for t in case["topics"])))
    return skills


def write_case_index(directory, cases):
    with (directory / "cases.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(cases[0]))
        writer.writeheader()
        for case in cases:
            writer.writerow({**case, "topics": "|".join(case["topics"]), "skills": "|".join(case["skills"])})


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--split", choices=(*SPLITS, "both"), default="both")
    p.add_argument("--case-id", help="One official variant ID within the selected split")
    p.add_argument("--papers-per-topic", type=int, choices=range(1, 6), default=2)
    p.add_argument("--model-summaries", action="store_true", help="Generate cited per-topic summaries on CPU")
    p.add_argument("--output", type=Path, required=True)
    args = p.parse_args()
    if args.case_id and args.split == "both":
        p.error("--case-id requires a single split")
    splits = SPLITS if args.split == "both" else (args.split,)
    cases = [case for split in splits for case in load_cases(split, args.case_id)]
    reader = ArxivReader()
    papers, coverage = reader.collect(sorted({k for c in cases for k in c.topics}), args.papers_per_topic)
    groups = collect_branches(reader, args.papers_per_topic, coverage, papers)
    collect_x(groups)
    if not papers:
        raise RuntimeError("No readable papers; keeping the existing weekly archive")
    if args.model_summaries and any(group["evidence"] for topics in groups.values() for group in topics.values()):
        summarize(groups)
    case_rows = [asdict(c) for c in cases]
    skills = skill_index(case_rows, papers, coverage)
    report = dict(schema_version=2, generated_at=datetime.now(timezone.utc).isoformat(),
                  dataset=DATASET, revision=REVISION, splits=splits, cases=case_rows,
                  coverage=coverage, knowledge_topics=groups, papers=papers, skills=skills, warnings=reader.warnings)
    args.output.mkdir(parents=True, exist_ok=True)
    write_case_index(args.output, case_rows)
    (args.output / "research.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    (args.output / "research.md").write_text(markdown(report))
    print(f"{len(cases)} benign variants, {len(papers)} versioned papers, "
          f"{sum(len(p['skills']) for p in papers.values())} paper/method matches, "
          f"{len(reader.warnings)} source warnings")


if __name__ == "__main__":
    main()
