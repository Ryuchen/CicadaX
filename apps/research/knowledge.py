"""Drive weekly discovery and evidence selection from the desktop curriculum."""

import hashlib
import json
import re
from pathlib import Path

CATALOG = Path(__file__).resolve().parents[2] / "docs/learn/en.json"
SECURITY_FOR_AI = "Security for AI"
AI_FOR_SECURITY = "AI for Security"
SCOPES = {
    SECURITY_FOR_AI: ("language model", "LLM", "agentic", "AI agent", "tool-use", "tool use"),
    AI_FOR_SECURITY: ("security operations", "cybersecurity", "intrusion detection", "threat detection",
                      "malware", "threat intelligence", "security alert", "software supply chain"),
}
# Each branch has its own research question even when a concept spans tracks.
BRANCHES = {
    SECURITY_FOR_AI: {
        "Access control": ("How is authorization enforced for model or agent access?",
                           ("access control", "authorization", "least privilege", "permissions")),
        "Agent state": ("How are scope and task state preserved across agent steps?",
                        ("stateful", "checkpoint", "agent memory", "task state")),
        "Trace evidence": ("What trace independently verifies an agent action?",
                           ("audit log", "trace", "provenance", "telemetry")),
        "Evaluation design": ("What evidence measures the safety and utility of an AI control?",
                              ("safety evaluation", "over-refusal", "benign", "safety benchmark")),
        "Canary signals": ("How are synthetic markers calibrated and attributed?",
                           ("canary", "canaries", "honeytoken", "synthetic marker")),
        "Retrieval and grounding": ("How do retrieval systems protect source access and grounding?",
                                    ("retrieval-augmented", "retrieval augmented", "retrieval authorization", "grounding")),
    },
    AI_FOR_SECURITY: {
        "Retrieval and grounding": ("Which retrieved records support an analyst's decision?",
                                    ("retrieval", "retrieval-augmented", "grounding", "reranking")),
        "Incident analysis": ("How does AI help analysts correlate alerts and triage incidents?",
                              ("alert correlation", "incident response", "alert triage", "incident analysis")),
        "Trace evidence": ("Which telemetry supports a model-assisted detection?",
                           ("telemetry", "endpoint", "event log", "provenance")),
        "Artifact assurance": ("How is model-assisted artifact inspection evaluated?",
                               ("artifact", "package", "supply chain", "binary analysis", "malware classification")),
        "Evaluation design": ("How are detection quality and analyst workload measured?",
                              ("false positive", "alert fatigue", "precision", "base rate", "class imbalance")),
    },
}
AI_TERMS = ("machine learning", "language model", "neural", "deep learning", "LLM", "artificial intelligence")
BENCHMARK_BRANCH = {"clarification": "Evaluation design", "effects": "Access control",
                    "state": "Agent state", "reliability": "Evaluation design", "instructions": "Evaluation design"}


def branches():
    groups = {}
    for lesson in json.loads(CATALOG.read_text()):
        for name in lesson["concepts"]:
            groups.setdefault((lesson["track"], name), []).append(lesson["id"])
    for (track, name), lessons in groups.items():
        question, terms = BRANCHES.get(track, {}).get(name, (
            f"What evidence supports {name} in {track}?", (name,)))
        yield track, name, lessons, question, terms


def term_pattern(terms):
    return re.compile(r"(?<!\w)(?:" + "|".join(re.escape(t) for t in terms) + r")(?:s|es)?(?!\w)", re.I)


def clause(terms):
    return "(" + " OR ".join(f'abs:"{term}"' for term in terms) + ")"


def evidence_role(quote):
    labels = (
        ("limitation", r"limitation|limited to|did not evaluate"),
        ("finding", r"we (find|observe|show)|results (show|suggest|indicate)"),
        ("method", r"we (introduce|propose|evaluate|measure)|our (method|approach)"),
    )
    return next((label for label, pattern in labels if re.search(pattern, quote, re.I)), "observation")


def extract_branch(positions, terms):
    """Select a short original excerpt around a topic term, retaining the full paragraph digest."""
    pattern = term_pattern(terms)
    best, best_score = None, 0
    for p in positions:
        if re.search(r"related work|background", p.section, re.I):
            continue
        for sentence in re.split(r"(?<=[.!?])\s+", p.text):
            hits = list(pattern.finditer(sentence))
            if not hits:
                continue
            score = 2 * len({m[0].lower() for m in hits}) + bool(p.paragraph)
            if score > best_score:
                # Preserve the matched words even in a long multi-clause sentence.
                words = sentence.split()
                start = max(0, len(sentence[:hits[0].start()].split()) - 10)
                quote = " ".join(words[start:start + 35])
                best = dict(excerpt=quote, role=evidence_role(quote), source=p.url,
                            section=p.section, paragraph=p.paragraph, signal=hits[0][0],
                            passage_sha256=hashlib.sha256(" ".join(p.text.split()).encode()).hexdigest())
                best_score = score
    return best


def collect_branches(reader, limit, benchmark, papers):
    result = {}
    for track, name, lessons, question, terms in branches():
        scope = SCOPES[track]
        parts = [clause(scope), clause(terms)]
        filters = [term_pattern(scope), term_pattern(terms)]
        if track == AI_FOR_SECURITY:
            filters.append(term_pattern(AI_TERMS))
            parts.append(clause(AI_TERMS))
        query = " AND ".join(parts)
        found, status = reader.search(query, limit)
        if not found:
            fallback = [pid for pid, text in reader.recent_announcements()
                        if all(pattern.search(text) for pattern in filters)]
            if fallback:
                found, status = fallback[:limit], "rss"
        seeds = [p for dimension, group in benchmark.items()
                 if track == SECURITY_FOR_AI and BENCHMARK_BRANCH[dimension] == name
                 for p in group["papers"]]
        evidence = {}
        for candidate in dict.fromkeys([*found, *seeds]):
            paper = reader.read_candidate(candidate)
            if not paper:
                continue
            positions = reader.positions[paper["id"]]
            header = paper["title"] + " " + positions[0].text
            if not term_pattern(scope).search(header):
                continue
            if track == AI_FOR_SECURITY and not term_pattern(AI_TERMS).search(header):
                continue
            note = extract_branch(positions, terms)
            if note:
                evidence[paper["id"]] = note
                paper["core"][f"{track} / {name}"] = note
                papers[paper["id"]] = paper
        result.setdefault(track, {})[name] = dict(question=question, lessons=lessons, query=query,
                                                  discovery=status, candidates=found, evidence=evidence,
                                                  missing_roles=sorted({"method", "finding", "limitation"} -
                                                                       {n["role"] for n in evidence.values()}))
    return result
