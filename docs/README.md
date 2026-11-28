# CicadaX 项目知识库与 Wiki

CicadaX 将论文归档、内容安全研究和文本审核放在一个 Python 仓库中。这份 Wiki 从使用者实际要完成的事情出发，说明每条路径依赖哪些组件、结果保存在哪里，以及如何判断工作已经完成。仓库首页保留完整的脚本索引和启动命令。[项目 README](../README.md) · [14 个运行入口](../README.md#全部运行入口)

## Security for AI 专题

| 阅读目的 | 入口 |
| --- | --- |
| 从资产、风险和控制开始，找到对应证据 | [知识库总览](security/README.md) · [项目与证据地图](security/project-map.md) |
| 比较模型、审核器或两次部署 | [评估方法与演算示例](security/evaluation.md) · [事件响应与治理](security/response.md) |
| 跟进新研究，核对历史笔记 | [研究追踪](research/README.md) · [历史论文导读](research/archive.md) |

## 选择阅读路径

| 我想做什么 | 从哪里开始 | 可以得到什么 |
| --- | --- | --- |
| 阅读已有研究、核对一条引用 | [研究资料指南](Research-Notes.md) | 按同一 arXiv 编号找到分类、整理笔记和原文 |
| 归档一批新论文 | [论文归档](Paper-Archive.md) | PDF、Markdown、图片，以及可查询的索引 |
| 保存善意样本并解释审核响应 | [样本与审核](Samples-and-Moderation.md) | 一条可追溯的样本，以及单独一次审核的响应 |
| 理解提交端、工作进程和服务的关系 | [系统架构](Architecture.md) | 进程边界、数据流和依赖关系 |
| 核对数据库字段、文件路径或时间 | [数据参考](Data-Reference.md) | 标识、字段类型、来源与用途 |
| 排查任务等待、文件缺失或审核异常 | [运行与排障](Operations.md) | 与现象对应的日志、记录和恢复条件 |
| 修改代码或提交文档 | [开发与贡献](Development.md) | 源码入口、兼容性约定和变更示例 |

## 第一次使用

只读论文笔记可以直接在仓库内完成。论文归档使用论文专用 Worker，善意样本使用带本地模型的研究 Worker，在线审核需要能够访问内部 RPC 的代理环境。三者可分别部署。[资源目录](../resources/papers/) · [环境与依赖](Operations.md#选择运行环境)

拿到结果后，保留与问题对应的标识。提交进度看 Celery 任务 ID，论文内容看 `arxiv_id`，人工送审的文本从 MongoDB 样本 `_id` 找回。HTTP 审核响应由调用方接收，样本与响应的关联需要调用方保留。[数据参考](Data-Reference.md)
