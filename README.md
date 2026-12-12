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

## Bring Your Own Agent / Key

在设置中填写兼容接口、自选模型或 Agent 标识和密钥。希望在其他工具中完成讨论时，使用「预览或交给其他 Agent」复制材料，再从历史话题回填回答。联网研究会向搜索服务提交查询词，模型请求会将所选内容交给相应服务。请先去除个人资料、内部文档和密钥。

## 阅读项目源码

[desktop](desktop/) 维护 Flutter 客户端，论文归档与良性样本评估属于独立研究流程。日常学习只需工作台。复核研究记录时，建议同时记录文献出处、选用的良性对照、模型版本和人工判定理由。引用论文、数据或模型前应检查各自许可。项目代码的开源许可证尚待声明。
