import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';

import '../backend/model_api.dart';
import '../backend/workbench.dart';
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
  bool checked = false, working = false;
  String? advice;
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
    }),
  );

  void change(VoidCallback update, {bool toTop = false}) {
    setState(() {
      update();
      advice = null;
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

  Future<void> explain() async {
    final c = widget.course, p = readingPassage;
    final request = ++adviceRequest;
    final lesson =
        c ??
        Lesson.evidence(
          EvidenceStudy('wiki|coach|${widget.nodeId}', widget.title, [p]),
        );
    final prompt = c == null
        ? tr.coachAssessClaim(claim.text, quote.text)
        : tr.coachAssessChoice(c.question, c.options[choice!], c.reason);
    setState(() {
      working = true;
      advice = null;
    });
    String result;
    try {
      final reply = await widget.engine.ask(lesson, prompt, sources: [p]);
      result = reply.text;
    } on ApiFailure catch (e) {
      result = e.message;
    } catch (_) {
      result = tr.inferenceFailed;
    }
    if (mounted && request == adviceRequest) {
      setState(() {
        working = false;
        advice = result;
      });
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

  List<Widget> modelFeedback() => [
    if (widget.engine.profile.enabled || widget.engine.installed) ...[
      TextButton.icon(
        onPressed: working ? null : explain,
        icon: const Icon(Icons.school_outlined, size: 16),
        label: Text(tr.coachGetAdvice),
      ),
      if (working) const LinearProgressIndicator(minHeight: 2),
      if (advice case final text?)
        DocumentText(text, baseUrl: widget.passage.url),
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
