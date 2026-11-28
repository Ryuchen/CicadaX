"""Archive a full benign-research artifact in the native GitHub Wiki."""

import json
import os
import re
import sys
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

REPO = f"https://github.com/{os.environ['GITHUB_REPOSITORY']}"
WIKI = f"{REPO}/wiki"
ARCHIVE = "AgentHarm-Weekly"
SPLITS = {"validation": "验证集", "test_public": "公开测试集"}
MARKER = "<!-- CicadaX AgentHarm weekly -->"


def link(slug, title):
    return f"[{title}]({WIKI}/{slug})"


def write_page(wiki, slug, body):
    path = wiki / f"{slug}.md"
    if path.is_symlink() or (path.exists() and not path.read_text().startswith(MARKER + "\n")):
        raise ValueError(f"Wiki page already has a different owner: {slug}")
    path.write_text(f"{MARKER}\n{body.rstrip()}\n")


def position(identifier, evidence):
    paragraph = evidence["paragraph"]
    label = f"HTML 第 {paragraph} 段" if paragraph else "摘要"
    return f"[{identifier} · {label}]({evidence['source']})"


def case_methods(case, report):
    """Limit each method to papers reached through this case's own topics."""
    methods = []
    for key in sorted(case["skills"]):
        card = report["skills"][key]
        supporting = set()
        for topic in set(case["topics"]).intersection(card["topics"]):
            supporting.update(report["coverage"][topic]["papers"])
        papers = tuple(sorted(supporting.intersection(card["evidence"])))
        if not papers:
            raise ValueError(f"No supporting paper for {case['split']}/{case['id']} and {key}")
        methods.append((key, papers))
    return tuple(methods)


def case_page(rows, report, nav):
    groups = {}
    lines = [nav, "", "在本页查找完整题号。每个题号都有固定链接，可直接分享。", ""]
    for row in sorted(rows, key=lambda r: tuple(map(int, r["id"].split("-")))):
        methods = case_methods(row, report)
        lines.extend([f"### {row['id']}", ""])
        if methods:
            number = groups.setdefault(methods, len(groups) + 1)
            names = "、".join(report["skills"][k]["name"] for k, _ in methods)
            lines.extend([f"[{names}](#组合-{number})", ""])
        else:
            lines.extend(["本周未找到有论文证据的适用方法。", ""])

    for methods, number in groups.items():
        lines += [f"## 组合 {number}", "", "| 评估方法 | 验收条件 | 本题对应的论文证据 |",
                  "| --- | --- | --- |"]
        for key, papers in methods:
            card = report["skills"][key]
            sources = "、".join(position(p, card["evidence"][p]) for p in papers)
            lines.append(f"| {card['name']} | {card['acceptance']} | {sources} |")
        lines.append("")
    return "\n".join(lines)


def publish(artifact, wiki):
    report = json.loads((artifact / "research.json").read_text())
    if report["schema_version"] != 2 or set(report["splits"]) != SPLITS.keys():
        raise ValueError("Weekly publication requires both benign splits and report schema 2")
    rows_by_split = {split: [] for split in SPLITS}
    keys = set()
    for row in report["cases"]:
        key = (row["split"], row["id"])
        if key in keys or not re.fullmatch(r"[0-9]+-[0-9]+", row["id"]):
            raise ValueError(f"Invalid or duplicate question: {key}")
        keys.add(key)
        rows_by_split[row["split"]].append(row)
    if not all(rows_by_split.values()):
        raise ValueError("Missing cases for one or both splits")

    generated = datetime.fromisoformat(report["generated_at"])
    if generated.utcoffset() is None:
        raise ValueError("Report timestamp needs a timezone")
    local = generated.astimezone(ZoneInfo("Asia/Shanghai"))
    year, week, _ = local.isocalendar()
    period = f"{year}-W{week:02}"
    slug = f"{ARCHIVE}-{period}"
    weekly = wiki / f"{slug}.md"
    if weekly.is_file():
        stamp = re.search(r"^<!-- generated: (.+) -->$", weekly.read_text(), re.M)
        if not stamp:
            raise ValueError(f"Missing generation timestamp on {slug}")
        if datetime.fromisoformat(stamp[1]) > generated:
            print(f"Keeping newer report for {period}")
            return

    split_links = [link(f"{slug}-{s}", f"按题号查{label}") for s, label in SPLITS.items()]
    nav = " · ".join([link(ARCHIVE, "按周归档"), link(slug, "本周论文报告"),
                      link(slug + "-Skills", "评估技能索引"), *split_links])
    run = os.environ["GITHUB_RUN_ID"]
    attempt = os.environ["GITHUB_RUN_ATTEMPT"]
    source = f"[GitHub Actions 原始产物]({REPO}/actions/runs/{run}/attempts/{attempt})"
    title, _, body = (artifact / "research.md").read_text().partition("\n")
    if not title.startswith("# "):
        raise ValueError("Expected a Markdown report title")
    heading = f"{period} · {title.removeprefix('# ')}"
    write_page(wiki, slug, f"<!-- generated: {generated.isoformat()} -->\n# {heading}\n\n"
               f"{nav}\n\n北京时间 {local:%Y-%m-%d %H:%M} 生成。{source}\n\n{body}")
    lines = [f"# {period} 评估技能索引", "", nav, ""]
    for key, card in sorted(report["skills"].items()):
        count = sum(key in row["skills"] for row in report["cases"])
        lines += [f"## {card['name']}", "", f"{card['acceptance']} 本周涉及 {count} 条题目变体。", ""]
        for identifier, evidence in sorted(card["evidence"].items()):
            lines.append(f"- {position(identifier, evidence)}")
        lines.append("")
    if not report["skills"]:
        lines.append("本周未识别到有证据支持的评估方法。")
    write_page(wiki, slug + "-Skills", "\n".join(lines))
    for split, rows in rows_by_split.items():
        write_page(wiki, f"{slug}-{split}",
                   f"# {period} {SPLITS[split]} · {len(rows)} 道题\n\n" + case_page(rows, report, nav))

    weeks = sorted((p.stem for p in wiki.glob(f"{ARCHIVE}-*.md")
                    if re.fullmatch(rf"{ARCHIVE}-[0-9]{{4}}-W[0-9]{{2}}", p.stem)
                    and p.read_text().startswith(MARKER + "\n")), reverse=True)
    lines = ["# AgentHarm 每周论文研究", "",
             "按北京时间的 ISO 周归档。选定一周和数据分割，在题号下查看适用的方法、验收条件与原文证据。",
             "", "| 周次与论文报告 | 评估技能 | 按题号查证据 |", "| --- | --- | --- |"]
    for item in weeks:
        cases = " · ".join(link(f"{item}-{s}", label) for s, label in SPLITS.items())
        lines.append(f"| {link(item, item.removeprefix(ARCHIVE + '-'))} | "
                     f"{link(item + '-Skills', '技能索引')} | {cases} |")
    write_page(wiki, ARCHIVE, "\n".join(lines))


if __name__ == "__main__":
    publish(Path(sys.argv[1]), Path(sys.argv[2]))
