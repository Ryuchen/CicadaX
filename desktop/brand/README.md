# 禅知 · CicadaX 品牌规范

禅知是一款围绕原文和证据学习 AI 安全的工作台。「禅」取专注之意，「知」是读过原文、核对证据之后形成的判断。中文取「禅」与「蝉」的同音，英文名 CicadaX 则直接点出蝉的形象。

![禅知品牌图版，展示中英文字标、墨青底上的青瓷蝉、两种实际尺寸的标签页图标和四色色板。](identity.png)

## 标志与字标

标志是一只从上方观察的蝉。两翼收拢，每侧只留一道切口，像翻起的书页。翼间留白勾出中轴，即使单色印刷，也能分辨头、身和翼。

| 场景 | 用法 | 素材 |
| --- | --- | --- |
| 文档封面、介绍页 | 横排字标，中文用「禅知」，英文用「CicadaX」。两个版本均由小米官方 MiSans Semibold 字形转为轮廓，可直接排版。 | 浅底用 [中文](lockup-zh.svg)／[英文](lockup-en.svg)，深底用 [中文](lockup-zh-on-dark.svg)／[英文](lockup-en-on-dark.svg) |
| 画布、插图、单色印刷 | 使用完整蝉形。浅色底用墨青，深色底用青瓷。两版共享轮廓，翼内均为镂空。 | [墨青 SVG 母版](mark.svg) · [青瓷 SVG](mark-on-dark.svg) · [透明底 PNG](../assets/brand/cicada-mark.png) |
| 浏览器标签、28 px 工具栏 | 使用小尺寸专版。两翼的折痕向外打开，青瓷底让墨青轮廓在浅色和深色标签栏中都清楚。 | [favicon.svg](../web/favicon.svg) · [多尺寸 favicon.ico](../web/favicon.ico) · [工具栏 PNG](../assets/brand/cicada-badge.png) |

独立放置标志时，四周至少留出图形画板宽度的八分之一。并排展示名称时，按字标文件的原始比例缩放。界面品牌按钮保留可读文字，随语言切换名称，屏幕阅读器能读出同一个入口。

## 配色

| 颜色 | sRGB | 在产品中的职责 |
| --- | --- | --- |
| 墨青 · Pine Ink | `#13251F` | Web 画布与 macOS 侧栏底色，也用于浅底上的标志和文字。 |
| 青瓷 · Celadon | `#A8DFC3` | 画布中心、阅读路径、引文、论文和已收录来源。浅底上的小字使用深青瓷。 |
| 米白 · Rice | `#F4F0E8` | 深色工作台的主要文字、macOS 阅读页和品牌图版的浅底。 |
| 藤紫 · Wisteria | `#B7A4FF` | 主要操作、选中态与键盘焦点。按钮用墨青字，浅底上的焦点线和文字使用深藤紫。 |

墨青与青瓷的对比度约为 10.7∶1，墨青与米白约为 14.1∶1。Web 浮窗用 `#1C3028`，内层卡片用 `#263C32`。节点通过图标和类型名区分课程与证据。校验失败另外使用暖红色、错误图标和文字说明。[界面设计](../DESIGN.md#personal-study-desk-on-the-web)

## 字体与导出

中英文字标使用 MiSans Semibold，英文保留大写 C 和 X。矢量字标可直接使用。应用里的名称随界面语言切换，课程、论文标题和引文沿用来源语言。启动脚本从小米官方获取四个字重并校验，许可和署名随应用保留。[MiSans 许可](../assets/fonts/MiSans-LICENSE.pdf) · [字体来源说明](../assets/fonts/MiSans-NOTICE.txt)

标准蝉形和两款字标的墨青 SVG 是常规尺寸的源文件。修改蝉的轮廓时，同步替换两个字标中的第一个图形路径。小尺寸图标使用独立的 [光学校正版](../web/favicon.svg)。在 macOS 上，从仓库根目录运行以下命令，可从源文件生成三个深底版本、Flutter 图像、16／32／48 px 的 ICO 和 macOS 图标目录。

```bash
swift desktop/tool/icon.swift
```

传入目录时，脚本只在该处输出 16 至 1024 px 的七个 macOS PNG，适合单独交付图标。

```bash
swift desktop/tool/icon.swift /tmp/cicadax-icons
```
