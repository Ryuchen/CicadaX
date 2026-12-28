<div align="center">

<p>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/cicadax-dark.svg">
    <img src="docs/brand/cicadax-light.svg" alt="CicadaX · 禅知" width="207">
  </picture>
</p>

<h1>Read papers, ask questions and trace each citation</h1>

<p>v0.5.0(a) · Ask about a passage, verify citations and revisit your judgment in a local Obsidian vault.</p>

<p>
  <a href="https://github.com/Ryuchen/CicadaX/actions/workflows/workbench.yml"><img src="https://img.shields.io/github/actions/workflow/status/Ryuchen/CicadaX/workbench.yml?branch=develop&amp;style=for-the-badge&amp;label=CI" alt="CI"></a>
  <a href="#platforms"><img src="https://img.shields.io/badge/Flutter-Web%20%C2%B7%20macOS%20%C2%B7%20Windows%20%C2%B7%20Linux-275a49?style=for-the-badge" alt="Flutter platforms"></a>
  <a href="#platforms"><img src="https://img.shields.io/badge/Flutter-3.50.1-275a49?style=for-the-badge" alt="Flutter version"></a>
  <a href="#platforms"><img src="https://img.shields.io/badge/Obsidian-Markdown-67549e?style=for-the-badge" alt="Obsidian Markdown"></a>
  <a href="https://github.com/Ryuchen/CicadaX/stargazers"><img src="https://img.shields.io/github/stars/Ryuchen/CicadaX?label=Stars&amp;color=e3b341&amp;style=for-the-badge" alt="Stars"></a>
  <a href="https://github.com/Ryuchen/ImageBed/blob/sponsor/SPONSOR.md"><img src="https://img.shields.io/badge/Sponsor-%E2%99%A5-d45c80?style=for-the-badge" alt="Sponsor"></a>
</p>

<strong><a href="README.md">简体中文</a> · <a href="#quick-start">Quick start</a> · <a href="#platforms">Platforms</a> · <a href="#architecture">Architecture</a> · <a href="#verification">Verification</a></strong>

<img src="desktop/docs/images/reading-with-citations.png" width="920" alt="CicadaX knowledge canvas, reader and question with citations">

</div>

## Quick start

Install Flutter 3.50.1, Git, Bash, curl, unzip and shasum. Run the launcher from the repository root. It fetches the pinned Mermaid runtime and [MiSans fonts](desktop/assets/fonts/MiSans-NOTICE.txt) and checks their digests.

```bash
bash desktop/tool/run_web.sh
```

Open [the local workspace](http://127.0.0.1:8417/). Keep the terminal open for the local data service on port 8418. Press `q` to stop. You can try local retrieval without a model key or Obsidian.

A new vault opens on Today. Pick a lesson, select a passage and record your judgment. Reopen it in Research to compare the saved evidence, follow up in the same discussion or try independent practice. Back up your vault and upgrade the local service and all clients together before switching versions. [Workflow and recovery guide (Chinese)](desktop/docs/research-workflow.md)

### Verify your first citation

Search the knowledge canvas for **Check the effect** in *The agent trust boundary*. Select the passage, choose local retrieval and ask “What does a useful receipt identify for a document-reading task?” Follow **[S1]** to the saved passage and compare the document version and read event with the answer.

Follow up from an earlier turn to explore a second explanation without losing the first branch. The interface supports English and Simplified Chinese. Sources and quotations retain their original language.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="desktop/docs/images/learning-map-dark.png">
    <img src="desktop/docs/images/learning-map.png" width="680" alt="The indigo line traces the current question to its parent. Drag the top-right handle to move a card.">
  </picture>
  <br><sub>The indigo line traces the current question to its parent. Drag the top-right handle to move a card.</sub>
</p>

## Platforms

| Target | Command | Environment |
| --- | --- | --- |
| Web | `bash desktop/tool/run_web.sh` | Browser and loopback service |
| macOS | `bash desktop/tool/build_macos.sh` | Xcode. Open `desktop/build/macos/Build/Products/Release/CicadaX.app` |
| Windows x64 | `flutter run -d windows` | Visual Studio Desktop development with C++ and Git Bash |
| Linux x64 | `flutter run -d linux` | Clang, CMake, Ninja, pkg-config and GTK 3 headers |

For Windows and Linux, change to `desktop` and run `bash tool/prepare_misans.sh` before the Flutter command. Choose an empty folder for your first run. Allow network access for the initial course sync.

## Architecture

| Component | Responsibility |
| --- | --- |
| [Desktop entry](desktop/lib/main.dart) and [platform adapter](desktop/lib/backend/desktop_workspace.dart) | Native folder selection, workspace location and opening notes |
| [Web entry](desktop/lib/web_main.dart) and [layout state](desktop/lib/browser/desk_layout.dart) | Browser window order, saved positions, selection and history tabs |
| [Session model](desktop/docs/session-architecture.md) | Learning branches, saved evidence and source snapshots |
| [Vault](desktop/lib/backend/vault_workspace.dart) | Markdown, learner records and synchronization |

Back up the entire vault, including `Learner/`, `.cicadax/` and `.obsidian/`. Web keys live in the current tab. macOS stores keys in Keychain. Windows and Linux keep model settings and keys in process memory until exit. Apple’s on-device model is available only on supported Macs. Before sending a remote question, review the selected passages and earlier turns.

## Verification

In `desktop`, run `bash tool/prepare_web.sh`, `flutter pub get --enforce-lockfile`, `flutter gen-l10n`, `flutter analyze` and `flutter test`. Tests use a temporary vault. The [workbench workflow](.github/workflows/workbench.yml) builds each client separately from the [research tools](docs/README.md).

[Actions](https://github.com/Ryuchen/CicadaX/actions/workflows/workbench.yml) retains review artifacts for seven days. Extract the outer archive and run `shasum -a 256 -c SHA256SUMS` or `sha256sum -c SHA256SUMS` in the extracted folder. Keep the desktop bundle together. macOS builds are ad-hoc signed and have no Apple notarization.

## Development and support

I develop CicadaX with **Orca** in my **Nexus-OPC** workflow, with help from **Codex**, **Antigravity** and **DeepSeek**. [Report an issue](https://github.com/Ryuchen/CicadaX/issues) or [support development](https://github.com/Ryuchen/ImageBed/blob/sponsor/SPONSOR.md).

<table align="center">
<tr>
<td align="center"><a href="https://github.com/Ryuchen/ImageBed/blob/sponsor/SPONSOR.md"><img src="https://raw.githubusercontent.com/Ryuchen/ImageBed/c3381ac748cacf0b5601e001a5f2dc1e94762ce4/wechat.jpg" width="160" alt="WeChat Pay"></a><br>WeChat Pay</td>
<td align="center"><a href="https://github.com/Ryuchen/ImageBed/blob/sponsor/SPONSOR.md"><img src="https://raw.githubusercontent.com/Ryuchen/ImageBed/c3381ac748cacf0b5601e001a5f2dc1e94762ce4/alipay.jpg" width="160" alt="Alipay"></a><br>Alipay</td>
</tr>
</table>

This repository has no declared open-source license for its code. Check the separate terms for papers, data, fonts and models before redistributing them.
