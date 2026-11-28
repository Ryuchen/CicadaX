import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';

import '../backend/workbench.dart';
import '../tutor_pane.dart' show showEvidencePassage;
import '../document_text.dart';
import '../knowledge_graph.dart';
import '../language.dart';
import '../visuals.dart';
import 'platform.dart';

class StudyCoach extends StatefulWidget {
  const StudyCoach({
    super.key,
    required this.nodeId,
    required this.title,
    required this.kind,
    required this.course,
    required this.passage,
    required this.engine,
    required this.onDiscuss,
    required this.onAssess,
    required this.savedAdvice,
    required this.onOpenAdvice,
    required this.completed,
    required this.onComplete,
    required this.nextTitle,
    required this.onNext,
  });
  final String nodeId, title;
  final NodeKind kind;
  final Lesson? course;
  final Passage passage;
  final LocalTutor engine;
  final void Function(Passage, String) onDiscuss;
  final Future<StudyTurn?> Function(Passage, String) onAssess;
  final StudyTurn? Function(int) savedAdvice;
  final ValueChanged<StudyTurn> onOpenAdvice;
  final bool completed;
  final String? nextTitle;
  final VoidCallback onComplete, onNext;
  @override
  State<StudyCoach> createState() => _StudyCoachState();
}

enum _Step { read, practice, review }

class _StudyCoachState extends State<StudyCoach> {
  _Step step = _Step.read;
  final claim = TextEditingController(), quote = TextEditingController();
  final scroll = ScrollController();
  int? choice;
  int page = 0;
  Passage get readingPassage => widget.course?.sections[page] ?? widget.passage;
  Passage get assessmentPassage {
    final scenario = widget.course?.scenario;
    return scenario != null && scenario.isNotEmpty
        ? Passage(tr.fieldExample, scenario)
        : readingPassage;
  }

