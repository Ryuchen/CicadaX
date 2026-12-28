# Reader and lesson tutor

[产品标志、颜色与排版](../DESIGN.md)适用于 Web、macOS、Windows 和 Linux。本文补充阅读、证据和学习交互。

**Bring Your Own Agent + Bring Your Own Key** is the workbench’s first design principle. When designing an Agent integration, show which Agent receives the question and which evidence accompanies it. Keep citations and saved learning branches accessible when the learner switches providers. [Product design principles](PRODUCT.md#产品设计第一原则)

The composer names the active model and host for direct connections. Its share action lets the learner inspect the request, choose passages and include or omit prior turns. Copying a request creates a pending entry in history. Returning an answer attaches it to the original question and branch, even after the learner has moved to another topic. Imported answers show the Agent name supplied by the learner.

Show the current question before its topic in the request preview. Number only selected passages in their outgoing order. Update those labels as the selection changes. Start a prefilled challenge at its first line. Keep overlong drafts intact, show the 600-character limit and the excess, and allow sending or sharing once they fit.

After confirmation, return to the conversation and show the pending question. Keep the composer usable for the next draft. If the learner scrolls up while waiting, offer a jump to the new answer. Show the active provider and a stop control while a cancellable request is running. Review the exact failed request before retrying.

Label an archived citation with its turn and source number. A challenge uses the saved excerpt, even when the current text has changed. Identify that choice before sending. When a citation matches the current judgment under discussion, show the learner’s annotation locally and offer to revise that judgment or record a new one. Group discussions by thread and show the parent turn on follow-ups.

Name the destination question in the preview. For a new question, include the linked course and any review plan, even if the learner folded the fields. A revision preview includes the old and proposed wording, scope, reasons and source annotations.

## Shared workspace

Web, macOS, Windows and Linux use the same Flutter controls. Use [DeskColors](lib/visuals.dart) for semantic colors and typography, [deskTheme](lib/desk_theme.dart) for Material defaults, and [desk controls](lib/desk_controls.dart) for fields, selections, tabs and dialogs. The layout follows InkDock and FireWatch, with compact Linear-style spacing and Radix Nova control geometry. The [cicada](brand/README.md), green hub and evidence links identify CicadaX. Indigo marks primary actions, focus and selection.

- The sidebar is 208 logical pixels wide, or 56 when collapsed. Only selection and keyboard focus change its background. The current page title and actions stay above the workspace.
- MiSans Regular, Medium and Semibold use separate Flutter families. The font metadata differs from the UI weights, so grouping the files can map both 400 and 500 to Medium. Use the 18/26 page title, 16/24 section title, 14/22 body, 13/20 controls and 12/18 metadata styles. Preserve code and icon fonts. MiSans © Xiaomi Inc. See the [license](assets/fonts/MiSans-LICENSE.pdf).
- Light, dark and system modes share the same navigation, search and draft state. In dark mode the sidebar, workspace and floating panels use #121316, #18191C and #25262B. Apply the same mode to diagrams and native window chrome.
- The tutor uses one composer on all four platforms. Keep questions right-aligned (up to 80% wide) and answers left-aligned with sources. Pin the 1–4 line input below the scroll area. Enter sends, Shift+Enter adds a line and IME confirmation stays in the editor. Keep unsent text in the current session when hiding the pane.
- Put labels above fields. Keep the save action visible, report errors beside the invalid field and focus the first error. Select menus mark the current option on the right. Support arrow keys, Return and Escape.

## Research and practice

Today resumes the last passage, selected text or inquiry revision. Group reminders by question. Show changed evidence before due goals and practice. New vaults start here. Keep the canvas launch option and the original desk, guidance, history, research and Agent shortcuts. Learning separates course completion from self-assessed practice. Knowledge keeps the selected concept or course across perspectives. Library shows the coverage of each search, the revisions citing each source and the active judgments affected by a new version.

Use the same editor from selected text, sources and study turns. Keep the exact excerpt editable only as a contiguous selection. Tab from a selected passage to its actions without leaving the reader. When returning to a highlighted quote, use that quote by default. Offer an explicit full-paragraph action and request a new selection if the quote cannot be located. Label its intended use in words. Separate the saved text, the current source and the learner’s judgment. A failed save keeps the draft visible. A concurrent edit needs an explicit comparison and a new save.

In Research, show a 308-wide list next to the inquiry when 1040 logical pixels are available and the scaled body is at most 20. Collapse to one pane otherwise. Keep the four tabs usable with a keyboard. Use an opaque practice dialog to hide earlier answers. Reveal the rubric after the first response is stored. Allow partial self-review. Preserve the first response when adding a correction. Link an explicitly saved revision to the reviewed attempt and offer a return to it.

## Reading and navigation

The canvas toolbar holds search, board selection, links and zoom controls. Search results appear over the canvas and reading windows. Use the existing coordinate system for saved cameras and moved cards. Smaller cards prioritize the title and connection count.

On desktop the syllabus stays beside the reader. The learning map highlights the selected answer and the path to its parents. Dragging a card saves canvas coordinates at any zoom level. The tutor opens beside the lesson on wide windows and in a dialog on smaller ones. Questions remain on their original lanes in the learning map. Selecting a turn or a pinned answer opens the same discussion and saved sources.

On the Web, lessons opened from Today or Learning have a full reading view with a return action. The canvas keeps its docked reader. Floating windows retain their position, size and stacking order. Returning to the canvas folds the windows without closing their contents.

Web research occupies the reader so the learner can see the attachment node and the sources together. Each result gives the title, host, excerpt and a link to the original. Ordinary search snippets, Instant Answers and learner-selected passages carry distinct labels into the evidence workflow. The learner explicitly chooses a source before the graph or the Agent receives it.
