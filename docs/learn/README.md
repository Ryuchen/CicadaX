# 蝉知学习路径

| 方向 | 建议阅读顺序 | 学习产出 |
| --- | --- | --- |
| Security for AI · 保护 AI 系统 | 权限边界 → 会话重建 → 诱饵归因 → 操作审批 → 良性对照 → 检索权限与缓存 | 一份包含授权范围、动作回执和未知结果的评估记录 |
| AI for Security · 用 AI 做安全分析 | 检索分诊 → 终端遥测 → 制品分析 → 事件交接 → 告警排序 → 分析员反馈 | 一份能复核引文、标明采样分母并交给下一位分析员的分诊记录 |

两条路径可使用同一情景。先检查助手能读取哪些工单、如何隔离租户，再检查它对告警的解释引用了哪些记录、是否漏掉阈值以下的事件。课程中的数字与情景用于练习。分析生产数据时应记录自己的分母、时间范围和独立判据。

每课包含学习目标、三个流程节点、两段阅读、一个情景和一道带解析的题目。维护者同步编辑中英文目录，并保留稳定的课程 ID，使已有笔记仍能关联到对应课程。[中文课程](zh.json) · [English curriculum](en.json)

周报提供带版本的论文和段落位置，可从良性对照题扩展阅读。继续阅读风险治理和日志采集时，可参考下列原始资料。[GitHub Wiki 周报](https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly) · [NIST AI RMF](https://www.nist.gov/itl/ai-risk-management-framework) · [CISA 事件日志指南](https://www.cisa.gov/resources-tools/resources/best-practices-event-logging-and-threat-detection)