  bool checked = false, working = false;
  int? adviceId;
  String? adviceError;
  int adviceRequest = 0;
  late final String version;
  String get storageKey => 'coach/${widget.nodeId}';
  static String normalize(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ');
  bool get quoteMatches {
    final citation = normalize(quote.text),
        original = normalize(widget.passage.text);
    return citation.runes.length >=
            (original.runes.length < 8 ? original.runes.length : 8) &&
        citation.isNotEmpty &&
        original.contains(citation);
  }

  bool get passed => widget.course != null
      ? choice == widget.course!.correct
      : claim.text.trim().isNotEmpty && quoteMatches;

  @override
  void initState() {
    super.initState();
    final c = widget.course;
    version = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              widget.passage.text,
              if (c != null) ...c.sections.map((p) => p.text),
              c?.scenario,
              c?.reason,
              c?.question,
              c?.options,
              c?.correct,
            ]),
          ),
        )
        .toString();
    try {
      final saved = jsonDecode(readPreference(storageKey) ?? 'null');
      if (saved is Map && saved['version'] == version) {
        if (saved['claim'] case final String text) claim.text = text;
        if (saved['quote'] case final String text) quote.text = text;
        if (saved['page'] case final int i
            when c != null && i >= 0 && i < c.sections.length) {
          page = i;
        }
        if (saved['choice'] case final int i
            when c != null && i >= 0 && i < c.options.length) {
          choice = i;
        }
        step =
            _Step.values.where((s) => s.name == saved['step']).firstOrNull ??
            _Step.read;
        checked = saved['checked'] == true;
        adviceId = saved['adviceId'] as int?;
        if (step == _Step.review && !passed) step = _Step.practice;
      }
    } on FormatException {
      /* Earlier or incomplete drafts open at the reading. */
    }
  }

  void save() => writePreference(
    storageKey,
    jsonEncode({
      'version': version,
      'step': step.name,
      'choice': choice,
      'page': page,
      'claim': claim.text,
      'quote': quote.text,
      'checked': checked,
      if (adviceId != null) 'adviceId': adviceId,
    }),
  );

  void change(VoidCallback update, {bool toTop = false}) {
    setState(() {
      update();
      adviceId = null;
      adviceError = null;
      adviceRequest++;
      working = false;
    });
    save();
    if (toTop && scroll.hasClients) scroll.jumpTo(0);
  }

  void go(_Step next) => change(() => step = next, toTop: true);
  void check() => change(() {
    checked = true;
    if (passed) step = _Step.review;
  }, toTop: passed);

  String assessmentQuestion() {
    final c = widget.course;
    return c == null
        ? tr.coachAssessClaim(claim.text, quote.text)
        : tr.coachAssessChoice(c.question, c.options[choice!], c.reason);
  }

  Future<void> explain() async {
    final request = ++adviceRequest;
    setState(() {
      working = true;
      adviceError = null;
    });
    try {
      final turn = await widget.onAssess(
        assessmentPassage,
        assessmentQuestion(),
      );
      if (mounted && request == adviceRequest) {
        setState(() {
          adviceId = turn?.id;
          adviceError = turn == null ? tr.pleaseWait : null;
        });
        save();
      }
    } finally {
      if (mounted && request == adviceRequest) setState(() => working = false);
    }
  }

  @override
  void dispose() {
    claim.dispose();
    quote.dispose();
    scroll.dispose();
    super.dispose();
  }

  String get readPrompt => switch (widget.kind) {
    NodeKind.paper => tr.coachPaperPrompt,
    NodeKind.summary => tr.coachSummaryPrompt,
    NodeKind.personal => tr.coachPersonalPrompt,
    _ => tr.coachEvidencePrompt,
  };

  Widget source({required bool expanded}) => ExpansionTile(
    key: ValueKey((step, widget.nodeId)),
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsets.only(bottom: 10),
    initiallyExpanded: expanded,
    title: Text(
      readingPassage.title,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    ),
    leading: const Icon(Icons.format_quote, size: 18, color: teal),
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: SelectableText(
          readingPassage.text,
          style: const TextStyle(color: ink, height: 1.5),
        ),
      ),
    ],
  );

  Widget action(String text, VoidCallback? fn) =>
      FilledButton(onPressed: fn, child: Text(text));
  Widget label(String text) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 6),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w600, color: teal),
    ),
  );

  List<Widget> reading() => [
    Text(
      widget.course?.lead ?? readPrompt,
      style: const TextStyle(height: 1.45, color: ink),
    ),
    const SizedBox(height: 12),
    action(tr.coachStartPractice, () => go(_Step.practice)),
    const SizedBox(height: 10),
    if (widget.course case final c? when c.sections.length > 1)
      Row(
        children: [
          Expanded(
            child: Text(
              tr.coachReadingPage(page + 1, c.sections.length),
              style: const TextStyle(fontSize: 12, color: muted),
            ),
          ),
          IconButton(
            tooltip: tr.coachPrevPassage,
            onPressed: page > 0 ? () => change(() => page--) : null,
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            tooltip: tr.coachNextPassage,
            onPressed: page + 1 < c.sections.length
                ? () => change(() => page++)
                : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    source(expanded: true),
  ];

  List<Widget> practice() {
    final c = widget.course;
    return [
      if (c != null) ...[
        Text(c.question, style: prose),
        if (c.scenario.isNotEmpty) ...[
          label(tr.fieldExample),
          Text(c.scenario),
        ],
        const SizedBox(height: 10),
        for (final (i, answer) in c.options.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                alignment: Alignment.centerLeft,
                backgroundColor: choice == i ? frost : null,
              ),
              onPressed: () => change(() {
                choice = i;
                checked = false;
              }),
              child: Row(
                children: [
                  Icon(
                    choice == i
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    size: 17,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(answer)),
                ],
              ),
            ),
          ),
      ] else ...[
        Text(readPrompt, style: const TextStyle(color: ink, height: 1.45)),
        const SizedBox(height: 12),
        for (final (controller, title) in [
          (claim, tr.coachMyClaim),
          (quote, tr.coachMyQuote),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextField(
              controller: controller,
              minLines: 2,
              maxLines: 4,
              maxLength: 1200,
              decoration: InputDecoration(
                labelText: title,
                counterText: '',
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => change(() => checked = false),
            ),
          ),
      ],
      action(
        tr.coachCheck,
        (c != null
                ? choice != null
                : claim.text.trim().isNotEmpty && quote.text.trim().isNotEmpty)
            ? check
            : null,
      ),
      if (checked && !passed) ...[
        const SizedBox(height: 10),
        DeskNotice(
          c != null ? tr.coachWrong(c.reason) : tr.coachQuoteMiss,
          tone: NoticeTone.information,
        ),
      ],
      if (checked && !passed) ...modelFeedback(),
      if (c == null || checked) source(expanded: false),
      TextButton(onPressed: () => go(_Step.read), child: Text(tr.coachReread)),
    ];
  }

  String evidenceFeedback() {
    final statement = normalize(claim.text), citation = normalize(quote.text);
    if (citation.contains(statement) ||
        statement == normalize(widget.passage.text)) {
      return tr.coachCopied;
    }
    final numbers = RegExp(r'\d+(?:[.,]\d+)*%?');
    Set<String> figures(String s) =>
        numbers.allMatches(s).map((m) => m[0]!).toSet();
    final missing = figures(statement).difference(figures(citation));
    return missing.isEmpty
        ? tr.coachReviewLimit
        : tr.coachNumbers(missing.join(', '));
  }

  StudyTurn? get savedReview =>
      adviceId == null ? null : widget.savedAdvice(adviceId!);

  List<Widget> modelFeedback() => [
    TextButton.icon(
      onPressed: () =>
          widget.onDiscuss(assessmentPassage, assessmentQuestion()),
      icon: const Icon(Icons.forum_outlined, size: 16),
      label: Text(tr.coachAgentReview),
    ),
    if (widget.engine.profile.enabled || widget.engine.installed) ...[
      TextButton.icon(
        onPressed: working ? null : explain,
        icon: const Icon(Icons.school_outlined, size: 16),
        label: Text(tr.coachGetAdvice),
      ),
      if (working) const LinearProgressIndicator(minHeight: 2),
    ],
    if (adviceError case final message?) Text(message),
    if (savedReview case final turn?) ...[
      if (turn.reply.agent case final author?) label(author),
      DocumentText(
        turn.reply.text,
        baseUrl: assessmentPassage.url,
        citationCount: turn.reply.passages.length,
        onCitation: (index) =>
            showEvidencePassage(context, turn.reply.passages[index]),
      ),
      TextButton(
        onPressed: () => widget.onOpenAdvice(turn),
        child: Text(tr.historyResume),
      ),
    ],
  ];

  List<Widget> review() {
    final c = widget.course;
    return [
      if (c != null) ...[
        DeskNotice(tr.correctAnswer(c.reason), tone: NoticeTone.success),
        label(tr.coachYourAnswer),
        Text(c.options[c.correct]),
        if (!widget.completed) ...[
          const SizedBox(height: 12),
          action(tr.markComplete, widget.onComplete),
        ] else
          label(tr.coachLessonDone),
      ] else ...[
        DeskNotice(tr.coachQuoteFound, tone: NoticeTone.success),
        label(tr.coachMyClaim),
        SelectableText(claim.text),
        label(tr.coachMyQuote),
        SelectableText(quote.text),
        const SizedBox(height: 12),
        Text(
          evidenceFeedback(),
          style: const TextStyle(color: muted, height: 1.45),
        ),
      ],
      ...modelFeedback(),
      TextButton(
        onPressed: () => change(() {
          step = _Step.practice;
          checked = false;
        }, toTop: true),
        child: Text(tr.coachRevise),
      ),
      if (widget.nextTitle case final title?) ...[
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr.coachCourse),
          subtitle: Text(title),
          trailing: const Icon(Icons.arrow_forward, size: 16),
          onTap: widget.onNext,
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final names = [tr.coachReadStep, tr.coachPracticeStep, tr.coachReviewStep];
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(15, 12, 15, 18),
      children: [
        Text(widget.title, style: heading(21)),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final (i, name) in names.indexed)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 3,
                        color: i <= step.index ? teal : line,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        name,
                        style: TextStyle(
                          color: i == step.index ? teal : muted,
                          fontSize: 12,
                          fontWeight: i == step.index
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        ...switch (step) {
          _Step.read => reading(),
          _Step.practice => practice(),
          _Step.review => review(),
        },
      ],
    );
  }
}
