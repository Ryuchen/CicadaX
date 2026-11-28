"""Archive a full benign-research artifact in the native GitHub Wiki."""

import json
import os
import re
import sys
from datetime import datetime, timedelta
from pathlib import Path
from urllib.parse import urlencode
from zoneinfo import ZoneInfo

from weekly_changes import case_methods, comparison, position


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


def case_page(rows, report, nav, slug, targets):
    groups = {}
    lines = [nav, "", "在本页查找完整题号。每个题号都有固定链接，可直接分享。", ""]
    for row in sorted(rows, key=lambda r: tuple(map(int, r["id"].split("-")))):
        methods = case_methods(row, report)
        lines.extend([f"### {row['id']}", ""])
        target = targets.get((row["split"], row["id"]))
        if target:
            lines.extend([link(f"{slug}#证据变化-{target}", "本题发生变化的论文证据"), ""])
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


DIFF_START = "<!-- weekly-comparison:start -->"
DIFF_END = "<!-- weekly-comparison:end -->"


def week_slug(day):
    year, week, _ = day.isocalendar()
    return f"{ARCHIVE}-{year}-W{week:02}"


def navigation(slug):
    split_links = [link(f"{slug}-{s}", f"按题号查{label}") for s, label in SPLITS.items()]
    return " · ".join([link(ARCHIVE, "按周归档"), link(slug, "本周论文报告"),
                       link(slug + "#与上周对比", "与上周对比"),
                       link(slug + "-Skills", "评估技能索引"), *split_links])


def refresh_comparison(wiki, snapshots, day, report):
    slug = week_slug(day)
    prev = week_slug(day - timedelta(weeks=1))
    prev_period = prev.removeprefix(ARCHIVE + "-")
    prior = snapshots / f"{prev}.json"
    previous = json.loads(prior.read_text()) if prior.exists() else None
    diff, targets = comparison(previous, report, prev_period, link(prev, prev_period),
                               (wiki / f"{prev}.md").is_file())
    path = wiki / f"{slug}.md"
    weekly = path.read_text().removeprefix(MARKER + "\n")
    if weekly.count(DIFF_START) != 1 or weekly.count(DIFF_END) != 1:
        raise ValueError(f"Missing or duplicate comparison markers in {slug}")
    head, tail = weekly.split(DIFF_START)
    _, foot = tail.split(DIFF_END)
    write_page(wiki, slug, head + DIFF_START + "\n" + diff + "\n" + DIFF_END + foot)
    for split, label in SPLITS.items():
        rows = [row for row in report["cases"] if row["split"] == split]
        period = slug.removeprefix(ARCHIVE + "-")
        write_page(wiki, f"{slug}-{split}", f"# {period} {label} · {len(rows)} 道题\n\n"
                   + case_page(rows, report, navigation(slug), slug, targets))


def data_path(wiki, filename):
    directory = wiki / "weekly-data"
    path = directory / filename
    if directory.is_symlink() or path.is_symlink():
        raise ValueError("Unexpected symlink in weekly data")
    directory.mkdir(exist_ok=True)
    return path


def save_json(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, sort_keys=True, indent=2) + "\n")


def social_archive(wiki, slug, previous):
    path = data_path(wiki, f"{slug}-X.json")
    if path.exists():
        return json.loads(path.read_text())
    # Before X had its own workflow, the weekly snapshot owned these records.
    if previous:
        topics = {track: {name: group["x_recent"] for name, group in groups.items() if "x_recent" in group}
                  for track, groups in previous.get("knowledge_topics", {}).items()}
        if any(topics.values()):
            return {"generated_at": previous["generated_at"], "topics": topics}
    return None


def attach_social(report, social):
    report["social_generated_at"] = social["generated_at"]
    for track, groups in report["knowledge_topics"].items():
        for name, group in groups.items():
            record = social["topics"].get(track, {}).get(name)
            if record is not None:
                group["x_recent"] = record


def write_social(wiki, slug, social):
    save_json(data_path(wiki, f"{slug}-X.json"), social)
    lines = [f"# {slug.removeprefix(ARCHIVE + '-')} · X 主题归档", "", social["generated_at"], ""]
    for track, groups in social["topics"].items():
        lines.extend([f"## {track}", ""])
        for name, record in groups.items():
            query = urlencode({"q": record["query"] + " -filter:retweets", "f": "live"})
            lines.extend([f"### {name}", "", f"[Latest on X](https://x.com/search?{query}) · {record['status']}", ""])
            if "last_attempt_status" in record:
                lines.append(f"Latest attempt: {record['last_attempt_status']}. Showing the archive from {record['as_of']}.")
            for post in record["ids"]:
                if not isinstance(post, str) or not re.fullmatch(r"[0-9]{1,20}", post):
                    raise ValueError("Invalid archived post ID")
                lines.append(f"- [Post {post}](https://x.com/i/web/status/{post})")
            lines.append("")
    write_page(wiki, slug + "-X", "\n".join(lines))


