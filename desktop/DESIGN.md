# Reader and lesson tutor

**Bring Your Own Agent + Bring Your Own Key** is the workbench’s first design principle. When designing an Agent integration, show which Agent receives the question and which evidence accompanies it. Keep citations and saved learning branches accessible when the learner switches providers. [Product design principles](PRODUCT.md#产品设计第一原则)

The composer names the active model and host for direct connections. Its share action lets the learner inspect the request, choose passages and include or omit prior turns. Copying a request creates a pending entry in history. Returning an answer attaches it to the original question and branch, even after the learner has moved to another topic. Imported answers show the Agent name supplied by the learner.

The native macOS app is a reading desk for extended technical study. A pine-ink syllabus rail carries the celadon cicada beside an ivory reader. A narrow, pale blue-green tutor pane remains beside the lesson on wide screens. At smaller sizes the tutor becomes a separate view.

The course sequence, lesson title and first teaching passage lead the page. A three-stage figure makes the current lesson's reasoning visible. Dark teal identifies actions and coral marks checkpoints. The reader uses MiSans for titles, controls and body text. Keep progress, citations and quiz feedback close to the action they describe.

The learning map places related questions on connected lanes. The active answer uses the syllabus rail color. Selecting a card opens that turn in the lesson tutor. Pins in the notebook open the same turn and its saved sources.

## Personal study desk on the Web

The Web desk uses the dark surfaces from Lucian Labs. The canvas uses `#07080D`, floating surfaces use `#13141C` and `#1A1B25`, and text uses rice `#F4F0E8`. Wisteria `#B7A4FF` identifies the active control, blue `#7DB4FF` marks reading paths and celadon `#A8DFC3` identifies collected sources. Low-opacity white outlines separate the layers. The brand button opens the study desk. It pairs an ink cicada on a celadon tile with a live MiSans Semibold name, 禅知 in Chinese and CicadaX in English. The tab icon uses a small-size drawing with open wing folds. [Lucian UX/UI Prompt](https://lucianlabs.dev/uxui-prompt/) · [Brand artwork and usage](brand/README.md)

| Reference component | Application in the Web desk |
| --- | --- |
| #417 Collapsible sidebar and #448 Language picker | The flat 28 px cicada tile and compact language control share the floating toolbar. Panels use 20 px corners. |
| #420 Feature tiles | Knowledge tiles group the node type, title, preview and provenance around a tinted icon and a fine selection outline. The desk uses the same tiles for its study collections and switches to one column in a narrow reader. |
| #416 Tabs | The tutor and history share a segmented track with a sliding selection indicator. |
| #429 Search Autocomplete | The local search field opens an anchored list above the floating windows. |
| #452 AI Prompt Box | A rounded composer groups the question, selected Agent, share action and send control. The busy indicator respects reduced motion. |
| #126 Markdown twin note and #129 Foldable code blocks | The reader gives evidence, links, code and Mermaid diagrams distinct surfaces. The expanded diagram keeps the same colors so labels and connections remain legible as the learner zooms. |

The desk in the right reader shows the next course, progress, recent sources on the current canvas and the learning collections. The tutor sits on the left. The bottom Agent control opens the conversation. Each floating window restores its learner-defined layout.

Web research occupies the reader so the learner can see the attachment node and the sources together. Each result gives the title, host, excerpt and a link to the original. Ordinary search snippets, Instant Answers and learner-selected passages carry distinct labels into the evidence workflow. The learner explicitly chooses a source before the graph or the Agent receives it.

**Typography:** MiSans is the product font for UI and editable text. Keep existing sizes and weights. Preserve true monospace for code and icon fonts. MiSans © Xiaomi Inc.; see the bundled license.
