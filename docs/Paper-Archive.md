# 论文归档

一次手动归档会把论文文件放到共享目录，再将可按 arXiv 编号查询的元数据写入 MongoDB。只阅读仓库已有的论文笔记，可以直接进入研究资料目录。[研究资料指南](Research-Notes.md)

## 提交一次归档

准备 Python 3.10 环境、Redis 和 MongoDB。转换任务所在的 Worker 还需要 Marker 及其权重。安装命令和依赖版本在仓库首页维护。[安装步骤](../README.md#运行论文归档)

在第一个终端运行论文 Worker，在同一个仓库的第二个终端提交任务。

```bash
# 终端一
python -m celery -A run_arxiv_task:app worker -Q paper_processing_queue --pool=solo -l INFO
```

```bash
# 终端二
python run_arxiv_task.py
```

入口默认检索最近 10 天，按提交时间倒序取最多 10 篇。多个关键词用 OR 组合，可选的类别条件与关键词、UTC 时间窗共同生效。需要调整范围时，查看入口传给检索任务的 `keywords`、`days_ago`、`max_results`。这些值在 Python 调用里配置。[提交入口](../run_arxiv_task.py) · [检索与转换实现](../apps/tasks/paper/tasks.py)

## 一篇论文如何落盘

1. 检索任务保存 arXiv 返回的编号、标题、作者、摘要和分类。下载使用临时目录，文件完成后才放到 `resources/papers/download/`。旧版保存在 `resources/papers/` 根目录的同名非空 PDF 也可以复用。
2. 转换任务从清单中的 `pdf_path` 打开文件。Marker 在临时目录生成正文和附属文件，再将完整目录发布到 `resources/papers/extract/<文件编号>/`。已存在的同名 Markdown 是复用转换结果的判断条件。
3. Worker 最后按 `arxiv_id` 更新或插入 `arxiv_papers` 记录。新版记录使用论文编号作为新文档的主键，既有记录继续保留原来的 `_id`。旧式编号中的斜杠仅在本地文件名里替换为下划线。[数据参考](Data-Reference.md)

## 判断结果

| 观察到的结果 | 含义 |
| --- | --- |
| 终端报告 `No matching papers` | 检索清单为空，转换任务返回 `False` |
| 终端报告 `Paper archive complete` | 本批所有记录完成文件发布和写库，末步返回 `True` |
| 末步异常含 `Failed to archive` 和论文编号 | Worker 已继续处理其余论文，失败项汇总在批末。先按编号检查文件与数据库 |
| 检索、数据库连接或模型初始化时即异常 | 故障发生在批处理前段。此时可能没有逐篇失败清单 |

在默认数据库中查看最近归档的记录，再到运行 Worker 的文件系统打开 `local_markdown_path`。Redis 中任务结果过期后，这两处仍可用于核对。[运行与排障](Operations.md)

```javascript
db.getSiblingDB("cicadax").arxiv_papers.find(
  {}, { _id: 0, arxiv_id: 1, processed_at: 1, local_markdown_path: 1 }
).sort({ processed_at: -1 }).limit(5)
```
