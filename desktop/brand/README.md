# 禅知 · CicadaX 品牌资源

[设计规范与配色](../../DESIGN.md) · [桌面交互规范](../DESIGN.md)

![明暗字标与品牌色](identity.png)

| 用途 | 浅底 | 深底 |
|---|---|---|
| 标志 | [单色](mark.svg) | [青瓷与琥珀](mark-on-dark.svg) |
| 中文 | [禅知](lockup-zh.svg) | [禅知](lockup-zh-on-dark.svg) |
| 英文 | [CicadaX](lockup-en.svg) | [CicadaX](lockup-en-on-dark.svg) |

在 macOS 的项目根目录运行 `swift desktop/tool/icon.swift`。脚本读取[标准图标](../../docs/brand/cicadax-mark.svg)、[小尺寸图标](../web/favicon.svg)和[单色图形](mark.svg)，生成 macOS 图标集、Windows 多尺寸 ICO、Flutter PNG 和网页 ICO。Linux 窗口使用同一份 Flutter 彩色徽标。附加一个已存在的目标目录可单独导出七个尺寸的应用图标。

[玉蝉方案原图](cicadax.png)保留作设计参考，当前各端使用上面的青瓷蝉翼标志。

改动形状时同步维护两种文字的明暗字标以及根目录 README 引用的版本。字形使用 [MiSans Semibold](../assets/fonts/MiSans-LICENSE.pdf) 转曲。