def publish_x(artifact, wiki):
    social = json.loads(artifact.read_text())
    timestamp = datetime.fromisoformat(social["generated_at"])
    if timestamp.utcoffset() is None:
        raise ValueError("X timestamp needs a timezone")
    slug = week_slug(timestamp.astimezone(ZoneInfo("Asia/Shanghai")).date())
    path = data_path(wiki, f"{slug}.json")
    paper = json.loads(path.read_text()) if path.exists() else None
    earlier = social_archive(wiki, slug, paper)
    if earlier and datetime.fromisoformat(earlier["generated_at"]) > timestamp:
        print("Keeping newer X archive")
        return
    for track, groups in social["topics"].items():
        for name, record in groups.items():
            old = earlier and earlier["topics"].get(track, {}).get(name)
            if record["status"] != "ok" and old and old["status"] == "ok":
                groups[name] = {**old, "as_of": old.get("as_of", earlier["generated_at"]),
                                "last_attempt_status": record["status"]}
    write_social(wiki, slug, social)
    if paper is not None:
        attach_social(paper, social)
        save_json(path, paper)
        page = wiki / f"{slug}.md"
        body = page.read_text().removeprefix(MARKER + "\n")
        archive_link = link(slug + "-X", "本周 X 主题归档")
        if archive_link not in body:
            write_page(wiki, slug, body.rstrip() + "\n\n" + archive_link)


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
    slug = week_slug(local.date())
    period = slug.removeprefix(ARCHIVE + "-")
    weekly = wiki / f"{slug}.md"
    if weekly.is_file():
        stamp = re.search(r"^<!-- generated: (.+) -->$", weekly.read_text(), re.M)
        if not stamp:
            raise ValueError(f"Missing generation timestamp on {slug}")
        if datetime.fromisoformat(stamp[1]) > generated:
            print(f"Keeping newer report for {period}")
            return

    nav = navigation(slug)
    run = os.environ["GITHUB_RUN_ID"]
    attempt = os.environ["GITHUB_RUN_ATTEMPT"]
    source = f"[GitHub Actions 原始产物]({REPO}/actions/runs/{run}/attempts/{attempt})"
    title, _, body = (artifact / "research.md").read_text().partition("\n")
    if not title.startswith("# "):
        raise ValueError("Expected a Markdown report title")
    snapshot = data_path(wiki, f"{slug}.json")
    earlier = json.loads(snapshot.read_text()) if snapshot.exists() else None
    social = social_archive(wiki, slug, earlier)
    if social:
        attach_social(report, social)
        write_social(wiki, slug, social)
        nav += " · " + link(slug + "-X", "本周 X 主题归档")
    heading = f"{period} · {title.removeprefix('# ')}"
    write_page(wiki, slug, f"<!-- generated: {generated.isoformat()} -->\n# {heading}\n\n"
               f"{nav}\n\n北京时间 {local:%Y-%m-%d %H:%M} 生成。{source}\n\n{DIFF_START}\n{DIFF_END}\n\n{body}")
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
    snapshots = snapshot.parent
    save_json(snapshot, report)
    day = local.date()
    refresh_comparison(wiki, snapshots, day, report)
    # A delayed archive or rerun can change the following week's baseline.
    next_day = day + timedelta(weeks=1)
    successor = snapshots / f"{week_slug(next_day)}.json"
    if successor.exists():
        refresh_comparison(wiki, snapshots, next_day, json.loads(successor.read_text()))

    weeks = sorted((p.stem for p in wiki.glob(f"{ARCHIVE}-*.md")
                    if re.fullmatch(rf"{ARCHIVE}-[0-9]{{4}}-W[0-9]{{2}}", p.stem)
                    and p.read_text().startswith(MARKER + "\n")), reverse=True)
    lines = ["# Security for AI 与 AI for Security · 每周主题研究", "",
             "按北京时间的 ISO 周归档。新版周报按两大学习方向的知识脑图主题组织论文原句和模型总结，题号索引保留方法与验收条件。",
             "", "| 周次与论文报告 | 评估技能 | 按题号查证据 |", "| --- | --- | --- |"]
    for item in weeks:
        cases = " · ".join(link(f"{item}-{s}", label) for s, label in SPLITS.items())
        lines.append(f"| {link(item, item.removeprefix(ARCHIVE + '-'))} | "
                     f"{link(item + '-Skills', '技能索引')} | {cases} |")
    write_page(wiki, ARCHIVE, "\n".join(lines))


if __name__ == "__main__":
    if sys.argv[1] == "--x":
        publish_x(Path(sys.argv[2]), Path(sys.argv[3]))
    else:
        publish(Path(sys.argv[1]), Path(sys.argv[2]))
