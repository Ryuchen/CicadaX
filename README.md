# 禅知 · CicadaX

**把原文留在问题旁边。** 禅知用一张可缩放的画布组织 AI 安全课程、本地文档、论文与讨论。你可以从一段原文提出问题，选择自己的 Agent，再把答案放回对应的阅读分支。

![禅知 Web 学习工作台中的课程、画布与问答区](desktop/docs/images/web-study-desk.png)

[桌面版手册](desktop/README.md) · [产品设计](desktop/PRODUCT.md) · [视觉规范](desktop/brand/README.md)

## 先读一份材料

准备 Flutter 3.50.1、Git、Bash、curl、unzip 和 shasum。在仓库根目录运行

```sh
bash desktop/tool/run_web.sh
```

首次启动需要下载依赖、Mermaid 和 [MiSans 字体](desktop/assets/fonts/MiSans-NOTICE.txt)。在浏览器打开 [127.0.0.1:8417](http://127.0.0.1:8417/)，Dart 数据服务使用本机 8418 端口。回到终端按 `q` 退出。

1. 选择 Security for AI 或 AI for Security 的一个主题，展开课程，选取一小段原文。也可切换到本地 Markdown 画布。
2. 提出一个可以对照材料回答的问题，例如“作者怎样定义对照组？”。
3. 在提问预览中只保留需要的引文，按需附上最近两轮对话。回答回来后，标出原文能够支持的部分和仍需核查的推断。

## 在 Web 与 macOS 之间继续学习

禅知把课程、论文证据、笔记和问答分支写进同一个 Obsidian 知识库。可以在 Obsidian 中编辑 Markdown，回到禅知重新读取，继续沿着原来的画布节点学习。左上角「切换画布」可以打开知识总览、个人笔记和主题脑图。[知识库存储与迁移](desktop/README.md#obsidian-知识库)

本地 Web 从当前 Git 工作副本导入课程和文档，从 GitHub 原生 Wiki 同步每周研究。导入后的资料可在 Obsidian 中离线阅读。在画布搜索框输入 `2026-W48 validation 2-3` 可以找到该周的题号证据，点「打开原文」可前往对应论文。默认可用本地段落检索，连接模型后可生成回答。Web 和 macOS 从同一个 Vault 读写学习记录。浮窗位置等界面偏好保存在浏览器，Web API 密钥仅驻留当前标签页内存。[工作台使用指南](desktop/README.md#在本机浏览器使用) · [每周研究归档](https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly)

## Bring Your Own Agent / Key

在设置中填写兼容接口、自选模型或 Agent 标识和密钥。希望在其他工具中完成讨论时，使用「预览或交给其他 Agent」复制材料，再从历史话题回填回答。联网研究会向搜索服务提交查询词，模型请求会将所选内容交给相应服务。请先去除个人资料、内部文档和密钥。

## 阅读项目源码

[desktop](desktop/) 维护 Flutter 客户端，论文归档与良性样本评估属于独立研究流程。日常学习只需工作台。复核研究记录时，建议同时记录文献出处、选用的良性对照、模型版本和人工判定理由。引用论文、数据或模型前应检查各自许可。项目代码的开源许可证尚待声明。
