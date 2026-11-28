# CicadaX for macOS

CicadaX pairs an English AI-security curriculum with a tutor that runs on the learner's Mac. Open a lesson, ask a question beside the reading, and inspect the passages supplied with the answer. Each lesson includes a short field example, a knowledge check and space for a private note.

## Download for macOS

[Download CicadaX 1.0.0 for Apple silicon](https://github.com/Ryuchen/CicadaX/releases/download/desktop-v1.0.0/CicadaX-1.0.0-macOS-arm64.zip) · [Release notes](https://github.com/Ryuchen/CicadaX/releases/tag/desktop-v1.0.0) · [SHA-256 checksums](https://github.com/Ryuchen/CicadaX/releases/download/desktop-v1.0.0/SHA256SUMS.txt)

Use an Apple silicon Mac with macOS 14 or later for the bundled tutor. Download the ZIP and checksum file into the same folder. From that folder, verify the archive before opening it:

```bash
shasum -a 256 -c SHA256SUMS.txt
```

Expand the ZIP in Finder, move `CicadaX.app` to Applications and open it. This build uses ad hoc signing and has not been notarized by Apple. Gatekeeper may ask you to review the app on first launch.

## Study

Choose a lesson in the syllabus. The three tracks cover agent runtime, security operations and evaluation practice. Course material adapts the technical sections of the supplied knowledge map and study handbook into nine original English lessons. Source labels identify the corresponding topic or handbook section.

Select **Lesson tutor** to open the tutor on smaller windows. Each answer includes buttons for its retrieved passages. The compact model can make mistakes, so compare its explanation with the course text. Conversations are kept per lesson for the current session. **Notebook**, completion status and the last lesson persist in the app's sandboxed Application Support directory. **Research archive** opens the project's public Wiki in the default browser.

## Build the offline app

Use an Apple silicon Mac with Xcode and Flutter. This edition was built with Flutter 3.50.1. From the repository root, run:

```bash
cd desktop
bash tool/build_macos.sh
open build/local/CicadaX.app
```

Set `FLUTTER_BIN` to the absolute Flutter executable if using a version manager. The first build downloads a hash-pinned model and inference runtime. Cached assets under `build/tutor/` are verified on each build. The final bundle includes both components, is signed locally and requires no model service, network connection or API key to study. A plain `flutter build macos` builds the reader with passage lookup; the packaging script adds local generation. Distribution outside the development Mac requires an appropriate signing and notarization process.

## Implementation

- Flutter renders the reader, quiz, notebook and tutor panel.
- The Dart backend ranks lesson passages, prepares model context, manages the inference subprocess and serializes learning records to disk. The model receives the current question, a previous question when available, and two passages from the selected lesson. It has no tools.
- The macOS bridge supplies the sandbox storage directory and opens the fixed research archive URL.
- `assets/course.json` contains the complete English course. No private source documents are packaged.

The tutor uses Qwen2.5-0.5B-Instruct, Q4_K_M, with llama.cpp build b6238. The packaging script verifies both downloads and includes their licenses in `Contents/Resources/Tutor/licenses`. [Model card](https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF) · [Inference runtime](https://github.com/ggml-org/llama.cpp/releases/tag/b6238)
