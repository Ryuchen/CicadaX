# 开发与贡献

修改 CicadaX 时，可以从一项可观察的结果逆向找到入口。下表按故障和改动最容易落错的位置列出阅读顺序。

| 想改动的行为 | 建议先读 | 需要一起核对的约定 |
| --- | --- | --- |
| 检索时间窗或批次提交 | [论文入口](../run_arxiv_task.py)、[任务实现](../apps/tasks/paper/tasks.py) | 提交端如何解释空清单、逐篇失败以及最终返回值 |
| 论文索引或落盘格式 | [数据参考](Data-Reference.md)、[MongoDB 客户端](../apps/core/database/mongodb/client.py) | 原有 `_id` 类型、按 `arxiv_id` 更新、文件发布和入库的先后顺序 |
| 善意样本生成或字段 | [任务实现](../apps/tasks/harmless/tasks.py)、[提交端](../run_harmless_task.py) | 标签缺失、写库异常、任务返回字典与持久化文档之间的差异 |
| HTTP 审核协议 | [代理](../scripts/run_waf_proxy.py)、[客户端](../apps/core/shield/shield.py) | 请求字段、上游业务结果、客户端本地错误与意图识别的返回类型 |
| 论文资料或分类 | [研究资料指南](Research-Notes.md) | 同编号文件、原文版本、结论依据 |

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
- **问题报告**注明入口、Python 版本、相关组件、观察到的结果和预期结果。日志保留异常类型、时间与关联标识，认证信息用占位符替换。
- **文档变更**先改 `docs/` 对应专题。涉及新的 `run_` 入口时同步更新根 README 的入口索引和功能图。仓库内链接使用相对路径，使同一次提交中的代码和说明可以一起阅读。[运行入口索引](../README.md#全部运行入口) · [功能图](../README.md#全功能关系图)

项目的代码许可证仍待维护者声明。涉及第三方论文、数据和模型时，可在贡献中附上原始出处及适用许可，便于维护者核对。[项目许可说明](../README.md#许可)

## 更新知识库

源码行为发生变化时，同时核对[项目与证据地图](security/project-map.md)和引用该行为的专题。补充外部研究时，按[研究追踪规则](research/README.md)登记实际阅读版本、证据位置和外推限制，再将文章关联到能受益的项目问题。
