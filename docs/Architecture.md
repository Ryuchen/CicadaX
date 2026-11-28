# 系统架构

论文和样本生成走 Celery 批处理，审核代理走 HTTP 请求。选择哪个入口，决定了需要启动什么进程、在哪里看结果，以及故障会影响哪部分工作。

```mermaid
flowchart LR
    producer["批处理提交端"] -->|任务消息| broker[("Redis DB 4")]
    broker --> paper["论文 Worker"]
    broker --> research["研究 Worker"]
    paper -->|PDF 与转换产物| files["共享文件系统"]
    paper -->|论文索引| mongo[("MongoDB")]
    research -->|生成文本| model["本地模型"]
    research -->|样本记录| mongo
    paper --> backend[("Redis DB 5")]
    research --> backend
    backend -->|任务返回值| producer
    caller["审核调用方"] -->|单条文本| proxy["HTTP 代理"]
    proxy -->|审核请求| rpc["内部 RPC"]
    rpc -->|业务结果| proxy
```

独立的善意样本 Worker 可以使用 `run_harmless_task:app` 订阅原队列。它按进程在首次使用时加载模型和 MongoDB。GitHub Actions 上的 AgentHarm 良性题研究只读取评测元数据与 arXiv 文献，在 Actions 产物里保存题号、证据和评估技能。[题目研究指南](research/2026-11-AgentHarm.md)

## 进程与职责

| 边界 | 源码入口 | 行为 |
| --- | --- | --- |
| 论文提交端和专用 Worker | [run_arxiv_task.py](../run_arxiv_task.py) | 同一个 Celery 应用注册检索和转换任务。提交端发出任务链后等待末步结果 |
| 通用研究 Worker | [cicadax/celery.py](../cicadax/celery.py) | 显式注册研究任务，初始化 Redis、MySQL、MongoDB 会话以及默认本地模型 |
| 审核代理 | [scripts/run_waf_proxy.py](../scripts/run_waf_proxy.py) | 导入应用时创建 RPC 客户端，请求抵达后转发文本并返回上游结果 |
| 调度 | [configs/envs.py](../configs/envs.py) | Beat 单独运行时按 `Asia/Shanghai` 的 03:00 投递论文检索任务。手动归档入口另外串联转换步骤 |

研究 Worker 在同一段初始化逻辑中创建三个存储会话。任一初始化失败都可能使整个会话池缺失，模型初始化则有独立的异常处理。Worker 启动后，结合具体任务日志和持久化结果判断可用性。[初始化实现](../cicadax/celery.py) · [运行与排障](Operations.md)

## 结果的生命周期

- **队列与返回值**使用 JSON 序列化。Redis 库 4 传递消息，库 5 保存 Celery 任务状态和结果，默认结果保留三小时。[队列配置](../configs/envs.py)
- **论文和样本**分别在 MongoDB 中保存元数据与生成记录。论文正文和图片位于文件系统，多机部署需要能够按同一绝对路径访问文件。[数据参考](Data-Reference.md)
- **审核请求**在一个 HTTP 往返内完成。把某条已保存样本送审是调用方显式发起的动作，代理代码只负责调用上游并返回响应。[样本与审核](Samples-and-Moderation.md)

## 阅读代码

`apps/tasks/` 放置任务实现，`apps/core/database/` 提供存储客户端，`apps/core/models/` 提供 Torch、Ollama、火山方舟和 Gemini 适配器。独立的 `Canvas` 负责解析绘图描述并构造掩码，可单独阅读。历史研究脚本的职责、输入和产物在仓库首页逐项列出。[任务目录](../apps/tasks/) · [模型适配器](../apps/core/models/) · [运行入口索引](../README.md#全部运行入口) · [开发与贡献](Development.md)
