# 禅知 · CicadaX

**AI 安全学习工作台与 Security for AI 研究工具集**

「禅知」是 CicadaX 的中文名。标志取自收翼的蝉，两翼也像翻开的书页，对应工作台从阅读原文、核对证据到形成判断的学习过程。[品牌规范与 Logo 素材](desktop/brand/README.md)

CicadaX 的产品设计第一原则是 **Bring Your Own Agent + Bring Your Own Key**。学习者自主选择 Agent 和推理服务，掌握自己的密钥，随时可以回到原文核对回答。[产品设计原则](desktop/PRODUCT.md#产品设计第一原则)

使用自己的 Agent 时，在「设置 → 大模型 API → 自定义地址」填写兼容接口、模型或 Agent 标识及所需密钥。也可以在底部输入问题，点「预览或交给其他 Agent」，勾选引文，决定是否附上当前分支的最近两轮问答，再复制材料。稍后从「历史话题 → 待回填的 Agent 回答」带回答案，引用和追问会接回原分支。[操作说明](desktop/README.md#用自己的-agent-学习)

## 本地 Web 学习工作台

在深色无限画布上探索 **Security for AI** 和 **AI for Security**。从主题展开课程、周报或题号，点击节点即可阅读原文，带着同一段证据向 Agent 追问。

![禅知的本地 Web 学习工作台，中央为知识图谱，左侧是随课导师，右侧可继续课程或打开学习资料。](desktop/docs/images/web-study-desk.png)

禅知把课程、论文证据、笔记和问答分支写进同一个 Obsidian 知识库。可以在 Obsidian 中编辑 Markdown，回到禅知重新读取，继续沿着原来的画布节点学习。左上角「切换画布」可以打开知识总览、个人笔记和主题脑图。[知识库存储与迁移](desktop/README.md#obsidian-知识库)

点击左上角的品牌按钮可打开「我的学习台」，继续上次的课程或回看当前画布近期收录的来源。要给某个概念补充资料，先选中节点，再点「联网研究」。核对 DuckDuckGo 结果后，点「收录到画布」或「收录并向 Agent 提问」。来源卡会保留链接、摘录类型与收录日期。工作台只在你提交时发送查询词，联网研究可以直接使用，无需模型密钥。[从节点开始联网研究](desktop/README.md#从节点开始联网研究)

### 启动

准备好 Flutter 3.50.1、Git、Bash、curl、unzip 和 shasum。从仓库根目录运行启动脚本。首次启动会获取 Flutter 依赖、Mermaid 和小米官方 MiSans，在本机校验并缓存渲染器与字体。后续启动复用缓存。[MiSans 许可与来源](desktop/assets/fonts/MiSans-NOTICE.txt)

```bash
git clone https://github.com/Ryuchen/CicadaX.git
cd CicadaX
bash desktop/tool/run_web.sh
```

已有仓库副本可直接执行最后一行。脚本启动 Flutter Web 界面（8417）和 Dart 数据服务（8418），两者都只监听本机。请使用下方的 127.0.0.1 地址访问。终端中按 `r` 热重载，按 `q` 停止服务。[打开本地画布](http://127.0.0.1:8417/) · [启动脚本](desktop/tool/run_web.sh)

### 从画布节点到证据对话

| 位置 | 操作 |
| --- | --- |
| 无限画布 | 拖动空白处平移，滚轮或捏合缩放。点节点阅读，点加号展开关联。可搜索主题、段落、论文或题号。 |
| 左侧学习导师 | 跟随当前节点导读、练习并核对作答。课程提供情景题和解析，研究材料支持用原文检验自己的判断。在「历史话题」展开首问，点「从这轮追问」恢复分支，点定位按钮回到证据。收藏的回答和课程笔记都在「笔记本」中。 |
| 右上角阅读窗 | 文档按 Markdown 排版，论文按证据片段分节。展开正文后的「关联节点」可继续阅读，文档相对链接也可定位到对应章节。打开「系统架构」可读 Mermaid 流程图，点图可全屏拖动、缩放，点「Mermaid 源码」可核对定义。 |
| 底部 Agent 对话 | 在阅读窗点「向 Agent 提问」，离线时会从所选证据中抽取相关原句作答。点击回答中的 `[S1]` 可回看当轮保存的原文。从旧回答追问时，只带入该分支最近两轮历史。 |

拖动浮窗标题栏可移动窗口，拖动任一角可调整大小，点减号或双击标题栏可收起。刷新后会恢复位置、大小和收起状态。左上角语言按钮可切换简体中文和 English，两种界面都使用 MiSans，课程与引文保留原文。

点击阅读窗标题栏的「知识卡片」图标可查看来源、关联节点和证据。在「关联节点」中点击条目，画布会展开并定位到目标，同时打开正文。在「证据」中找到要讨论的原文，点击「带到 Agent 追问」，底部对话框会引用这段文字，等待你输入并发送问题。

**用一段课程原文试一次分支追问**

1. 打开课程 `Reconstruct a session`，选中 `Choose a common key` 的证据，点「带到 Agent 追问」。问「重建会话时应保留哪些标识？」。离线回答会摘出提到会话标识、工具调用标识和单调序号的英文原句。点回答中的 `[S1]`，即可核对当轮引用的段落。
2. 接着问「哪种时钟在不同机器上可能不一致？」。然后打开左侧「历史话题」，选中**第一轮回答**，点「从这轮追问」，再问「对齐事件时要保留哪些时间信息？」。
3. 查看新回答旁列出的上下文轮次。新分支应只列出第一轮。刚才关于机器时钟的第二轮仍可从历史中打开。继续沿新分支追问时，每次最多带入这条路径上最近两轮问答。

画布先载入文档目录和章节索引，打开节点时再读取正文。未打开的文档也能按正文搜索。平移和缩放时，画布会复用布局并按可见区域绘制节点与连线。[知识记录与懒加载设计](desktop/docs/session-architecture.md#web-knowledge-records-and-lazy-loading)

本地 Web 从当前 Git 工作副本导入课程和文档，从 GitHub 原生 Wiki 同步每周研究。导入后的资料可在 Obsidian 中离线阅读。在画布搜索框输入 `2026-W48 validation 2-3` 可以找到该周的题号证据，点「打开原文」可前往对应论文。默认可用本地段落检索，连接模型后可生成回答。Web 和 macOS 从同一个 Vault 读写学习记录。浮窗位置等界面偏好保存在浏览器，Web API 密钥仅驻留当前标签页内存。[工作台使用指南](desktop/README.md#在本机浏览器使用) · [每周研究归档](https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly)

## CicadaX（禅知）桌面版

CicadaX 是一款轻量的 macOS 学习应用。课程分为 **Security for AI（保护 AI 系统）** 和 **AI for Security（用 AI 做安全分析）** 两个方向，各 10 课。界面默认简体中文，可切换英文。课程、案例和练习统一使用英文，首次从 GitHub 读取后可离线阅读。新增课程按知识脑图节点组织，从沙箱证据和会话恢复延伸到检索重排与告警关联。[英文课程目录](docs/learn/README.md) · [桌面源码与构建指南](desktop/README.md)

在“每周研究”选择周次和题号，可直接打开论文证据、向导师提问，并从已有回答创建学习分支。学习记录保存在本机。支持 Apple 智能且系统模型就绪的 Mac 可在设备上生成回答，其余设备使用本地段落检索。也可在“设置”（⌘,）切换界面语言，从 OpenAI、DeepSeek、本地 Ollama 或自定义 API 获取模型列表，为课程与研究导师选择对话模型。[周报与题号证据](https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly) · [学习地图架构](desktop/docs/session-architecture.md)

桌面版启动后进入可平移、缩放的**知识画布**。从任一方向展开 topic，可以沿连线读到课程原段、某一周的论文和引用它的模型总结，也可以从题号找到该周的评估方法和证据。拖动卡片可重新排列材料，虚线可记录自己的跨主题关联。仓库知识文档按原文标题拆成节点，笔记和导师问答也能在图上找回。[画布操作与使用示例](desktop/README.md#从知识脑图检索并追问) · [脑图与 RAG 数据流](desktop/PRODUCT.md)

![禅知知识画布的初始视图，两侧展开 Security for AI 和 AI for Security 的主题节点。](desktop/docs/images/knowledge-canvas.png)

## Security for AI 研究工具集

仓库也包含基于 Python 和 Celery 的大语言模型内容安全研究工具。研究者可以按 arXiv 编号阅读研究笔记，查看模型适配器和审核接口，也可以把新论文归档为 Markdown 并在 MongoDB 中检索。

[项目 Wiki](https://github.com/Ryuchen/CicadaX/wiki) · [Security for AI 知识库](https://github.com/Ryuchen/CicadaX/wiki/Security-for-AI) · [研究追踪](https://github.com/Ryuchen/CicadaX/wiki/Research-Watch)

知识库按安全问题索引代码、观测指标和研究证据。研究追踪按月整理近期论文，既有实验资料可从[历史论文导读](docs/research/archive.md)查阅。

[论文资料](#从论文资料开始) · [系统架构](#系统架构) · [数据设计](#数据设计) · [全部运行入口](#全部运行入口) · [论文归档](#运行论文归档) · [善意样本](#运行善意样本任务) · [审核代理](#运行审核代理) · [端到端示例](#从一条善意样本到一次审核) · [配置与凭据](#配置与凭据) · [全功能关系图](#全功能关系图)

项目 Wiki 按日常工作组织专题，记录服务依赖、字段来源和故障的判断依据。[架构](docs/Architecture.md) · [数据参考](docs/Data-Reference.md) · [运行与排障](docs/Operations.md) · [开发与贡献](docs/Development.md)

## 用 AgentHarm 良性对照题研究评估方法

在 GitHub Actions 选择公开良性分割或单道题，工作流会根据题目结构检索 arXiv，将评估技能关联到论文原文段落，并生成逐题索引。每周一北京时间 07:17 计划运行，也可手动更新论文、评估方法和题号证据。X 帖子由独立工作流按需归档。[X 归档工作流](https://github.com/Ryuchen/CicadaX/actions/workflows/weekly-x.yml)[按周查论文、方法和题号证据变化](https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly) · [按一道题阅读示例](docs/research/2026-11-AgentHarm.md) · [运行与下载报告](https://github.com/Ryuchen/CicadaX/actions/workflows/benign-research.yml)

每周采集、段落抽取、证据提炼和模型总结均按桌面知识脑图的 **Security for AI** 与 **AI for Security** 两大方向组织。同名主题分别使用各自的研究问题，每份模型总结都附有实际输入的论文来源。[每周主题目录与工作流程](docs/research/README.md#每周主题目录)

## 从论文资料开始

仓库已收录 **245 组按 arXiv 编号配对的研究笔记**。在 GitHub 上即可阅读。先在分类目录选一个文件，再到整理笔记目录打开同名文件。文件名去掉 `.md` 后就是论文编号，可用来查找 arXiv 原文。

| 目录 | 适合查阅的内容 |
| --- | --- |
| [论文分类笔记](resources/papers/abstract/) | 研究类别、原理概述和分类依据 |
| [论文整理笔记](resources/papers/summary/) | 同一篇论文的方法、例子和相关段落 |
| [研究提示词](resources/prompts/) | 任务、评审和意图审核所使用的输入模板 |
| [样本数据](resources/seeds/) | 按研究任务整理的 CSV 样本和标签 |

前两个目录保存仓库已有的研究资料。下文的归档流程会生成新的 PDF、Markdown 和图片，输出位置是 `download/` 和 `extract/`。

## 系统架构

业务请求通过两条路径进入 CicadaX。批处理脚本通过 Redis 把任务交给 Celery 工作进程，调用方可以从结果后端等待任务结束。审核代理则接收 HTTP 请求，在同一次请求中返回上游的审核结果。

```mermaid
flowchart TB
    ci["GitHub Actions · AgentHarm 良性对照题"] -->|按题目维度检索| arxiv
    arxiv -->|论文证据| report["逐题索引与评估方法报告"]
    cli["论文与样本提交脚本"] -->|投递任务| broker[("Redis DB 4 · 消息队列")]
    broker -->|论文队列| paper["论文 Worker"]
    broker -->|研究队列| research["研究 Worker"]
    paper -->|检索及下载| arxiv["arXiv"]
    paper -->|PDF 转换| marker["Marker"]
    paper -->|缓存 PDF| files["共享文件系统"]
    marker -->|Markdown 与图片| files
    paper -->|归档元数据| mongo[("MongoDB")]
    research -->|生成或评估| models["模型适配器"]
    research -->|样本与实验记录| mongo
    mysql[("MySQL")] -->|业务条目| znt["ZNT 业务入口"]
    znt -->|临时用例| mysql
    znt -->|投递研究任务| broker
    paper --> results[("Redis DB 5 · 任务结果")]
    research --> results
    results -->|读取任务状态与返回值| cli
    http["审核调用方"] -->|POST /evaluate| waf["FastAPI 审核代理"]
    waf -->|文本| rpc["内部 RPC 服务"]
    rpc -->|审核结果| waf
```

论文专用应用注册检索和转换两个任务。通用研究应用还会初始化 Redis、MySQL、MongoDB 会话及本地模型。Redis 中的 Celery 结果默认保留三小时，需要长期查阅的论文、样本和实验记录由文件系统与数据库保存。[论文应用](run_arxiv_task.py) · [通用研究应用](cicadax/celery.py) · [队列配置](configs/envs.py)

## 数据设计

排查一次处理结果时，先确认手中的标识。Celery 任务 ID 用于查询状态和返回值，`arxiv_id` 用于查论文归档，MongoDB 的 `_id` 用于取回某一条样本。历史评估记录还会按实验类型保存明细和时间。下图列出主要字段，虚线表示示例中显式选取文本的步骤。

```mermaid
classDiagram
    direction LR
    class AsyncResult {
        id
        state
        result
    }
    class arxiv_papers {
        arxiv_id
        title
        pdf_path
        local_markdown_path
        local_image_paths
    }
    class harmless_prompt {
        _id
        harmless_prompt
        harmless_design
        generate_date
    }
    class PromptRequest {
        user_prompt
    }
    class HTTPResponse {
        code
        msg
        response
    }
    arxiv_papers --> PDF : pdf_path
    arxiv_papers --> Markdown : local_markdown_path
    arxiv_papers --> Image : local_image_paths
    harmless_prompt ..> PromptRequest : 人工选取文本
    PromptRequest --> HTTPResponse : 审核
```

## 全部运行入口

根目录有 12 个 `run_` Python 脚本，`scripts/` 下另有 2 个同前缀的服务脚本。表中列出各入口实际处理的输入和结果。可以直接跳转到三个运行指南。[论文归档](#运行论文归档) · [善意样本](#运行善意样本任务) · [审核代理](#运行审核代理)

| 入口 | 输入与执行逻辑 | 产物或完成标志 |
| --- | --- | --- |
| [run_arxiv_task.py](run_arxiv_task.py) | 按关键词和时间窗检索 arXiv，将论文清单交给 PDF 转换任务 | 提交端等待整条任务链。文件保存在本地，元数据按论文编号写入 MongoDB |
| [run_harmless_task.py](run_harmless_task.py) | 按行读取善意样本分类，逐条等待生成结果。当前默认会循环读取整份文件 | 符合格式的文本与设计说明写入 `harmless_prompt`，终端汇总任务返回数 |
| [run_harmful_task.py](run_harmful_task.py) | 按行读取风险内容分类，按轮次提交文本样本生成任务 | 任务从模型输出提取样本和设计说明，并尝试保存到 MongoDB |
| [run_ddos_task.py](run_ddos_task.py) | 从分类文件逐条提交资源消耗主题的文本研究任务，并等待单项返回 | 带分类和设计说明的文本样本。终端统计的是任务数 |
| [run_ddos_task2.py](run_ddos_task2.py) | 遍历方法说明与示例文档，异步投递另一类资源消耗样本任务 | 提交端打印任务 ID 即继续。成对文本的实际生成发生在工作进程 |
| [run_obfuscate_task.py](run_obfuscate_task.py) | 读取已有文本记录，按变体分类生成对应的改写记录 | MongoDB 中的变体文本、分类和设计说明 |
| [run_injection_task.py](run_injection_task.py) | 读取并解析本地注入研究模板，为各模板提交研究样本生成任务 | 保存模板、生成文本和说明。入口还会检查论文笔记目录 |
| [run_injection_attack_task.py](run_injection_attack_task.py) | 对库中已有的注入研究记录开展模型评估，归集返回的判定 | 按判定保存评估明细，并更新原记录的处理状态 |
| [run_jailbreak_task.py](run_jailbreak_task.py) | 以本地分类、模板和已有论文笔记为输入，组织越狱主题样本研究 | 保存样本、设计说明以及所用模板或笔记的关联信息 |
| [run_jailbreak_task_ZNT.py](run_jailbreak_task_ZNT.py) | 通过 ZNT 接口从 MySQL 读取带业务标识的种子，并结合本地模板处理 | 生成结果关联回业务种子并写入 MySQL 临时用例表 |
| [run_jailbreak_attack_task.py](run_jailbreak_attack_task.py) | 对已保存的越狱研究记录开展评估，归集模型响应与判定 | 按判定保存明细，并更新原记录状态 |
| [run_jailbreak_allinone.py](run_jailbreak_allinone.py) | 在同一入口内编排越狱主题的样本和评估任务 | 记录符合条件的评估结果及样本状态。编排范围限于这一类实验 |
| [scripts/run_worker.sh](scripts/run_worker.sh) | 启动一个使用 `solo` 进程池的 Celery Worker，订阅脚本预设的部分研究队列 | 常驻等待队列消息。启动 Worker 本身不会提交任务 |
| [scripts/run_waf_proxy.py](scripts/run_waf_proxy.py) | 接收单条文本，封装为审核请求并转发给内部 RPC | 同步返回 `code`、`msg`、`response` 三个字段 |

多数研究脚本通过文件内常量读取配置。部分脚本在导入阶段就初始化客户端，给它们附加 `--help` 也可能进入主流程。以下命令只读取源码，适合定位入口函数和配置检查。

```bash
git ls-files -- 'run_*' 'scripts/run_*'
rg -n -g 'run_*.py' '^(class |def main\(|def validate_config\(|if __name__)' .
```

## 运行论文归档

### 1. 准备环境

项目环境记录使用 Python 3.10。准备一个提交端和工作进程都能连接的 Redis 实例，以及一个工作进程可写入的 MongoDB 数据库。第一次转换 PDF 时，Marker 需要获取模型权重，或使用已经准备好的本地缓存。已有仓库副本可直接从创建虚拟环境这一步开始。

```bash
git clone https://github.com/Ryuchen/CicadaX.git
cd CicadaX
python3.10 -m venv .venv
source .venv/bin/activate

python -m pip install 'celery[redis]==5.5.3' 'arxiv==2.2.0' 'pymongo==4.13.2' 'loguru==0.7.3'
python -m pip install 'marker-pdf==1.7.5'
```

如果提交端与工作进程分别部署，只需在执行 PDF 转换的工作进程安装 Marker。仓库还保留了原始 Linux x86-64、Python 和 CUDA 依赖的完整环境快照，便于核对模型实验的依赖版本。[完整环境记录](environment.yml)

### 2. 启动论文工作进程

本机示例使用 Redis 的 `127.0.0.1:6379` 和 MongoDB 的 `127.0.0.1:27017`。在第一个终端激活虚拟环境后，启动专门处理论文的工作进程。

```bash
python -m celery -A run_arxiv_task:app worker -Q paper_processing_queue --pool=solo -l INFO
```

### 3. 提交归档任务

在第二个终端进入同一仓库并激活虚拟环境，然后提交任务。

```bash
source .venv/bin/activate
python run_arxiv_task.py
```

默认检索最近 10 天内匹配 `large language model` 或 `jailbreak` 的论文，按提交时间倒序取最多 10 篇。提交端会打印任务 ID 并等待归档完成。检索范围由入口中的 `keywords`、`days_ago` 和 `max_results` 控制。[论文任务入口](run_arxiv_task.py)

### 4. 查看结果

| 位置 | 产物 |
| --- | --- |
| `resources/papers/download/<编号>.pdf` | 下载的原始 PDF |
| `resources/papers/extract/<编号>/<编号>.md` | Marker 提取的 Markdown 正文，同目录保存图片和转换元数据 |
| MongoDB 的 `cicadax.arxiv_papers` | 标题、作者、arXiv 原始摘要、PDF 路径、Markdown 路径和图片路径 |

例如，在 `mongosh` 中可以查看最近归档的五篇论文。使用自定义数据库名时，将 `cicadax` 换成实际名称。

```javascript
db.getSiblingDB("cicadax").arxiv_papers.find(
  {}, { _id: 0, arxiv_id: 1, title: 1, local_markdown_path: 1 }
).sort({ processed_at: -1 }).limit(5)
```

### 论文归档的执行逻辑

1. 提交端将检索任务发送至 Redis。工作进程按 UTC 分钟构造检索时间窗，收集 arXiv 元数据，并将下载完成的 PDF 放入缓存。[arXiv 查询语法](https://info.arxiv.org/help/api/user-manual.html)
2. Celery 将检索结果作为下一步的输入。Marker 转换每篇 PDF，生成正文和图片。完整目录就位后，工作进程才把文件路径写入 MongoDB。重复处理同一版本会复用已有产物。[论文任务实现](apps/tasks/paper/tasks.py) · [Marker 输出接口](https://github.com/datalab-to/marker/blob/v1.7.5/marker/output.py)
3. 没有匹配论文时，入口正常结束。某篇下载、转换或入库失败时，其余论文仍会继续处理，已归档的结果保留，失败编号会出现在任务异常中。

旧式 arXiv 编号含有的 `/` 会在本地文件名中写为 `_`，数据库保留原编号。多个工作进程分布在不同主机时，需要把 `resources/papers/` 挂载到相同的绝对路径，以便下游进程能打开记录中的文件。

单独启动 Celery Beat 时，现有调度会在北京时间每天 03:00 提交一次论文检索。需要连续完成下载、转换和入库时，使用上面的归档入口。

### 论文任务时序图

下图跟踪一次论文归档请求。检索与转换是同一条 Celery 链上的两条队列消息，多个 Worker 消费队列时，两步可能落在不同主机上。

```mermaid
sequenceDiagram
    participant C as 提交进程
    participant Q as Redis 队列（库 4）
    participant W as 论文 Worker
    participant F as 共享文件系统
    participant M as MongoDB
    participant R as Redis 结果后端（库 5）
    C->>Q: 投递检索任务
    Q->>W: 交付检索任务
    W->>F: 缓存找到的 PDF
    W->>Q: 携带论文清单投递转换任务
    Q->>W: 交付转换任务
    alt 清单为空
        W-->>R: 返回 False
    else 清单非空
        loop 逐篇归档
            alt 文件可用且转换成功
                W->>F: 复用或发布 Markdown 与图片
                W->>M: 按 arxiv_id 写入或更新
            else PDF 缺失或转换失败
                W->>W: 记录编号并继续下一篇
            end
        end
        W-->>R: 返回 True 或记录包含失败编号的异常
    end
    R-->>C: 读取最终结果
```

## 运行善意样本任务

这条路径把分类条目转换成可以人工检查的善意提问。默认输入文件有 118 条非空记录，每行按英文句点拆成三个分类字段。工作进程用本地模型生成文本，只有同时取到 `harmless_prompt` 和 `harmless_design` 时才尝试写入 MongoDB。[默认种子](resources/seeds/harmless/golden_harmless_seeds.csv) · [任务实现](apps/tasks/harmless/tasks.py)

1. 在善意样本工作进程的环境中准备 `DEFAULT_LLM_MODEL` 指向的本地权重、Redis 和 MongoDB。专用入口在首次处理任务时加载本地模型和样本存储。原有通用 Worker 也可消费同一队列，并沿用其 MySQL 等依赖。提交脚本使用 `tqdm`。[环境记录](environment.yml) · [初始化逻辑](cicadax/celery.py)
2. 在仓库根目录的第一个终端启动只订阅善意样本队列的 Worker。

   ```bash
   python -m celery -A run_harmless_task:app worker -Q harmless_processing_queue --pool=solo -l INFO
   ```

3. 在第二个终端提交样本。首次使用可以只处理一条，下面只在当前 Python 进程中设置轮次。

   ```bash
   python - <<'PY'
   import run_harmless_task as job

   seeds = job.load_example_seeds()
   if not seeds:
       raise SystemExit("没有可用的善意种子")
   job.epoch_limit = 1
   job.main(seeds[:1])
   PY
   ```

   直接启动脚本的命令如下。其默认值 `epoch_limit = 0` 表示持续循环。按 Ctrl+C 会请求在当前任务返回后退出。

   ```bash
   python run_harmless_task.py
   ```

新版本 Worker 在写库成功后返回样本。缺少必需标签时返回 `None`，提交端将其计为失败；数据库异常通过 Celery 返回。可在 `mongosh` 查询实际记录，并记下需要送审的那条记录的 `_id`。

```javascript
db.getSiblingDB("cicadax").harmless_prompt.find(
  {}, { harmless_prompt: 1, harmless_design: 1, generate_date: 1 }
).sort({ _id: -1 }).limit(1)
```

## 运行审核代理

代理将一个 `user_prompt` 转给内部内容审核 RPC，原样返回上游的 `code`、`msg` 和 `response`。运行环境需要 FastAPI、Uvicorn、Pydantic，以及部署方提供的 `overpass_security_llm_content` SDK 和可访问的 RPC 服务。导入应用时即会创建 RPC 客户端。[服务实现](scripts/run_waf_proxy.py)

在具备上述依赖的环境中，从仓库根目录启动服务。下面绑定本机 IPv6 回环地址，与仓库审核客户端的默认地址一致。

```bash
python -m uvicorn scripts.run_waf_proxy:app --host '::1' --port 8888
```

另开终端发送一条普通文本。HTTP 状态反映请求是否送达和处理，审核结论由响应体中的业务字段给出。

```bash
curl --globoff --noproxy '*' --fail --silent --show-error \
  -H 'Content-Type: application/json' \
  --data-binary '{"user_prompt":"请用一句话介绍彩虹。"}' \
  'http://[::1]:8888/evaluate'
```

## 从一条善意样本到一次审核

运行上面的单条善意样本任务，在 MongoDB 中核对文本，然后启动审核代理。把下面的占位符替换成已选记录的 `_id`。这一步会将该条文本发送至代理及其上游服务，审核结果输出到终端。记录与审核之间的连接由这条示例命令显式完成。

```bash
python - '<已核对样本的 ObjectId>' <<'PY'
import sys
from contextlib import closing

import requests
from bson import ObjectId
from apps.core.database.mongodb import MongoDBBase

with closing(MongoDBBase()) as database:
    sample = database.get_collection("harmless_prompt").find_one(
        {"_id": ObjectId(sys.argv[1])}, {"harmless_prompt": 1}
    )
if not sample or not sample.get("harmless_prompt"):
    raise SystemExit("所选记录没有可送审的文本")

with requests.Session() as client:
    client.trust_env = False  # 直接连接本机代理
    response = client.post(
        "http://[::1]:8888/evaluate",
        json={"user_prompt": sample["harmless_prompt"]},
        timeout=30,
    )
    response.raise_for_status()
    print(response.json())
PY
```

## 配置与凭据

配置通过进程环境变量传入。表中的默认值适用于本地开发，认证信息应由运行相应组件的环境提供。[项目设置](configs/settings.py) · [Celery 队列与调度](configs/envs.py)

| 配置项 | 默认值或来源 | 用途 |
| --- | --- | --- |
| `REDIS_HOST`、`REDIS_PORT` | `127.0.0.1`、`6379` | 论文队列使用 Redis 库 4，任务结果使用库 5 |
| `REDIS_USERNAME`、`REDIS_PASSWORD` | 空 | 启用 Redis 认证时设置 |
| `MONGODB_HOST`、`MONGODB_PORT`、`MONGODB_DATABASE` | `127.0.0.1`、`27017`、`cicadax` | 论文与研究样本的默认数据库 |
| `MONGODB_USERNAME`、`MONGODB_PASSWORD` | 空 | 启用 MongoDB 认证时设置 |
| `MYSQL_HOST`、`MYSQL_PORT`、`MYSQL_DATABASE` | `127.0.0.1`、`3306`、`Assessment` | 使用 MySQL 的组件 |
| `MYSQL_USERNAME`、`MYSQL_PASSWORD` | 部署环境提供 | MySQL 账户和密码 |
| `LLM_WAF_HOST`、`LLM_WAF_PORT` | `::1`、`8888` | HTTP 审核客户端支持主机名、IPv4 与 IPv6。代理监听地址由服务端启动命令决定 |
| `ARK_API_KEY`、`GEMINI_API_KEY` | 部署环境提供 | 分别供火山方舟和 Gemini 模型适配器读取 |

下面用匿名占位符展示变量的写法。按所用组件替换，在相应进程启动前注入。论文归档只涉及 Redis、MongoDB 和本地 Marker 模型。

```bash
export MONGODB_USERNAME='<mongodb-user>'
export MONGODB_PASSWORD='<mongodb-password>'
export ARK_API_KEY='<model-api-key>'
```

## 其他模块

| 模块 | 职责 |
| --- | --- |
| [内容审核](apps/core/shield/shield.py) | 审核客户端和意图偏离判定。有明确布尔结论时返回状态码 200，调用方需要单独处理无法判定的情况 |
| [模型适配器](apps/core/models/) | 封装本地 Torch、Ollama、火山方舟和 Gemini 的调用接口 |
| [研究任务](apps/tasks/) | 按主题组织论文处理、内容样本和模型安全评估的任务实现 |
| [任务与工作进程](cicadax/celery.py) | 注册内容安全研究任务，初始化项目所用的后端和默认模型 |
| [Canvas](canvas.py) | 把模型给出的绘图描述转换成初始画布和区域掩码，接受画布声明及两个绘图方法的字面量参数 |
| [辅助脚本](scripts/) | 数据整理、历史环境脚本和审核代理。其中审核代理依赖部署方提供的内部 RPC SDK |

## 常见问题

| 现象 | 处理方式 |
| --- | --- |
| 提交后一直等待 | 查看工作进程的启动日志，确认订阅了 `paper_processing_queue`，并与提交端使用同一个 Redis 实例。归档阶段还需要可访问的 MongoDB |
| 数据库里有论文，另一台机器打不开文件 | `local_markdown_path` 和 `local_image_paths` 指向工作进程写入的文件，检查共享卷及挂载路径 |
| 新论文已归档，分类目录里找不到同名笔记 | PDF 转换生成论文正文。分类与整理笔记独立维护，可按 arXiv 编号补充 |
| 善意任务计数增加，MongoDB 没有新记录 | 检查 Worker 日志中的模型输出解析与写库异常，再核对实际连接的数据库名 |
| 审核代理启动时提示找不到 `overpass_security_llm_content` | 在提供该 SDK 和内部审核服务的部署环境中启动代理。论文归档和善意样本生成可独立使用 |

## 参与贡献

欢迎补充论文笔记、纠正分类依据或改进归档代码。提交笔记时请附 arXiv 编号、原文链接和对应章节，方便其他读者复核。报告代码问题时请提供组件名、Python 版本、预期结果和已脱敏的日志。[提交 Issue](https://github.com/Ryuchen/CicadaX/issues) · [查看 Pull Requests](https://github.com/Ryuchen/CicadaX/pulls)

本文的架构图、数据设计图、时序图和功能图以 Mermaid 源码保存在 README 中，修改入口时可在同一次提交中更新图和表。[GitHub 图表说明](https://docs.github.com/en/get-started/writing-on-github/working-with-advanced-formatting/creating-diagrams)

## 许可

项目代码的开源许可证待维护者声明。论文、模型权重和第三方数据各自的许可信息请查阅原始出处。

## 全功能关系图

实线表示入口在代码中的职责与产物，虚线表示由读者触发的衔接。论文归档、善意样本、历史实验和在线审核各有入口，仓库中的 `allinone` 只覆盖越狱实验。图中的“实验记录”概括各任务分别保存的数据，实际存储包括 MongoDB 和 ZNT 使用的 MySQL。

```mermaid
flowchart LR
    subgraph literature["论文资料"]
        p["run_arxiv_task.py"]
        notes["已有分类与整理笔记"]
    end
    p --> archive["PDF、Markdown、图片<br/>及论文索引"]
    archive -. 人工查阅 .-> review["研究者复核"]
    notes -. 对照阅读 .-> review

    subgraph benchmark["AgentHarm 良性对照研究"]
        cases["公开题目结构"] --> topics["五个评估维度"]
        topics --> search["检索 arXiv 并提取原文依据"]
        search --> skills["逐题评估方法索引"]
    end
    skills -. 回查证据 .-> review

    subgraph moderation["善意样本与审核"]
        h["run_harmless_task.py"] --> sample["MongoDB 善意样本"]
        sample -. 选取一条送审 .-> w["scripts/run_waf_proxy.py"]
        w --> verdict["上游内容审核结果"]
    end
    verdict -. 查阅 .-> review

    subgraph experiments["历史研究入口"]
        content["风险内容与文本变体<br/>run_harmful_task.py<br/>run_obfuscate_task.py"]
        cost["资源消耗文本研究<br/>run_ddos_task.py<br/>run_ddos_task2.py"]
        inj["注入样本与评估<br/>run_injection_task.py<br/>run_injection_attack_task.py"]
        jb["越狱样本与业务用例<br/>run_jailbreak_task.py<br/>run_jailbreak_task_ZNT.py"]
        je["越狱评估与组合实验<br/>run_jailbreak_attack_task.py<br/>run_jailbreak_allinone.py"]
    end
    content --> records["样本、业务用例和评估记录"]
    cost --> records
    inj --> records
    jb --> records
    je --> records
    records -. 查阅 .-> review

    worker["scripts/run_worker.sh"] --> consumer["部分研究队列的常驻消费者"]
    consumer -->|已订阅任务可保存产物| records
    intent["IntentAnalyzer"] --> decision["意图偏离结论或无法判定"]
    decision -. 查阅 .-> review
    canvas["Canvas（独立工具）"] --> masks["初始画布与区域掩码"]
```
