import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';

import '../backend/workbench.dart';
import '../tutor_pane.dart' show showEvidencePassage;
import '../document_text.dart';
import '../knowledge_graph.dart';
import '../language.dart';
import '../desk_controls.dart';
import '../visuals.dart';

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
    required this.draft,
    required this.onDraft,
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
  final Json? draft;
  final ValueChanged<Json> onDraft;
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
      final saved = widget.draft;
      if (saved?['claim'] case final String text) claim.text = text;
      if (saved?['quote'] case final String text) quote.text = text;
      if (saved != null && saved['version'] == version) {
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

  void save() => widget.onDraft({
    'version': version,
    'step': step.name,
    'choice': choice,
    'page': page,
    'claim': claim.text,
    'quote': quote.text,
    'checked': checked,
    if (adviceId != null) 'adviceId': adviceId,
  });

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

  TextStyle get _text => context.desk.prose;
  TextStyle get _caption => context.desk.help;
  TextStyle get _label =>
      context.desk.label.copyWith(color: context.desk.readingColor);

  Widget surface(
    Widget child, {
    EdgeInsets padding = const EdgeInsets.all(12),
  }) => Material(
    color: context.desk.frost,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: context.desk.line),
      borderRadius: BorderRadius.circular(8),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );

  Widget source({required bool expanded}) {
    final passage = readingPassage;
    final total = widget.course?.sections.length ?? 1;
    final title =
        passage.title != widget.title && passage.title.trim().isNotEmpty
        ? passage.title
        : tr.coachKeyEvidence;
    final original = SelectableText(passage.text, style: _text);
    final paging = total > 1
        ? Row(
            children: [
              Expanded(
                child: Text(
                  tr.coachReadingPage(page + 1, total),
                  style: _caption,
                ),
              ),
              IconButton(
                tooltip: tr.coachPrevPassage,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
                padding: EdgeInsets.zero,
                onPressed: page > 0 ? () => change(() => page--) : null,
                icon: const Icon(Icons.chevron_left, size: 19),
              ),
              IconButton(
                tooltip: tr.coachNextPassage,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
                padding: EdgeInsets.zero,
                onPressed: page + 1 < total ? () => change(() => page++) : null,
                icon: const Icon(Icons.chevron_right, size: 19),
              ),
            ],
          )
        : null;
    if (expanded) {
      return surface(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: context.desk.label),
            const SizedBox(height: 4),
            original,
            ?paging,
          ],
        ),
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 11),
      );
    }
    return surface(
      ExpansionTile(
        key: ValueKey((step, widget.nodeId)),
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(
          Icons.format_quote,
          size: 17,
          color: context.desk.readingColor,
        ),
        title: Text(tr.coachKeyEvidence, style: context.desk.label),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ?paging,
          if (title != tr.coachKeyEvidence) ...[
            Text(title, style: context.desk.label),
            const SizedBox(height: 4),
          ],
          Align(alignment: AlignmentDirectional.centerStart, child: original),
        ],
      ),
      padding: EdgeInsets.zero,
    );
  }

  Widget action(String text, VoidCallback? callback) =>
      FilledButton(onPressed: callback, child: Text(text));

  List<Widget> reading() => [
    Text(tr.coachReadingFocus, style: _label),
    const SizedBox(height: 4),
    Text(widget.course?.lead ?? readPrompt, style: _text),
    const SizedBox(height: 12),
    source(expanded: true),
  ];

  Widget option(int index, String answer) {
    final selected = choice == index;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        selected: selected,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            alignment: AlignmentDirectional.centerStart,
            backgroundColor: selected
                ? context.desk.selectedSurface
                : Colors.transparent,
            foregroundColor: context.desk.ink,
            side: BorderSide(
              color: selected ? context.desk.actionColor : context.desk.line,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(11),
            ),
          ),
          onPressed: () => change(() {
            choice = index;
            checked = false;
          }),
          child: Row(
            children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: selected ? context.desk.actionColor : context.desk.muted,
                size: 17,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(answer, style: _text)),
            ],
          ),
        ),
      ),
    );
  }

  Widget exerciseField(TextEditingController controller, String title) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: DeskField(
          title,
          child: TextField(
            controller: controller,
            minLines: 2,
            maxLines: 4,
            maxLength: 1200,
            style: _text,
            decoration: const InputDecoration(counterText: ''),
            onChanged: (_) => change(() => checked = false),
          ),
        ),
      );

  List<Widget> practice() {
    final course = widget.course;
    final canCheck = course != null
        ? choice != null
        : claim.text.trim().isNotEmpty && quote.text.trim().isNotEmpty;
    return [
      Text(tr.coachCaseQuestion, style: _label),
      const SizedBox(height: 4),
      Text(course?.question ?? readPrompt, style: context.desk.itemTitle),
      const SizedBox(height: 12),
      if (course != null) ...[
        if (course.scenario.isNotEmpty) ...[
          surface(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr.fieldExample, style: _caption),
                const SizedBox(height: 4),
                Text(course.scenario, style: _text),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        for (final (index, answer) in course.options.indexed)
          option(index, answer),
      ] else ...[
        source(expanded: false),
        const SizedBox(height: 13),
        exerciseField(claim, tr.coachMyClaim),
        exerciseField(quote, tr.coachMyQuote),
      ],
      action(tr.coachCheck, canCheck ? check : null),
      if (checked && !passed) ...[
        const SizedBox(height: 8),
        DeskNotice(
          course != null ? tr.coachWrong(course.reason) : tr.coachQuoteMiss,
          tone: NoticeTone.information,
        ),
        if (course != null) ...[
          const SizedBox(height: 8),
          source(expanded: false),
        ],
        ...modelFeedback(),
      ],
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: () => go(_Step.read),
          child: Text(tr.coachReread),
        ),
      ),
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
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: () =>
            widget.onDiscuss(assessmentPassage, assessmentQuestion()),
        icon: const Icon(Icons.forum_outlined, size: 16),
        label: Text(tr.coachAgentReview),
      ),
    ),
    if (widget.engine.profile.enabled || widget.engine.installed) ...[
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: working ? null : explain,
          icon: const Icon(Icons.school_outlined, size: 16),
          label: Text(tr.coachGetAdvice),
        ),
      ),
      if (working) const LinearProgressIndicator(minHeight: 2),
    ],
    if (adviceError case final message?)
      DeskNotice(message, tone: NoticeTone.error),
    if (savedReview case final turn?)
      surface(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (turn.reply.agent case final author?) ...[
              Text(author, style: _caption),
              const SizedBox(height: 6),
            ],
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
        ),
      ),
  ];

  List<Widget> review() {
    final course = widget.course;
    return [
      if (course != null) ...[
        Text(tr.coachRationale, style: _label),
        const SizedBox(height: 5),
        DeskNotice(tr.correctAnswer(course.reason), tone: NoticeTone.success),
        const SizedBox(height: 10),
        surface(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr.coachYourAnswer, style: _caption),
              const SizedBox(height: 4),
              Text(course.options[course.correct], style: _text),
            ],
          ),
        ),
        if (widget.completed) ...[
          const SizedBox(height: 8),
          Text(tr.coachLessonDone, style: _caption),
        ],
      ] else ...[
        DeskNotice(tr.coachQuoteFound, tone: NoticeTone.success),
        const SizedBox(height: 10),
        surface(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr.coachMyClaim, style: _caption),
              const SizedBox(height: 4),
              SelectableText(claim.text, style: _text),
              const SizedBox(height: 8),
              Divider(height: 1, color: context.desk.line),
              const SizedBox(height: 8),
              Text(tr.coachMyQuote, style: _caption),
              const SizedBox(height: 4),
              SelectableText(quote.text, style: _text),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(tr.coachCheckScope, style: _label),
        const SizedBox(height: 4),
        Text(evidenceFeedback(), style: _text),
      ],
      const SizedBox(height: 4),
      ...modelFeedback(),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: () => change(() {
            step = _Step.practice;
            checked = false;
          }, toTop: true),
          child: Text(tr.coachRevise),
        ),
      ),
      if (widget.nextTitle case final title?) ...[
        const SizedBox(height: 6),
        surface(
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            dense: true,
            title: Text(tr.coachCourse, style: _caption),
            subtitle: Text(title, style: context.desk.label),
            trailing: Icon(
              Icons.arrow_forward,
              color: context.desk.actionColor,
              size: 16,
            ),
            onTap: widget.onNext,
          ),
          padding: EdgeInsets.zero,
        ),
      ],
    ];
  }

  Widget steps() {
    final names = [tr.coachReadStep, tr.coachPracticeStep, tr.coachReviewStep];
    return Wrap(
      spacing: 5,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (index, name) in names.indexed) ...[
          if (index > 0)
            Icon(Icons.chevron_right, size: 12, color: context.desk.muted),
          Semantics(
            selected: index == step.index,
            child: Text(name, style: index == step.index ? _label : _caption),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final source = Uri.tryParse(widget.passage.url ?? '');
    final contextLabel =
        widget.course?.track ??
        [
          tr.cardKind(widget.kind.name),
          if (source != null &&
              (source.scheme == 'https' || source.scheme == 'http') &&
              source.host.isNotEmpty)
            source.host,
        ].join(' · ');
    final Widget? primaryAction = switch (step) {
      _Step.read => action(tr.coachStartPractice, () => go(_Step.practice)),
      _Step.review when widget.course != null && !widget.completed => action(
        tr.markComplete,
        widget.onComplete,
      ),
      _ => null,
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        final pinnedAction = constraints.maxHeight >= 195
            ? primaryAction
            : null;
        return Column(
          children: [
            Expanded(
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                children: [
                  Text(
                    contextLabel,
                    style: _caption,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(widget.title, style: context.desk.pageTitle),
                  const SizedBox(height: 9),
                  steps(),
                  const SizedBox(height: 12),
                  ...switch (step) {
                    _Step.read => reading(),
                    _Step.practice => practice(),
                    _Step.review => review(),
                  },
                  if (pinnedAction == null && primaryAction != null) ...[
                    const SizedBox(height: 10),
                    primaryAction,
                  ],
                ],
              ),
            ),
            if (pinnedAction != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 7),
                decoration: BoxDecoration(
                  color: context.desk.paper,
                  border: Border(top: BorderSide(color: context.desk.line)),
                ),
                child: pinnedAction,
              ),
          ],
        );
      },
    );
  }
}
