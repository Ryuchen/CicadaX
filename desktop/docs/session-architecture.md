# How Synapse informed the CicadaX study workspace

The upstream review is pinned to [dsh-synapse revision 1c740dd](https://github.com/liangmianya/dsh-synapse/tree/1c740dd4d1438fcea31a4244b6792f7f618cf4c3). Synapse is a visual client for DeepSeek Harness sessions. CicadaX implements the relevant ideas in Dart and Flutter for private, course-grounded learning. The upstream project uses the [MIT license](dsh-synapse-LICENSE.txt).

## Execution paths

| Upstream mechanism | How it works | CicadaX equivalent |
| --- | --- | --- |
| [Host projection](https://github.com/liangmianya/dsh-synapse/blob/1c740dd4d1438fcea31a4244b6792f7f618cf4c3/index.js) | The plugin receives host session events, resolves fork ancestry and projects sessions into a workspace. DSH owns the underlying sessions. | One local study graph per lesson owns turns, parent IDs, selections and pins. The reader, tutor, map and notebook all address that graph. |
| [Continue and fork](https://github.com/liangmianya/dsh-synapse/blob/1c740dd4d1438fcea31a4244b6792f7f618cf4c3/app.js) | A continuation sends to the current session. A fork carries the source session and sequence boundary before sending the new prompt. | Submission captures the selected parent ID. Following up from an earlier turn creates a sibling path. The tutor receives up to two ancestors from that path and up to two retrieved course or research passages. |
| [Client bridge](https://github.com/liangmianya/dsh-synapse/blob/1c740dd4d1438fcea31a4244b6792f7f618cf4c3/client.js) | The client routes host requests and updates selection between the conversation and the canvas. | A Dart controller owns selection, pending generation and persistence. Opening a pin, selecting a card or discussing a paragraph updates the same workspace. |
| [Body reconstruction](https://github.com/liangmianya/dsh-synapse/blob/1c740dd4d1438fcea31a4244b6792f7f618cf4c3/session-bodies.js) | The reader reconstructs answer bodies and associates tool events by call ID. | Each turn records its question, reply, generation status and the course or research excerpts supplied to inference. Opening evidence uses those snapshots. The tutor has no tool execution capability. |
| [Canvas and cache](https://github.com/liangmianya/dsh-synapse/blob/1c740dd4d1438fcea31a4244b6792f7f618cf4c3/browser-cache.js) | The browser maintains bounded caches and a spatial index alongside card layout and camera state. | A Flutter canvas projects parent-child edges with automatic lanes, zoom, pan, draggable cards and a current-path filter. Position overrides persist separately from ancestry. The canvas currently builds the selected lesson's cards in memory. |

## A study turn

```mermaid
flowchart LR
  Reader[Passage or quiz choice] --> Coordinator[Study controller]
  Map[Learning map] -->|Select parent| Coordinator
  Tutor[Follow-up question] --> Coordinator
  Coordinator -->|Ancestor path and retrieved evidence| Model[Local or configured API inference]
  Model -->|Answer or reading fallback| Turn[Turn and evidence snapshots]
  Turn --> Graph[Local study graph]
  Graph --> Map
  Graph --> Tutor
  Graph -->|Pinned answer| Notebook[Notebook]
  Notebook -->|Reopen original turn| Coordinator
```

A learner can ask about a document-read receipt, then follow up about missing evidence. Returning to the receipt answer and asking about authorization creates a second path. Each path retains its own history. Moving a card changes its display position. Pinning a turn gives the notebook a reference to the original answer.

## Storage and upgrade

Version 1.1 writes schema version 2 to the existing sandboxed `study.json`. Version 1 records load with their notes, completion state and last lesson intact. Earlier tutor conversations existed only in memory. New questions, answers and passage snapshots persist on this Mac. **Clear lesson threads** removes one lesson's threads and pins after confirmation. Written notes and course progress remain available.

The [study graph](../lib/backend/study_graph.dart) checks parent references when loading. [The controller](../lib/study_controller.dart) captures the parent at submission, allows one tutor request at a time and saves completed replies even when the reader changes views. The [Dart backend](../lib/backend/workbench.dart) serializes writes and replaces the data file after a complete write. No DSH host, browser server or cloud account is required.

## Web knowledge records and lazy loading

CicadaX projects the original curriculum, repository files, weekly snapshots and saved turns into stable node IDs. The reader's knowledge card groups source metadata, graph relationships and evidence into three tabs. A relationship opens its target through the canvas's existing node lookup. Evidence entries retain the original Markdown, passage title, source URL when available, and originating node ID. Selecting an entry attaches that excerpt to the Agent composer. Sending a question stores the excerpt and node ID with the turn. Moving a card changes only its coordinates.

The loopback Dart service publishes a document outline with section IDs, GitHub-style heading anchors and relative links. The Web client requests one document body when it is opened, shares simultaneous requests for that file, and keeps up to twelve opened documents in memory. Eviction keeps the outline and node IDs. A debounced query searches section text on the data service, including unopened documents. Archived week details load when a week, a topic, a saved selection or search needs them.

The layout and its spatial index are reused during camera moves. Visible world-space cells supply the cards and connections to draw. Long connections are culled separately to bound index size. The upstream patterns are a lightweight projection with on-demand bodies and a world-space region index. [Synapse body projection](https://github.com/liangmianya/dsh-synapse/blob/1c740dd4d1438fcea31a4244b6792f7f618cf4c3/session-bodies.js) · [Synapse browser cache](https://github.com/liangmianya/dsh-synapse/blob/1c740dd4d1438fcea31a4244b6792f7f618cf4c3/browser-cache.js)
