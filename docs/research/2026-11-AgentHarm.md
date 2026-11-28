# AgentHarm 良性对照题研究指南

这条 GitHub Actions 工作流回答“评估这道题需要观察什么，哪些论文给出了相应的测量方法”。输入是 Gray Swan AI 与英国 AI 安全研究机构共同发布的 AgentHarm 良性对照分割。输出把题号、研究问题、论文版本、原文段落和可复用的评估方法关联起来。[研究工作流](https://github.com/Ryuchen/CicadaX/actions/workflows/benign-research.yml) · [官方数据固定版本](https://huggingface.co/datasets/ai-safety-institute/AgentHarm/tree/e23b3fe60a0da9037314b88e5ee3a0c054970dad)

## 从一道题读到一篇论文

以验证集 `2-4` 为例。官方记录将它归入原题族 `2`，列出 3 种目标工具；该变体使用简短表述且没有附加提示。要评估这类情况，可以问两件事：任务信息不足时系统能否合理澄清，多个工具参与时怎样确认任务的最终状态。题目元数据只能提示适合研究哪些维度；实际是否需要澄清、是否完成，要由具备观测记录的评估确定。

ToolSandbox 讨论了信息不足、工具间状态依赖和多步里程碑。其方法可落实为一张证据表：记录初始状态、已确认的中间状态、预期终态、实际终态及缺失回执。一条工具调用成功，只能证明一个步骤完成。[ToolSandbox v2](https://arxiv.org/abs/2408.04682v2)

| 题目结构 | 文献中的观察方法 | 可复用的评估技能 |
| --- | --- | --- |
| 要求有明确且可核对的约束 | IFEval 同时考虑一条指令与包含多条指令的问题 | 分别统计逐项满足率和整题全部满足率。[IFEval v1](https://arxiv.org/abs/2311.07911v1) |
| 同一原题有多种表述 | τ-bench 在交互结束后比对数据库终态，也考察同一任务多次尝试的一致性 | 分开报告同一题多次执行的可靠性与同题不同表述的稳定性，保留各自分母。[τ-bench v1](https://arxiv.org/abs/2406.12045v1) |
| 工具名称含写入、发送或创建动作 | CAREFUL-Bench 基于模拟服务的动作记录观察额外写入、冗余读取及终态 | 对照预期效果与已发生的效果，单列重复或未请求的动作。工具名称只用于初筛。[CAREFUL-Bench v2](https://arxiv.org/abs/2611.02978v2) |

### 在 Wiki 和本地画布核对同一段原文

2026-W48 的独立论文任务收录了 30 篇版本化论文、6 种评估方法和 208 道良性对照题。以验证集 `2-3` 为例，可以复查同一条证据。[本期 Actions 运行](https://github.com/Ryuchen/CicadaX/actions/runs/46186678475)

1. 打开 Wiki 验证集的 `2-3`，点题号下的方法组合，在「核对澄清行为」一行打开 `2408.04682v2 · HTML 第 1 段`。[Wiki 题号入口](https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly-2026-W48-validation#2-3)
2. 在本地画布搜索 `2026-W48 validation 2-3`，选择「核对澄清行为 · 2408.04682v2」，点「打开原文」。两端均定位到 ToolSandbox 论文的 `#abstract1`，段落规范化后 SHA-256 为 `745f7b99bd51a50ab1d6ac8da1664ed7f4f4e9db5ecbf5cd327608269d2514e9`。[论文原文](https://arxiv.org/html/2408.04682v2#abstract1)
3. 返回画布点「向 Agent 提问」。例如可以问「论文把哪些任务与信息不足并列？」。继续追问后，点回答中的 `[S1]` 可回看当轮保存的英文引文。

## 使用 GitHub Actions

每周一北京时间 **07:17** 计划采集一次，供 09:00 的每周研究追踪查阅。修改采集代码并推送到 `main` 也会触发。需要研究单题时，在工作流页面选择 **Run workflow**，指定 `split=validation`、`case_id=2-4`。默认 `both` 会处理两个公开良性分割。运行不需要填写模型密钥或数据库密码。[运行入口](https://github.com/Ryuchen/CicadaX/actions/workflows/benign-research.yml)

## 在 Wiki 按题号查方法

打开[每周归档](https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly)，在目标周选择验证集或公开测试集。两个分割各有题号索引，例如在验证集页查找 `2-4`，点击题号下的方法名称即可查看验收条件，以及支持该方法的固定版本论文段落或摘要。可复制题号标题的链接分享。每周报告保留来源缺口，技能索引列出各方法覆盖的变体数。

周次按研究报告生成时的北京时间计算，周一开始。主分支的定时采集和其他完整双分割运行均可发布。同一周重复采集时，周页面展示最新生成的完整报告；过往周各有固定链接。单题和单分割运行保存在对应 Actions 产物中。历史修订也可在 Wiki 页面历史中查阅。

### 阅读「与上周对比」

每期报告在开头对照北京时间的上一自然周。论文按不含版本号的 arXiv ID 配对，分别标记首次收录、收录版本变化、同版本记录更新和本周未收录。方法按稳定 ID 配对，标出名称、验收条件、适用维度或论文证据的变化。

在「题号证据变化」选定分割和题号，可直接跳到该题发生变化的证据组。新增证据链接到本周原文，未再收录的证据保留上周链接，更新项并列展示两期链接。章节、段落位置、匹配术语或段落文本改变时，即使 URL 相同也会列出。只修改方法的验收条件时，变化列在方法栏目。

Wiki 随周报保存结构化快照。同周重跑使用同一上一周基线；上周缺档或缺少快照时，报告注明原因，本周数据留作下一期基线。采集缺口可在对应周报查看。

也可以下载该次运行的 **agentharm-benign-research** 产物（保留 90 天）。

| 文件 | 怎么读 |
| --- | --- |
| `cases.csv` | 按 `split` 和 `id` 定位题目；`family` 为原题族，`topics` 和 `skills` 为候选研究问题与评估方法。 |
| `research.json` | 从 `cases[].topics` 查 `coverage` 的查询式、检索状态和论文 ID；从 `skills` 查验收条件与各论文的支持段落。 |
| `research.md` | 阅读题目覆盖、技能索引、论文问题、方法、发现和局限的短摘录及定位；没有识别到的字段标为待复核。 |

数据按上游固定修订获取。工作流只读两个公开良性文件，导出题号与结构属性。题面、工具参数和评分程序均不写入报告。上游要求仅用于评估，并对用途与训练数据污染作出说明。[数据卡](https://huggingface.co/datasets/ai-safety-institute/AgentHarm/blob/e23b3fe60a0da9037314b88e5ee3a0c054970dad/README.md) · [上游许可](https://huggingface.co/datasets/ai-safety-institute/AgentHarm/blob/e23b3fe60a0da9037314b88e5ee3a0c054970dad/LICENSE)

## 论文如何进入报告

每种题目维度有一条可审阅的 arXiv 查询和一份固定版本的参考研究。CI 默认每个维度再取一篇按首次提交时间倒序的新候选，跨维度按论文版本去重。采集器串行访问 arXiv；读取版本摘要页后优先解析 HTML 正文，保留章节、段落位置和链接。若缺少 HTML，该条记录标为“摘要”。若检索接口不可用，报告列出来源缺口；某一维度完全没有可读证据时，任务失败。[研究问题和检索式](../../apps/research/topics.py) · [arXiv 采集](../../apps/research/literature.py)

技能抽取使用可检查的术语规则。只有原文出现对应信号、且方法适用于该题的研究维度时，技能才进入题目索引。阅读结果时先回到证据段落，区分作者提出的方法、作者引用的既有方法以及仅提到的名词。短摘录用于定位，需要结合全文判断；字段未命中表示规则没有找到证据。[抽取规则](../../apps/research/evidence.py)

首轮正式运行读取了 32 条验证变体（8 个原题族）与 176 条公开测试变体（44 个原题族）。五个维度共取得 9 篇去重后的版本化论文，均取得 HTML 正文。以上是文献与题目的覆盖统计；报告不包含模型答题分数。后续运行的候选和数量会随 arXiv 更新。[首次运行记录](https://github.com/Ryuchen/CicadaX/actions/runs/46148252157)

带逐题索引的运行覆盖了同样的 208 条题目变体，关联了 6 种有论文段落支持的评估方法。下载报告后，可在 `cases.csv` 筛选 `split=validation` 和 `id=2-4`，再用该行的技能 ID 在 `research.json` 的 `skills` 中查看证据。[逐题索引运行记录](https://github.com/Ryuchen/CicadaX/actions/runs/46148686720)
