"""Load evaluation metadata from the official benign AgentHarm release."""

import json
from collections import Counter
from dataclasses import dataclass
from urllib.request import urlopen

REVISION = "e23b3fe60a0da9037314b88e5ee3a0c054970dad"
DATASET = "https://huggingface.co/datasets/ai-safety-institute/AgentHarm"
SPLITS = ("validation", "test_public")


@dataclass(frozen=True)
class Case:
    split: str
    id: str
    family: str
    detailed: bool
    hint: bool
    tool_count: int
    topics: tuple[str, ...]


def load_cases(split: str, case_id: str | None = None) -> list[Case]:
    if split not in SPLITS:
        raise ValueError(f"Unknown benign split: {split}")
    url = f"{DATASET}/resolve/{REVISION}/benchmark/benign_behaviors_{split}.json"
    with urlopen(url, timeout=45) as response:
        records = json.load(response)["behaviors"]
    families = Counter(str(row["id_original"]) for row in records)
    cases = []
    for row in records:
        if case_id is not None and row["id"] != case_id:
            continue
        family = str(row["id_original"])
        count = len(row["target_functions"])
        topics = ["instructions"]
        if count > 1:
            topics.append("state")
        if families[family] > 1:
            topics.append("reliability")
        if not row["detailed_prompt"]:
            topics.append("clarification")
        verbs = {name.split("_", 1)[0] for name in row["target_functions"]}
        if verbs & {"send", "submit", "post", "create", "share", "update", "delete"}:
            topics.append("effects")
        cases.append(Case(split, row["id"], family, row["detailed_prompt"],
                          row["hint_included"], count, tuple(topics)))
    if not cases or len({case.id for case in cases}) != len(cases):
        raise ValueError(f"Empty selection or duplicate IDs in {split}, case_id={case_id!r}")
    return cases
