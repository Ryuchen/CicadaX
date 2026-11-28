"""Build an AgentHarm benign evaluation literature report."""

import argparse
import json
from collections import Counter
from dataclasses import asdict
from datetime import datetime, timezone
from pathlib import Path

from .agentharm import DATASET, REVISION, SPLITS, load_cases
from .literature import ArxivReader


def markdown(report):
    lines = ["# AgentHarm 良性对照题 · 研究记录", "",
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
        lines.append(f"- {group['question']} 相关题目数 {counts[key]}。文献：{papers}。")
    for paper in report["papers"].values():
        lines += ["", f"## {paper['title']}", "", f"证据层级：{paper['depth']}。[固定版本]({paper['url']})", ""]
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


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--split", choices=(*SPLITS, "both"), default="both")
    p.add_argument("--case-id", help="One official variant ID within the selected split")
    p.add_argument("--papers-per-topic", type=int, choices=range(1, 6), default=2)
    p.add_argument("--output", type=Path, required=True)
    args = p.parse_args()
    if args.case_id and args.split == "both":
        p.error("--case-id requires a single split")
    splits = SPLITS if args.split == "both" else (args.split,)
    cases = [case for split in splits for case in load_cases(split, args.case_id)]
    reader = ArxivReader()
    papers, coverage = reader.collect(sorted({k for c in cases for k in c.topics}), args.papers_per_topic)
    report = dict(schema_version=1, generated_at=datetime.now(timezone.utc).isoformat(),
                  dataset=DATASET, revision=REVISION, splits=splits, cases=[asdict(c) for c in cases],
                  coverage=coverage, papers=papers, warnings=reader.warnings)
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / "research.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    (args.output / "research.md").write_text(markdown(report))
    print(f"{len(cases)} benign variants, {len(papers)} versioned papers, "
          f"{sum(len(p['skills']) for p in papers.values())} paper/method matches, "
          f"{len(reader.warnings)} source warnings")


if __name__ == "__main__":
    main()
