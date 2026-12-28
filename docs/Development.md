# 开发与贡献

用一项可观察的结果说明任务，写清约束和验收依据。仓库的架构和安全边界见 [AGENTS.md](../AGENTS.md)。

> 示例任务：从旧对话追问时，新回答的 `[S1]` 应指向本轮选中的原文。切换画布并重新打开知识库后，原分支和新分支仍能各自找回引文。用临时知识库和本地检索验证，全程不上传笔记。

| 想改动的行为 | 相关入口 | 需要一起核对的约定 |
| --- | --- | --- |
| 追问、画布和引文 | [会话架构](../desktop/docs/session-architecture.md)、[提问快照](../desktop/lib/backend/agent_request.dart) | 切换选中项或稍后回填答案时，分支和引文仍属于发出问题的那一轮 |
| Obsidian 读写 | [知识库](../desktop/lib/backend/obsidian_vault.dart)、[笔记](../desktop/lib/backend/vault_notes.dart) | 用户在外部编辑、改名或删除笔记后，再次保存的结果 |
| 检索时间窗或批次提交 | [论文入口](../run_arxiv_task.py)、[任务实现](../apps/tasks/paper/tasks.py) | 提交端如何解释空清单、逐篇失败以及最终返回值 |
| 论文索引或落盘格式 | [数据参考](Data-Reference.md)、[MongoDB 客户端](../apps/core/database/mongodb/client.py) | 原有 `_id` 类型、按 `arxiv_id` 更新、文件发布和入库的先后顺序 |
| 善意样本生成或字段 | [任务实现](../apps/tasks/harmless/tasks.py)、[提交端](../run_harmless_task.py) | 标签缺失、写库异常、任务返回字典与持久化文档之间的差异 |
| HTTP 审核协议 | [代理](../scripts/run_waf_proxy.py)、[客户端](../apps/core/shield/shield.py) | 请求字段、上游业务结果、客户端本地错误与意图识别的返回类型 |
| 论文资料或分类 | [研究资料指南](Research-Notes.md) | 同编号文件、原文版本、结论依据 |

## 防御模块与兼容入口

| 边界 | 实现位置 | 保留的入口和数据 |
| --- | --- | --- |
| 论文采集与归档 | [文件发布](../apps/tasks/paper/files.py)、[MongoDB 研究记录](../apps/core/database/mongodb/research.py) | `run_arxiv_task:app`、两个原 Celery 任务名、历史 ObjectId 与按版本的 `arxiv_id` |
| 善意样本 | [任务实现](../apps/tasks/harmless/tasks.py)、[按进程加载资源的专用 Worker](../apps/tasks/harmless/worker.py) | `run_harmless_task.py`、`harmless_content_generate_task`、已有队列与集合字段 |
| 文本模型 | [生成接口与消息](../apps/core/models/messages.py)、[提供方适配器](../apps/core/models/) | Torch、Ollama、Gemini、Volcengine 的 `generate(user_prompt, system_prompt)`；意图审核支持注入同契约的模型 |
| 内容审核 | [HTTP 客户端](../apps/core/shield/http_client.py)、[意图判定](../apps/core/shield/intent.py)、[RPC 传输](../apps/core/shield/rpc.py) | 原 `shield` 导入、`scripts.run_waf_proxy:app`、`POST /evaluate` 和原业务返回字段 |
| 题目驱动的文献研究 | [研究入口](../apps/research/__main__.py)、[证据抽取](../apps/research/evidence.py) | GitHub Actions 独立执行；产物按数据集修订、题号和论文版本关联，独立于 Celery 与模型服务 |

## 一个独立模块的例子

`Canvas` 只需要 NumPy 和 Python 标准库。可以直接给它一条全局画布描述，查看下游图像模块接收的初始数组和掩码。[Canvas 源码](../canvas.py)

```python
from canvas import Canvas

canvas = Canvas()
canvas.set_global_description(
    description="蓝天下的草地",
    detailed_descriptions=["远处有一排树"],
    tags="landscape",
    HTML_web_color_name="skyblue",
)
inputs = canvas.process()
```

`inputs["initial_latent"]` 是形状为 `(90, 90, 3)` 的 `uint8` 数组。`bag_of_conditions` 第一项含全局掩码，每个局部描述增加一项区域掩码。另一个入口 `from_bot_response()` 读取模型返回的 Python 围栏，识别画布声明及两个绘图方法的字面量参数。维护这个入口时，应保留其对语法树的显式解析边界。[系统架构](Architecture.md)

## 审阅一项改动

- **代码变更**写明正常输入、失败时的表现以及已有数据是否仍然可读。例如，变更论文主键时，要考虑已经使用 ObjectId 的归档。样本字段的变更则涉及 Celery 返回值与 MongoDB 文档。
- **问题报告**写清复现条件、预期和实际结果。日志保留定位问题所需的异常类型、时间和关联标识，去掉凭据和私人笔记。
- **学习记录变更**使用临时知识库验证新旧请求、两端轮流写入、外部改稿和中断恢复。测试入口与试点条件见[研究工作流验收](../desktop/docs/research-acceptance.md)。
- **文档变更**只更新受影响的说明。工作台操作见[桌面手册](../desktop/README.md)，新增运行入口时更新[运行入口索引](../README.md#全部运行入口)。

项目的代码许可证仍待维护者声明。涉及第三方论文、数据和模型时，可在贡献中附上原始出处及适用许可，便于维护者核对。[项目许可说明](../README.md#许可)

## 更新知识库

改动影响已记录的研究结论时，核对[项目与证据地图](security/project-map.md)和引用该行为的专题。补充外部研究时，按[研究追踪规则](research/README.md)登记实际阅读版本、证据位置和外推限制，再将文章关联到能受益的项目问题。
