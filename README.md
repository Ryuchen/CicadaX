<div align="center">

<p>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/cicadax-dark.svg">
    <img src="docs/brand/cicadax-light.svg" alt="CicadaX · 禅知" width="207">
  </picture>
</p>

<h1>在一张画布上读论文、学 AI 安全</h1>

<p>把原文留在问题旁边。选中段落就能提问，点回答中的引用编号就能回到原文。<br>
禅知把课程、论文和个人笔记连成知识画布，问答和引文保存在你的 Obsidian 知识库里。</p>

<p>
  <a href="https://github.com/Ryuchen/CicadaX/actions/workflows/workbench.yml"><img src="https://img.shields.io/github/actions/workflow/status/Ryuchen/CicadaX/workbench.yml?branch=develop&amp;style=for-the-badge&amp;label=CI" alt="工作台 CI"></a>
  <a href="#全部运行入口"><img src="https://img.shields.io/badge/Flutter-Web%20%C2%B7%20macOS%20%C2%B7%20Windows%20%C2%B7%20Linux-275a49?style=for-the-badge" alt="Web、macOS、Windows 和 Linux"></a>
  <a href="#快速开始"><img src="https://img.shields.io/badge/Flutter-3.50.1-275a49?style=for-the-badge" alt="Flutter 3.50.1"></a>
  <a href="#知识库与备份"><img src="https://img.shields.io/badge/Obsidian-Markdown-67549e?style=for-the-badge" alt="Obsidian Markdown 知识库"></a>
  <a href="https://github.com/Ryuchen/CicadaX/stargazers"><img src="https://img.shields.io/github/stars/Ryuchen/CicadaX?label=Stars&amp;color=e3b341&amp;style=for-the-badge" alt="GitHub Stars"></a>
  <a href="https://github.com/Ryuchen/ImageBed/blob/sponsor/SPONSOR.md"><img src="https://img.shields.io/badge/Sponsor-%E2%99%A5-d45c80?style=for-the-badge" alt="赞助 Ryuchen"></a>
</p>

<p><strong>
  <a href="README.en.md">English</a> ·
  <a href="#跨平台客户端">跨平台客户端</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="docs/learn/README.md">课程</a> ·
  <a href="#知识库与备份">知识库</a> ·
  <a href="desktop/README.md">使用手册</a>
</strong></p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="desktop/docs/images/reading-with-citations-dark.png">
  <img src="desktop/docs/images/reading-with-citations.png" alt="禅知的课程阅读界面，左侧导航，中间显示原文，右侧显示随课导师和引文" width="920">
</picture>

<sub>v0.5.0(a) · 从原文提问，核对引文，写下判断并复查</sub>

</div>

## 界面与外观

青瓷蝉翼标识禅知。原文选段、证据节点与引文提示沿用青瓷色。点回答下的引用编号，可回到当时的原文。Web、macOS、Windows 和 Linux 均支持浅色、深色及跟随系统。

[图标与配色](DESIGN.md) · [知识画布](desktop/docs/images/knowledge-canvas.png) · [Web 学习台](desktop/docs/images/web-study-desk.png)

## 快速开始

准备 Flutter 3.50.1、Git、Bash、curl、unzip 和 shasum。在仓库根目录运行以下命令，首次启动会下载依赖、Mermaid 和 [MiSans 字体](desktop/assets/fonts/MiSans-NOTICE.txt)。

```bash
bash desktop/tool/run_web.sh
```

