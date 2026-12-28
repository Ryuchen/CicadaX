# Security for AI 与 AI for Security 研究追踪

从这里查阅有日期的研究简报、持续更新的检索入口和项目已有的文献。每期简报保留实际核对的版本、作者测量的对象、适用范围，以及与 CicadaX 的关系。

| 入口 | 时间范围与用途 |
| --- | --- |
| [AgentHarm 每周论文报告与评估技能](https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly) | 按周选择验证集或公开测试集，从题号查验收条件与论文原文 |
| [历史资料与代表作](archive.md) | 2023–2025 年 245 组配对笔记的覆盖范围与专题阅读路径 |
| [Security for AI 知识库](../security/README.md) | 进入相应的控制、评估、运行或事件响应专题 |

## 每周主题目录

以英文课程的 `track` 和 `concepts` 为准，同名概念在两个方向分别设问。下表中的主题共享一套桌面脑图、GitHub Actions 周报和每周简报目录。[课程数据](../learn/en.json) · [逐主题问题与检索词](../../apps/research/knowledge.py)

| 方向 | 当前每周主题 |
| --- | --- |
| Security for AI | Access control、Agent state、Trace evidence、Evaluation design、Canary signals、Retrieval and grounding |
| AI for Security | Retrieval and grounding、Incident analysis、Trace evidence、Artifact assurance、Evaluation design |

GitHub Actions 于北京时间每周一 07:17 运行。每个分支按方向词和主题词查询 arXiv，API 不可用或未命中时再筛选公告 RSS。结果按版本去重，从摘要或正文中选取含主题词的原文，保存章节、段落号、链接及整段 SHA-256。提炼阶段标记方法、发现、局限和其他观察，并列出尚未定位的证据类型。查询按最近提交排序，也允许沿用有明确标记的基准参考文献。[每周工作流](../../.github/workflows/benign-research.yml)

