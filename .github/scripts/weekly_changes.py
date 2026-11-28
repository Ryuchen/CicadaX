"""Compare archived AgentHarm reports by paper, evaluation method and question evidence."""

import re
from collections import defaultdict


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


def paper_id(version):
    return re.sub(r"v[0-9]+$", "", version)


def source_record(evidence):
    return {k: evidence.get(k) for k in ("source", "section", "paragraph", "signal", "passage_sha256")}


def papers_by_id(report):
    groups = defaultdict(dict)
    for version, paper in report["papers"].items():
        # Abstract/core evidence can change even if the indexed version stays the same.
        entry = {k: paper[k] for k in ("title", "url", "depth", "core")}
        entry["evidence"] = {e["id"]: source_record(e) for e in paper["skills"]}
        groups[paper_id(version)][version] = entry
    return groups


def changes(before, after):
    for key in sorted(before.keys() | after.keys()):
        if key not in before:
            yield key, "新增"
        elif key not in after:
            yield key, "本周未收录"
        elif before[key] != after[key]:
            yield key, "更新"


def paper_links(versions):
    return "、".join(f"[{v}]({p['url']})" for v, p in sorted(versions.items()))


def method_index(report):
    return {
        key: {**card, "topics": sorted(card["topics"]),
              "evidence": {v: source_record(e) for v, e in card["evidence"].items()}}
        for key, card in report["skills"].items()
    }


def case_index(report):
    rows = {}
    for case in report["cases"]:
        evidence = defaultdict(dict)
        for method, papers in case_methods(case, report):
            for version in papers:
                record = report["skills"][method]["evidence"][version]
                # Names and acceptance criteria are method edits, not source changes.
                evidence[method, paper_id(version)][version] = source_record(record)
        rows[case["split"], case["id"]] = evidence
    return rows


def source_list(records):
    return "、".join(position(v, evidence) for v, evidence in sorted(records.items()))


def question_changes(previous, current):
    old_cases, new_cases = case_index(previous), case_index(current)
    groups = {}
    targets = {}
    for case in sorted(old_cases.keys() | new_cases.keys(),
                       key=lambda k: (k[0], tuple(map(int, k[1].split("-"))))):
        old, new = old_cases.get(case, {}), new_cases.get(case, {})
        lines = []
        for key, status in changes(old, new):
            method, _ = key
            name = (current["skills"].get(method) or previous["skills"][method])["name"]
            sides = []
            if key in old:
                sides.append("上周 " + source_list(old[key]))
            if key in new:
                sides.append("本周 " + source_list(new[key]))
            if status == "更新":
                a, b = old[key], new[key]
                reasons = ["版本"] if a.keys() != b.keys() else []
                labels = {"source": "链接", "section": "章节", "paragraph": "段落位置",
                          "signal": "匹配术语", "passage_sha256": "段落文本"}
                reasons.extend(label for field, label in labels.items()
                               if any(a[v][field] != b[v][field] for v in a.keys() & b.keys()))
                status += " · " + "、".join(reasons)
            lines.append(f"- {name}（{status}） · " + " → ".join(sides))
        if not lines:
            continue
        group = groups.setdefault(tuple(lines), (len(groups) + 1, []))
        group[1].append(case)
        targets[case] = group[0]
    return groups, targets


def comparison(previous, current, previous_period, previous_link, has_page):
    lines = ["## 与上周对比", ""]
    if previous is None:
        reason = (f"{previous_link} 已有周报，但缺少逐题证据快照。" if has_page
                  else f"上一自然周 {previous_period} 没有归档。")
        lines.append(reason + "本期记录已保存，供下一周比较。")
        return "\n".join(lines), {}

    lines.append(f"比较基线为 {previous_link}。范围为两期实际收录的论文和方法。")
    if previous["warnings"] or current["warnings"]:
        lines.append("至少一期报告有来源缺口。解读未收录项时，请同时核对两期的采集说明。")
    if current.get("knowledge_topics"):
        lines.extend(["", "### 知识脑图主题变化", ""])
        if not previous.get("knowledge_topics"):
            lines.append("上一期没有分主题快照，本期作为主题比较基线。")
        else:
            def topic_records(report):
                return {(track, name): (group["evidence"], group.get("summary"))
                        for track, topics in report["knowledge_topics"].items()
                        for name, group in topics.items()}
            old_topics, new_topics = topic_records(previous), topic_records(current)
            updates = []
            for key, status in changes(old_topics, new_topics):
                if status == "更新":
                    old, new = old_topics[key], new_topics[key]
                    status = "、".join(label for label, a, b in zip(("原文证据", "模型总结"), old, new) if a != b)
                updates.append(f"- {key[0]} / {key[1]} · {status}")
            lines.extend(updates or ["分主题证据与模型总结相同。"])
    lines.extend(["", "### 论文变化", ""])
    before, after = papers_by_id(previous), papers_by_id(current)
    paper_rows = []
    for key, status in changes(before, after):
        older, newer = before.get(key, {}), after.get(key, {})
        title = next(iter((newer or older).values()))["title"]
        versions = " → ".join(paper_links(s) for s in (older, newer) if s)
        if status == "更新":
            status = "收录版本变化" if older.keys() != newer.keys() else "论文记录或摘录更新"
        paper_rows.append(f"- {status} · {title} · {versions}")
    lines.extend(paper_rows or ["两期收录的论文、版本及摘录相同。"])

    lines.extend(["", "### 评估方法变化", ""])
    old_methods, new_methods = method_index(previous), method_index(current)
    method_rows = []
    fields = {"name": "名称", "acceptance": "验收条件", "topics": "适用维度", "evidence": "论文证据"}
    for key, status in changes(old_methods, new_methods):
        card = new_methods.get(key) or old_methods[key]
        info = ""
        if status == "更新":
            info = "（" + "、".join(label for k, label in fields.items()
                                  if old_methods[key][k] != new_methods[key][k]) + "）"
        method_rows.append(f"- {status}{info} · **{card['name']}** · {card['acceptance']} "
                           + source_list(card["evidence"]))
    lines.extend(method_rows or ["两期收录的评估方法、验收条件和支持证据相同。"])

    groups, targets = question_changes(previous, current)
    lines.extend(["", "### 题号证据变化", ""])
    if not groups:
        lines.append("两期各题关联的方法与论文证据相同。")
    else:
        lines.append(f"共 {len(targets)} 道题的证据发生变化。选择题号可跳到对应的原文链接。")
        for _, (number, cases) in groups.items():
            for split in sorted({s for s, _ in cases}):
                ids = "、".join(f"[{i}](#证据变化-{number})" for s, i in cases if s == split)
                lines.extend(["", f"- `{split}` · {ids}"])
        for rows, (number, _) in groups.items():
            lines.extend(["", f"### 证据变化 {number}", "", *rows])
    return "\n".join(lines), targets
