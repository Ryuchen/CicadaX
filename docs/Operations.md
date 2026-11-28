# 运行与排障

诊断前先记录所用入口、启动时间、任务 ID，以及已知的论文编号或样本 `_id`。批处理首先看工作进程日志，文件与数据库用来确认实际产物，HTTP 审核则从代理响应开始排查。

## 选择运行环境

| 路径 | 需要的组件 | 关键条件 |
| --- | --- | --- |
| 阅读已有笔记 | GitHub 或本地仓库 | 可直接浏览 Markdown |
| 论文归档 | Python 3.10、Celery、Redis、MongoDB、arXiv 客户端、Marker | 提交端与 Worker 访问同一 Redis，转换 Worker 有本地目录写权限和可用权重 |
| 善意样本 | 专用 Worker、Redis、MongoDB、Torch 模型及种子文件 | 使用 `run_harmless_task:app` 时按需加载模型与 MongoDB；原通用 Worker 仍沿用 MySQL 等依赖 |
| 内容审核代理 | FastAPI、Uvicorn、Pydantic、内部 RPC SDK | 代理启动时创建 RPC 客户端，环境需要能够访问其上游 |

`environment.yml` 记录的是原 Linux x86-64 和 CUDA 环境。论文专用应用可按 README 的较小依赖集单独搭建。本机示例默认使用 Redis 6379 和 MongoDB 27017，MySQL 组件默认使用端口 3306，账户与密码由部署环境注入。[安装与配置](../README.md#配置与凭据) · [环境快照](../environment.yml) · [项目设置](../configs/settings.py)

## 从现象定位问题

| 现象 | 先看哪里 | 如何判断下一步 |
| --- | --- | --- |
| 论文提交后一直等待 | 提交端的任务 ID、Worker 启动日志、两端 Redis 地址 | 确认 Worker 正在消费 `paper_processing_queue`。已打印 ID 说明任务已投递，提交端还在等待结果 |
| 检索正常但没有新文件 | 提交端是否显示 `No matching papers`，同名 PDF 是否已经缓存 | 空清单会正常结束。命中缓存时会复用已有非空 PDF |
| 部分论文失败 | 异常里的 `arxiv_id`、对应 PDF、转换日志、MongoDB 连接 | 其余已成功归档项会保留。按失败编号核对，无需清空整批数据 |
| MongoDB 有路径，另一台机器打不开 | 在写入记录的 Worker 主机核对绝对路径 | 比较共享卷和挂载点。单独复制数据库不会复制正文与图片 |
| 善意样本未生成 | 任务结果、异常类型和所选数据库 | `None` 表示没有生成完整样本，数据库异常表示写入失败。旧 Worker 可能只记录写入错误，滚动部署时核对 Worker 版本 |
| 审核代理在导入时退出 | 内部 SDK 是否可导入、RPC 客户端能否初始化 | 代理需要部署方的 SDK 和服务。论文归档可单独运行 |
| HTTP 200，但无法解释审核结论 | 响应体中的 `code`、`msg`、`response` | 区分 HTTP 状态、上游业务结果与客户端生成的错误码。[审核接口](Samples-and-Moderation.md#http-内容审核) |

## 重试与日志

重新运行论文提交脚本会按当时的时间重新检索，滚动窗口可能得到不同的清单。针对同一批 PDF 排查时，保留原来的 `arxiv_id`、`pdf_path` 和检索元数据。转换成功但入库失败时，已发布的同名 Markdown 可以复用。重复运行善意样本任务可能新增文档，核对时应保存具体的 `_id`。[归档实现](../apps/tasks/paper/tasks.py) · [样本实现](../apps/tasks/harmless/tasks.py)

默认日志在仓库根目录的 `logs/`。综合日志 `cicada-x.log` 按 10 MB 轮换、保留 7 天，错误日志 `error.log` 按 5 MB 轮换、保留 30 天。共享排障信息时，提供时间、任务标识、异常类型与脱敏消息。连接口令、模型密钥和完整送审文本留在受控环境。[日志设置](../configs/settings.py)
