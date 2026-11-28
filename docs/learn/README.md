# CicadaX learning paths

The workbench has one English curriculum. The same lesson IDs connect readings, knowledge checks, notes and learning branches in either interface language. The weekly Wiki preserves the publisher’s wording for methods, citations and paper excerpts. [English course catalog](en.json) · [Weekly research archive](https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly)

## Security for AI

Start with *The agent trust boundary*, *Reconstruct a session* and *Interpret a canary signal*. Then study approvals, benign controls and retrieval authorization. Use the following four readings to prepare an evidence review for a synthetic document assistant.

| Knowledge-map branch | Reading | Evidence to produce |
| --- | --- | --- |
| §11.1 Layered guardrails and §12.4 trace evidence | Choose an observable control for each boundary | A ledger separating schema validation, the authorization decision and the resource receipt |
| §§19–20 Context and harness state | Resume a task after context compaction | A checkpoint with scope, destination, operation ID and reconciliation status |
| §§12.1–12.4 Sandbox observations | Read a sandbox trace across observation points | A timeline distinguishing requested, allowed and observed, with a collector gap marked |
| §§15–17 Canary controls | Calibrate a synthetic canary before using its alerts | A baseline that distinguishes repeated background access from unresolved readers |

## AI for Security

Start with *Ground a triage decision*, *Read endpoint evidence* and *Review an artifact verdict*. Continue with incident handoff, alert-ranking metrics and analyst feedback. Use the following readings to review a fictional triage system before handing a case to another analyst.

| Knowledge-map branch | Reading | Evidence to produce |
| --- | --- | --- |
| §5.2 RAG triage pipeline | Locate the failure in a retrieval pipeline | Candidate, reranked and cited record IDs for a labeled question |
| §§5.2–5.3 SOC correlation and §13.2 sequence evidence | Group alerts without losing the underlying events | An incident revision with the deduplication key, timestamps and links to raw records |
| §§6.1–6.3 Supply-chain scanning | Measure scan coverage under queue pressure | A bounded artifact cohort and the status of each required check at the cutoff |
| §7.2 Intelligence graphs and §8.2 incident review | Trace an enrichment claim to its observations | A source chain with observation dates and an explicit assessment of independence |

## Paired exercise

A support assistant resumes an export and reports success. The harness retained an operation ID, the sandbox logged an allowed request, and the storage collector was unavailable. Later, two feeds repeat the assistant’s success message. Use the first track to identify which component could independently confirm the write. Use the second to decide how many distinct observations the feeds add. Hand off one supported claim, one unresolved claim and the specific record that would resolve it.

The field examples and counts are teaching examples. Each lesson includes a question, answer options and a rationale. Maintain new material in `en.json` and keep existing IDs stable. The historical `zh.json` URL serves a frozen English catalog for desktop 1.3.0 clients. Current clients read `en.json`.

The optional `concepts` array in each English lesson defines its knowledge-map edges. Reuse an existing concept to connect courses across tracks. Add a bilingual search alias in the Dart index when introducing a new concept. Older cached catalogs without concepts remain browsable by track. [Desktop knowledge retrieval](../../desktop/PRODUCT.md)