每个有可定位原文的分支由 Actions 在 CPU 上运行固定版本的 FLAN-T5-base，生成英文模型综合。周报把模型文字与原文分开展示，附本次模型实际读取的论文链接。模型输出只有标点、复述问题或重复句子时，采集器改用一篇论文的原文重试一次。若仍无法生成可读总结，周报保留原文证据并标明总结暂缺。已展示的总结仍需对照来源复核。无证据的主题照常列出；网络故障写入覆盖说明。Wiki 快照的 `knowledge_topics[方向][概念]` 保存课程 ID、查询、候选、原文和模型版本。原有题号、评估技能和桌面 1.5 的段落入口继续使用原快照格式。[模型版本](https://huggingface.co/google/flan-t5-base/tree/7bcac572ce56db69c1ea7c8af255c5d7c9672fc2)

### 按主题追踪 X（Twitter）

论文工作流只更新论文、方法和题号证据，保留同周已归档的帖子。需要更新 X 时，在 GitHub Actions 手动运行 **Archive weekly X posts**。这项任务可以先于论文周报运行，按北京时间的 ISO 周独立归档，再由桌面主题页读取。单个主题采集失败时，保留该周上次成功的记录和时间。[X 归档工作流](../../.github/workflows/weekly-x.yml)

桌面主题页提供 X 实时搜索。需要自动收录时，在仓库 **Settings → Secrets and variables → Actions** 添加仓库密钥 `X_BEARER_TOKEN`，使用有 Recent Search 读取权限的 X 开发者应用签发的 Bearer Token。每次采集按近期排序，每个方向与主题组合最多归档 10 条过去七天的帖子 ID，点击链接在 X 查看原帖。未配置、权限不足、限流和成功但无匹配分别记录。论文的证据抽取和模型综合使用论文原文。[X Recent Search](https://docs.x.com/x-api/posts/search-recent-posts)

## 研究简报

[12 月 14 日主题核对](2026-12.md#12-月-14-日周核对)覆盖 [Security for AI 六个主题](2026-12.md#security-for-ai)和 [AI for Security 五个主题](2026-12.md#ai-for-security)。本期选读 13 篇预印本，比较权限、记忆与事件证据，另列[四项版本变化](2026-12.md#版本和来源核对)和[两条 X 原帖与归档缺口](2026-12.md#x-动态)。

[11 月 30 日主题核对](2026-11.md#11-月-30-日周核对)覆盖两方向的 11 个主题，补录隔离审计、语义披露和事件证据对齐三项研究，另列 W49 快照与 X 原帖核验情况。

[浏览全部简报源文件](./)

[Wiki 研究追踪目录](https://github.com/Ryuchen/CicadaX/wiki/Research-Watch#研究简报)按简报文件名倒序列出各期。

## 持续发现

| 跟踪线 | 定期检查的原始来源 | 初筛问题 |
| --- | --- | --- |
| 运行时权限、检索与工具 | [arXiv · prompt injection，按公告时间](https://arxiv.org/search/?query=prompt+injection&searchtype=all&order=-announced_date_first) · [cs.CR 新稿与修订](https://arxiv.org/list/cs.CR/recent) | 是否观察到真实的授权或副作用？论文的环境是否有合法对照任务？ |
| 审核、过度拒绝与多语种 | [arXiv · over-refusal](https://arxiv.org/search/?query=over-refusal&searchtype=all&order=-announced_date_first) · [ACL Anthology](https://aclanthology.org/) | 被评测的是输入、回答、拒绝行为还是业务任务？正常集如何组成？ |
| 训练数据、隐私与模型制品 | [arXiv · model privacy](https://arxiv.org/search/?query=model+privacy&searchtype=all&order=-announced_date_first) · [USENIX Security](https://www.usenix.org/conferences/byname/108) | 泄露如何观测？是否记录模型修订、训练数据来源与样本重复？ |
| 视觉语言与模型可用性 | [arXiv · multimodal safety](https://arxiv.org/search/?query=multimodal+safety&searchtype=all&order=-announced_date_first) · [cs.LG 近期稿件](https://arxiv.org/list/cs.LG/recent) | 改变图像证据、语言或输入长度后，结论是否仍成立？ |
| 框架、术语与实践 | [NIST AI RMF](https://www.nist.gov/itl/ai-risk-management-framework) · [OWASP GenAI](https://genai.owasp.org/) | 发布者、版次、发布日期是什么？适合更新哪一条控制？ |

这些查询提供候选，单个关键词会遗漏同义概念。供订阅器使用的分类源有 [cs.CR RSS](https://rss.arxiv.org/rss/cs.CR) 和 [cs.CL RSS](https://rss.arxiv.org/rss/cs.CL)。已知论文还要回看 arXiv 的 Submission history；只检索首次提交日期会漏掉旧论文的新版本。[arXiv API 手册](https://info.arxiv.org/help/api/user-manual.html)

## 每周怎样更新

本项目的 Codex 研究追踪安排在每周一 09:00（北京时间），更新结果写入此目录。GitHub 读者也可以直接使用上表的查询和订阅源。

1. 从两大方向的主题目录逐项查阅周报，沿原文定位复核证据与模型综合，记录每个主题的覆盖情况。AgentHarm 良性对照题用于补充可追溯的评估案例。[读报告的方法](2026-11-AgentHarm.md)
2. 从上期**核对日期**起检索，窗口向前重叠七天，兼顾索引延迟；首次维护或中断多周时从最后一次成功核对的日期补齐。研究集选择新提交、修订或正式发表且确实改变专题判断的条目。
3. 回到作者的版本页、出版社或标准发布方。用不带版本的 arXiv ID 或 DOI 去重，另记核对的版本与日期。同篇会议版与预印本并列，修订或撤稿在旧条目旁留下更正。只看过摘要的条目标注“摘要级”；引用具体实验配置应定位至正文表格或章节。
4. 写明任务、样本或环境、如何观察结果，以及至少一项外推限制。有相反结果时先比对测量对象、对照组和模型版本。来源不可访问时记录缺口，留待下一期复核。
5. 在 `docs/research/YYYY-MM.md` 追加带日期的小节，新月份创建同格式的文件，用一级标题写出该期名称。把改变设计判断的结论链接回相关专题。已核对且没有实质新增时只记覆盖窗口、来源与“无新增”；来源故障单列，避免误报无新增。
6. 将简报提交或合并到 `main`。GitHub Actions 会从本目录的 Markdown 文件生成对应 Wiki 页面，刷新本页的线上简报列表和侧边栏的“研究追踪”目录。同一月份的追加内容沿用原页面地址。发布记录与手动补发入口见 [Wiki 同步工作流](https://github.com/Ryuchen/CicadaX/actions/workflows/research-wiki.yml)。需要保存全文时再使用项目论文归档流程。归档任务原有的关键词、返回上限和 Celery Beat 单步检索与人工选读承担不同职责。[论文归档](../Paper-Archive.md)

### 可复制的研究条目

| 核对日期、题名和版本 | 研究问题与观察对象 | 作者发现及定位 | 适用条件与局限 | CicadaX 对应组件和待补证据 |
| --- | --- | --- | --- | --- |
| YYYY-MM-DD，作者，固定版本或 DOI，预印本/正式出版/指南 | 模型、数据、人群或工具环境 | 摘要 / 章节 / 图表，说明实际测量值的含义 | 语种、模型、样本、代理指标、可见范围 | 当前源码或专题链接，以及仍需测量的结果 |
