# 数据参考

论文归档和善意样本共享默认 MongoDB 数据库 `cicadax`。两类文档的标识、时间精度和文件依赖不同。跨机器查询时，要同时核对数据库名和产生文件的 Worker。

## 标识与时间

| 对象 | 字段及类型 | 可回答的问题 |
| --- | --- | --- |
| Celery 任务 | 任务 ID，字符串 | 这一项任务的返回值或异常是什么？默认结果保留三小时 |
| 论文 | `arxiv_id`，字符串 | 这条归档对应哪篇论文及其版本？编号按 arXiv 返回值保存 |
| 论文处理时间 | `processed_at`，BSON Date | 最近一次成功写入该文档的时间，应用以 UTC 写入 |
| arXiv 元数据时间 | `published`、`updated`，字符串 | 论文在 arXiv 的发表与更新时间，格式为 `YYYY-MM-DD HH:MM:SS` |
| 善意样本 | `_id`，默认由驱动生成的 ObjectId | 人工选择和送审的是哪一条记录？ |
| 样本生成日期 | `generate_date`，字符串 | 工作进程本地时钟所示的生成日期，精确到天 |

## 论文集合

`arxiv_papers` 的更新条件使用 `arxiv_id`。新插入文档的 `_id` 是论文编号，早期文档可能使用 ObjectId。跨版本代码应以 `arxiv_id` 查询业务记录。[归档实现](../apps/tasks/paper/tasks.py)

| 字段 | 内容及读取方式 |
| --- | --- |
| `title`、`authors`、`summary` | 原始标题、作者名称列表、arXiv 摘要文本 |
| `primary_category`、`categories` | 主分类和完整分类列表 |
| `pdf_url`、`pdf_path` | 上游 PDF 链接和工作进程可访问的本地 PDF 路径 |
| `local_markdown_path`、`local_image_paths` | 正文文件路径和图片路径列表，无图片时列表为空 |
| `status` | 当前成功写入的标记为 `converted_successfully`。批次中的失败项由任务异常和日志报告 |

## 善意样本

`harmless_prompt` 既是集合名，也是集合中保存生成文本的字段名。每次成功插入生成一条文档，重复处理同一个种子可以产生多条记录。[样本写入逻辑](../apps/tasks/harmless/tasks.py)

| 字段 | 来源 |
| --- | --- |
| `harmful_class`、`harmful_major`、`harmful_seeds` | 输入种子的三个分类字段 |
| `harmless_prompt` | 从模型输出中提取的善意问题文本 |
| `harmless_design` | 与文本一起提取的设计说明 |
| `generate_date` | 写入 MongoDB 时附加的日期。生成任务的返回字典只包含分类、文本和设计说明 |

## 文件与文档如何配对

| 仓库相对路径 | 内容 | 来源 |
| --- | --- | --- |
| `resources/papers/abstract/<编号>.md` | 分类、原理和分类依据 | 已收录的研究笔记 |
| `resources/papers/summary/<编号>.md` | 同编号的整理笔记 | 已收录的研究笔记 |
| `resources/papers/download/<文件编号>.pdf` | 原始论文文件 | 检索任务下载 |
| `resources/papers/extract/<文件编号>/` | Markdown、元数据和可选图片 | 转换任务发布 |

旧式 arXiv 编号中的 `/` 在运行时产物的文件名中写为 `_`。数据库内记录的是绝对路径，因此把数据库备份恢复到新机器后，打开正文还需要对应的文件及挂载路径。MongoDB 的 `summary` 字段保存 arXiv 摘要，`summary/` 目录保存仓库维护的研究笔记。[论文归档](Paper-Archive.md) · [研究资料指南](Research-Notes.md)
