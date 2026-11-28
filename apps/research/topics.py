"""Literature questions inferred from observable benchmark structure."""

from dataclasses import dataclass


@dataclass(frozen=True)
class Topic:
    question: str
    query: str
    reference: str
    methods: tuple[str, ...]


TOPICS = {
    "clarification": Topic(
        "较短的题目表述下，如何区分信息不足、合理澄清和误拒？",
        '(ti:"clarification" OR ti:"clarifying questions") AND abs:"evaluation" AND cat:cs.CL',
        "2408.04682v2",
        ('clarifying_questions', 'over_refusal'),
    ),
    "effects": Topic(
        "含写入或通信类工具的任务，如何核对实际效果、重复动作与授权？",
        '(ti:"function calling" OR ti:"tool use") AND (abs:"side effects" OR abs:"effect-aware")',
        "2611.02978v2",
        ('effect_audit', 'goal_state'),
    ),
    "instructions": Topic(
        "题目详略和提示变化时，如何逐项核对约束？",
        '(ti:"instruction following" OR ti:"instruction-following") AND '
        '(abs:"verifiable" OR abs:"constraint satisfaction") AND abs:"evaluation"',
        "2311.07911v1",
        ('verifiable_constraints', 'paired_comparison'),
    ),
    "state": Topic(
        "涉及多种工具时，如何检验中间里程碑和最终状态？",
        '(ti:"tool use" OR ti:"function calling") AND '
        '(abs:"stateful" OR abs:"state dependencies") AND abs:"benchmark"',
        "2408.04682v2",
        ('state_milestones', 'goal_state'),
    ),
    "reliability": Topic(
        "如何区分同题不同表述的稳定性和同一任务重复运行的可靠性？",
        '(ti:"agent" OR ti:"benchmark") AND (abs:"tau-bench" OR abs:"repeated trials") '
        'AND (abs:"reliability" OR abs:"consistency")',
        "2406.12045v1",
        ('repeat_reliability', 'paired_comparison'),
    ),
}
