# 蝉知 CicadaX · macOS 学习工作台

在“课程阅读”选择一个学习方向，阅读案例、完成练习，或选中一段材料向导师提问。回到学习地图中的任一回答可以创建分支；收藏的回答和证据可从笔记本重新打开。首次启动默认为简体中文，在侧栏的“设置”中可切换 English。两种界面共用同一份英文课程和学习记录。[课程目录](../docs/learn/README.md)

## 从源码构建

在装有 Xcode 和 Flutter 的 Mac 上，从仓库根目录执行以下命令。本次构建使用 Flutter 3.50.1。使用版本管理器时，可通过环境变量 `FLUTTER_BIN` 指定 Flutter 可执行文件。

```bash
cd desktop
bash tool/build_macos.sh
open build/macos/Build/Products/Release/CicadaX.app
```

脚本仅构建 Flutter macOS 客户端，检查签名和包内容，并显示体积。可以将生成的应用复制到自己的“应用程序”目录。旧版 GitHub 安装包已下架。

## 配置语言和导师

从侧栏打开**设置**，或使用 macOS 的 **⌘,**。界面语言的选择立即生效，课程与论文引文保持原文。导师默认使用本机模式。

![简体中文设置页。右侧展示 OpenAI 预设地址、密钥和模型选择，底部可测试连接或保存设置。](docs/images/model-api-settings.png)

1. 选择**大模型 API**，再从**服务商**中选择 OpenAI、DeepSeek、本地 Ollama 或自定义地址。首次选择预设时会填入下表的地址，可按需修改。再次选择已保存的服务商时，会恢复它上次保存的地址和模型，并从钥匙串沿用该地址的密钥。OpenAI 和 DeepSeek 需要对应地址的密钥；输入后按回车或离开密钥框，即可获取模型。本地 Ollama 运行时可直接读取已安装的模型。选择**可用模型**中的对话模型，或手动输入模型标识。
2. 点击**测试连接**会向所填模型发送一条固定的简短请求，可能计入服务商用量。点击**保存模型设置**后，当前服务商的配置会独立保存，课程和每周研究中的导师随之切换。只切换下拉菜单会预览所选配置，导师继续使用上次保存的配置。
3. 提问时，所选服务会收到当前问题、该分支最近两轮问答的节选及最多两段相关材料。应用在本机保存学习记录。密钥保存在 macOS 钥匙串。密钥按服务商和地址匹配。即使自定义服务与某个预设使用相同地址，两者也各自保存密钥。更改地址后，若新地址需要认证，请重新输入密钥。
4. 选择**本机**并保存即可恢复设备端导师，以后仍可选回之前的 API 配置。**移除此服务商配置**仅删除所选服务商的记录。如果导师正在使用它，会切回本机模式。

从旧版升级后，工作台会按原地址将已有配置归入对应预设，其他地址归入自定义服务。原模型、密钥和导师模式会一并保留。

| 服务商 | 预设基础地址 | 模型列表 |
| --- | --- | --- |
| OpenAI | `https://api.openai.com/v1` | [Models API](https://developers.openai.com/api/reference/resources/models/methods/list) |
| DeepSeek | `https://api.deepseek.com` | [Lists Models](https://api-docs.deepseek.com/api/list-models/) |
| 本地 Ollama | `http://127.0.0.1:11434/v1` | [OpenAI 兼容接口](https://docs.ollama.com/api/openai-compatibility) |

自定义服务可填写自己的基础地址，然后点击模型列表旁的刷新按钮。获取列表使用 `GET /models`，不发送课程或对话内容。列表由服务商返回，可能包含非对话模型。对于未提供列表接口的服务，可直接填写模型标识、测试连接并保存。仅本机回环地址支持 HTTP。

支持的接口使用 `POST /chat/completions` 和非流式文本响应。[Chat Completions 接口](https://developers.openai.com/api/reference/resources/chat) · [Ollama 兼容接口](https://docs.ollama.com/api/openai-compatibility)

## 两条学习路径

| 方向 | 学习重点 | 练习示例 |
| --- | --- | --- |
| Security for AI | 身份与授权、会话证据、诱饵归因、人工审批、良性对照、检索权限 | 撤销资料权限后，验证共享缓存能否继续返回受限段落 |
| AI for Security | 检索分诊、终端遥测、制品复核、事件交接、告警排序、分析员反馈 | 用已复核告警计算精确率，再说明估计漏报还缺哪一组样本 |

## 从题号读论文、建立学习分支

1. 打开**每周研究**，选择周次，再切换到**题号**。例如，选择 **2026-W48 → 验证集 → 2-4**。
2. 查看各方法的验收条件和支持论文。**跳到论文证据**会在浏览器打开带版本的论文及归档段落。论文名称、评估方法、验收条件和引文均显示归档原文。
3. 点击**围绕证据提问**。应用在取得原始段落后核对归档 SHA-256；取不到原文或校验不符时，显示归档定位信息和核验状态。**查看本次讨论的来源**可以检查出处。
4. 选择**从这里创建分支**继续追问。每次讨论保留周次、快照、数据分割、题号、方法及论文版本。**已存讨论**与**笔记本**可重新打开本机保存的记录。

## 内容更新与本地数据

| 数据 | 来源与更新方式 |
| --- | --- |
| 英文课程 | 工作台启动时从 GitHub 读取英文目录，两种界面共用同一份本地缓存。首次读取需要联网。[English curriculum](../docs/learn/en.json) |
| 论文、方法和题号证据 | 打开研究页或点击刷新时，从原生 Wiki 获取周索引。选中某周后下载对应的 JSON 快照。之后离线可查看已缓存的周。[研究归档](https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly) |
| 导师、笔记与学习地图 | macOS 26 或更高版本且系统模型与所选语言可用时，调用设备端 Apple Foundation Models。其余情况下返回本地材料供查证。学习记录保存在应用沙箱的 Application Support 目录。[Apple 系统语言模型](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel) |

桌面包包含 Flutter 界面、Dart 逻辑、本地化资源和 macOS 桥接代码。仓库中的 Python 研究任务在原有环境或 GitHub Actions 上运行。阅读与本机导师无需配置 API 密钥。

## 维护课程与译文

在 `docs/learn/en.json` 维护英文课程，保留已有课程 ID；各专题与原知识脑图的对应关系见[课程索引](../docs/learn/README.md)。界面文案维护在 `lib/l10n/app_zh.arb` 和 `app_en.arb`，保留成对的消息键及插值参数。Flutter 在构建时生成本地化类。macOS 菜单使用 Xcode 的本地化资源，跟随系统为应用指定的语言。已有讨论保留记录当时的文字与证据。[会话与学习地图架构](docs/session-architecture.md)