打开 [127.0.0.1:8417](http://127.0.0.1:8417/)，保持终端运行。本地数据服务使用 `8418` 端口。按 `q` 可停止服务。**第一次练习无需模型密钥，也无需安装 Obsidian。**

### 从原文到自己的判断

新库先打开「今日」。选 *The agent trust boundary*，读到 *Check the effect* 后选中一句原文，点「记下判断」。写下问题和自己的判断，保存后从「研究」打开，点「证据」查看当时原句。点「独立练习」，先答再核对，七天后用不同情境复查。只想阅读时可以直接跳过。

已有学习记录的用户可从侧栏进入「今日」，随时切换启动偏好。**试用前请备份整个知识库，关闭旧标签页并一起升级本地服务和桌面客户端。** [操作与冲突恢复](desktop/docs/research-workflow.md) · [双端验证与试点条件](desktop/docs/research-acceptance.md)

### 核对第一条引文

如果一个 Agent 说“读完了”，怎样确认它读过的是指定版本的报告？

1. 在「知识总览」搜索 `Check the effect`，打开 *The agent trust boundary* 这节课中的同名片段。
2. 点右侧阅读窗的「向 Agent 提问」，保留「本地段落检索」，发送下面的问题。

   > What does a useful receipt identify for a document-reading task?

3. 在回答中找到 `document version` 和 `read event`，点 `[S1]` 查看这轮对话保存的原文。再读最后一句，想想缺少读取回执时，能否认定任务已经完成。

本地检索从所选材料中摘出相关原句。检索英文课程时，沿用原文里的关键词更容易命中。界面可在简体中文和 English 之间切换，课程与引文保留原始语言。

## 沿着问题继续读

| 你想做什么 | 从哪里开始 |
| --- | --- |
| 系统学习一个主题 | 打开 [Security for AI 或 AI for Security](docs/learn/README.md)，从左侧导师的导读进入「开始练习」，答题后对照解析。 |
| 回到上次讨论的某一步 | 在「历史话题」展开首问，选择「从这轮追问」。可以从同一段引文探索另一种解释，保留原有分支。 |
| 从周报追到论文 | 同步[每周研究](https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly)后，在知识总览搜索 `2026-W48 validation 2-3`。选中题号证据，点「打开原文」核对论文。 |
| 读自己的笔记 | 在知识库中添加 Markdown 文件，回到禅知点「重新读取 Obsidian」→「切换画布」。标题和列表会展开成[个人画布](desktop/README.md#个人-markdown-画布)。 |
| 给节点补充来源 | 在 Web 版选中节点，打开[联网研究](desktop/README.md#从节点开始联网研究)，核对原文后把摘录收录到该节点。 |

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="desktop/docs/images/learning-map-dark.png">
    <img src="desktop/docs/images/learning-map.png" width="680" alt="学习地图示例 · 靛蓝连线标出当前追问路径。拖动卡片右上角的手柄可整理分支。">
  </picture>
  <br><sub>学习地图示例 · 靛蓝连线标出当前追问路径。拖动卡片右上角的手柄可整理分支。</sub>
</p>

## 知识库与备份

本地 Web 默认在 `~/Documents/禅知 CicadaX` 建立独立知识库。要换目录，在启动前设置 `CICADAX_OBSIDIAN_VAULT`。在 Obsidian 和桌面客户端中选中同一目录，就能继续阅读和追问。

| 文件或目录 | 内容 |
| --- | --- |
| `CicadaX Home.md`、`Curriculum/` | 知识库首页与课程原文 |
| `Library/`、`Research/Weeks.md` | 项目文档与按周归档的论文证据 |
| `Learner/` | 学习进度、笔记、问答分支和当轮引文 |
| `Learner/Questions/`、`Learner/Claims/`、`Learner/Attempts/` | 研究问题、带依据的判断修订、首答与自评 |

本地 Web 从当前 Git 副本导入课程和文档，从 GitHub Wiki 更新周报。编辑导入的笔记时请保留 `cicadax_*` 属性及段落两侧的注释。备份时复制整个目录，包括隐藏的 `.cicadax/` 和已有的 `.obsidian/`。[迁移与冲突处理](desktop/README.md#obsidian-知识库)

## 配置与凭据

- **使用自己的模型**。在[设置](desktop/README.md#配置语言和导师)填写服务地址、模型和密钥。Web 密钥只保留在当前标签页内存中，刷新后需重新填写。macOS 使用系统钥匙串。
- **在其他工具里讨论**。点「预览或交给其他 Agent」，选择引文和最多两轮历史对话，复制给自己的 Agent。在「历史话题」中找到待回填的问题，点「带回答案」。[查看完整流程](desktop/README.md#用自己的-agent-学习)
- **发送前检查材料**。联网搜索会提交查询词，远程模型会收到问题和选中的上下文。请先移除密钥、个人信息和内部文档中的敏感内容。

## 跨平台客户端

[Flutter 工作台](desktop/)在桌面端使用本地文件选择器，在 Web 端通过回环服务访问知识库。首次尝试请新建空目录，使用已有知识库前先完整备份。首次同步课程需要联网。

| 平台 | 在仓库根目录执行 | 运行条件 |
| --- | --- | --- |
| Web | `bash desktop/tool/run_web.sh` | 浏览器与本机 8418 数据服务 |
| macOS | `bash desktop/tool/build_macos.sh` | Xcode |
| Windows x64 | `cd desktop` 后运行 `flutter run -d windows` | Visual Studio 的 C++ 桌面开发工具，先在 Git Bash 执行 `bash tool/prepare_misans.sh` |
| Linux x64 | `cd desktop` 后运行 `flutter run -d linux` | Clang、CMake、Ninja、pkg-config、GTK 3 开发包，先执行 `bash tool/prepare_misans.sh` |

### 窗口、笔记与密钥

[窗口布局](desktop/lib/browser/desk_layout.dart)记录窗口位置、折叠状态和前后顺序。[桌面适配层](desktop/lib/backend/desktop_workspace.dart)负责选择目录和打开笔记。Web 密钥仅在当前标签页有效，macOS 使用钥匙串。Windows 和 Linux 只在本次运行中保存模型设置与密钥，重启后需要重新填写。Apple 系统模型只在支持的 Mac 上可用。

### 验证构建

[GitHub Actions](https://github.com/Ryuchen/CicadaX/actions/workflows/workbench.yml) 为每个 PR 测试并打包四个平台。验证包保留 7 天。下载并解开 Actions 外层压缩包，在包含 `SHA256SUMS` 的目录执行 `shasum -a 256 -c SHA256SUMS` 或 `sha256sum -c SHA256SUMS`。Windows 可在 Git Bash 执行后一条命令。桌面包请完整解压。macOS 使用临时签名，未经 Apple 公证。

## 全部运行入口

| 入口 | 用途 |
| --- | --- |
| [本地 Web](desktop/README.md#在本机浏览器使用) | 运行 `bash desktop/tool/run_web.sh`，按 `r` 热重载。 |
| [macOS 客户端](desktop/README.md#从源码构建) | 安装 Xcode 后运行 `bash desktop/tool/build_macos.sh`，打开 `desktop/build/macos/Build/Products/Release/CicadaX.app`。 |
| [研究与维护文档](docs/README.md) | [论文归档](docs/Paper-Archive.md)与良性样本评估属于独立研究流程，日常学习只需工作台。 |

[产品说明](desktop/PRODUCT.md) · [会话与证据存储](desktop/docs/session-architecture.md) · [开发指南](docs/Development.md) · [品牌资源](desktop/brand/README.md)

[图标](docs/brand/cicadax-mark.svg) · [浅色背景字标](docs/brand/cicadax-light.svg) · [深色背景字标](docs/brand/cicadax-dark.svg) · [MiSans 字体许可](desktop/assets/fonts/MiSans-LICENSE.pdf)

## 开发与支持

我在 **Nexus-OPC** 工作流中以 **Orca** 为基础，借助 **Codex、Antigravity 和 DeepSeek** 开发和维护 CicadaX。

如果禅知帮你读懂一篇论文或找回一条引文，欢迎[通过微信或支付宝赞助](https://github.com/Ryuchen/ImageBed/blob/sponsor/SPONSOR.md)，也欢迎在 [Issues](https://github.com/Ryuchen/CicadaX/issues) 分享使用反馈。

<table align="center">
<tr>
<td align="center"><a href="https://github.com/Ryuchen/ImageBed/blob/sponsor/SPONSOR.md"><img src="https://raw.githubusercontent.com/Ryuchen/ImageBed/c3381ac748cacf0b5601e001a5f2dc1e94762ce4/wechat.jpg" width="160" alt="微信支付"></a><br>微信支付</td>
<td align="center"><a href="https://github.com/Ryuchen/ImageBed/blob/sponsor/SPONSOR.md"><img src="https://raw.githubusercontent.com/Ryuchen/ImageBed/c3381ac748cacf0b5601e001a5f2dc1e94762ce4/alipay.jpg" width="160" alt="支付宝"></a><br>支付宝</td>
</tr>
</table>

## 许可

本仓库尚未声明项目代码的开源许可证。引用或再分发论文、数据、字体和模型时，请分别核对其许可条款。
