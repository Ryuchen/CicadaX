import 'package:material_ui/material_ui.dart';

import '../backend/web_clip.dart';
import '../backend/search_excerpt.dart';
import '../journal_editor.dart' show discardEdits;
import '../language.dart';
import '../search_highlight.dart';
import '../desk_controls.dart';
import '../visuals.dart';

typedef ManualExcerpt = ({String title, String url, String excerpt});

class WebResearchPane extends StatefulWidget {
  const WebResearchPane({
    super.key,
    required this.anchorTitle,
    required this.draft,
    required this.onDraft,
    required this.initialQuery,
    required this.search,
    required this.isSaved,
    required this.openUrl,
    required this.capture,
    required this.onBack,
  });

  final String anchorTitle, initialQuery;
  final ManualExcerpt? draft;
  final ValueChanged<ManualExcerpt?> onDraft;
  final Future<Map<String, dynamic>> Function(String query) search;
  final bool Function(String url) isSaved;
  final ValueChanged<String> openUrl;
  final Future<void> Function({
    required String title,
    required String url,
    required String excerpt,
    required String query,
    required String kind,
    required bool ask,
  })
  capture;
  final VoidCallback onBack;

  @override
  State<WebResearchPane> createState() => _WebResearchPaneState();
}

const _queryLimit = 300;

String _limitedQuery(String value) =>
    String.fromCharCodes(value.trim().runes.take(_queryLimit)).trim();

enum _SearchState { idle, loading, results, empty, unavailable }

class _WebResearchPaneState extends State<WebResearchPane> {
  late final _query = TextEditingController(
    text: _limitedQuery(widget.initialQuery),
  );
  late final _title = TextEditingController(text: widget.draft?.title);
  late final _url = TextEditingController(text: widget.draft?.url);
  late final _excerpt = TextEditingController(text: widget.draft?.excerpt);
  final _form = GlobalKey<FormState>();
  final _titleFocus = FocusNode(),
      _urlFocus = FocusNode(),
      _excerptFocus = FocusNode();
  FocusNode? _invalid;
  final _resultHeading = GlobalKey();
  _SearchState _status = _SearchState.idle;
  String _submitted = '', _kind = 'web';
  late bool _manualOpen = widget.draft != null;
  bool _saving = false;
  bool get _hasDraft =>
      _title.text.isNotEmpty ||
      _url.text.isNotEmpty ||
      _excerpt.text.isNotEmpty;

  void _remember(String _) {
    widget.onDraft(
      _hasDraft
          ? (title: _title.text, url: _url.text, excerpt: _excerpt.text)
          : null,
    );
    setState(() {});
  }

  Future<void> _discard() async {
    if (!await discardEdits(context) || !mounted) return;
    _title.clear();
    _url.clear();
    _excerpt.clear();
    widget.onDraft(null);
    setState(() => _manualOpen = false);
  }

  final _expandedExcerpts = <String>{};
  List<({String title, Uri url, String excerpt})> _results = [];

  @override
  void dispose() {
    _query.dispose();
    _titleFocus.dispose();
    _urlFocus.dispose();
    _excerptFocus.dispose();
    _title.dispose();
    _url.dispose();
    _excerpt.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final query = _limitedQuery(_query.text);
    if (query.isEmpty || _status == _SearchState.loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _status = _SearchState.loading;
      _submitted = query;
      _results = [];
      _expandedExcerpts.clear();
    });
    try {
      final reply = await widget.search(query);
      if (!mounted) return;
      final results = <({String title, Uri url, String excerpt})>[];
      final raw = reply['results'];
      if (reply['status'] == 'ok' && raw is List) {
        for (final item in raw.whereType<Map>()) {
          final title = item['title'];
          final link = item['url'];
          final snippet = item['snippet'];
          if (title is! String || link is! String || title.trim().isEmpty) {
            continue;
          }
          final url = researchSourceUri(link);
          if (url == null || results.any((item) => item.url == url)) continue;
          results.add((
            title: title.trim(),
            url: url,
            excerpt: snippet is String ? snippet.trim() : '',
          ));
        }
      }
      setState(() {
        _kind = reply['kind'] == 'instant' ? 'instant' : 'web';
        _results = results;
        _status = results.isNotEmpty
            ? _SearchState.results
            : reply['status'] == 'empty'
            ? _SearchState.empty
            : _SearchState.unavailable;
      });
    } catch (_) {
      if (mounted) setState(() => _status = _SearchState.unavailable);
    }
    if (!mounted || _results.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final heading = _resultHeading.currentContext;
      if (heading == null || _limitedQuery(_query.text) != query) return;
      Scrollable.ensureVisible(
        heading,
        duration: MediaQuery.disableAnimationsOf(heading)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  String _reject(FocusNode field, String message) {
    _invalid ??= field;
    return message;
  }

  Future<void> _saveManual(bool ask) async {
    if (_saving) return;
    _invalid = null;
    if (_form.currentState?.validate() != true) {
      _invalid?.requestFocus();
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.capture(
        title: _title.text.trim(),
        url: researchSourceUri(_url.text)!.toString(),
        excerpt: _excerpt.text.trim(),
        query: '',
        kind: 'manual',
        ask: ask,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _searchBar() {
    final loading = _status == _SearchState.loading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DeskField(
          tr.webResearchQuery,
          child: TextField(
            controller: _query,
            maxLength: _queryLimit,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _submit(),
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              counterText: '',
              prefixIcon: Icon(Icons.search, size: 16),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(tr.webResearchPrivacy, style: context.desk.help),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            FilledButton(
              onPressed: loading || _query.text.trim().isEmpty ? null : _submit,
              child: Text(tr.webResearchSearch),
            ),
            TextButton.icon(
              onPressed: _query.text.trim().isEmpty
                  ? null
                  : () => widget.openUrl(
                      Uri.https('duckduckgo.com', '/', {
                        'q': _limitedQuery(_query.text),
                      }).toString(),
                    ),
              icon: const Icon(Icons.north_east, size: 15),
              label: Text(tr.webResearchOpenDuckDuckGo),
            ),
          ],
        ),
      ],
    );
  }

  Widget _resultsPanel() {
    if (_status == _SearchState.idle) return const SizedBox.shrink();
    final liveMessage = switch (_status) {
      _SearchState.idle || _SearchState.results => null,
      _SearchState.loading => tr.webResearchLoading,
      _SearchState.empty => tr.webResearchEmpty,
      _SearchState.unavailable => tr.webResearchUnavailable,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(height: 28, color: context.desk.line),
        if (liveMessage != null)
          Semantics(
            liveRegion: true,
            child: Text(
              liveMessage,
              style: context.desk.help.copyWith(
                color: _status == _SearchState.unavailable
                    ? context.desk.errorInk
                    : context.desk.muted,
              ),
            ),
          ),
        if (_status == _SearchState.loading) ...[
          const SizedBox(height: 10),
          const LinearProgressIndicator(minHeight: 2),
        ],
        if (_results.isNotEmpty) ...[
          Text(
            tr.searchResultsShown(_results.length),
            key: _resultHeading,
            style: context.desk.sectionTitle,
          ),
          const SizedBox(height: 4),
          Text(_submitted, style: context.desk.help),
          for (final item in _results) _result(item),
        ],
      ],
    );
  }

  Widget _result(({String title, Uri url, String excerpt}) item) {
    final link = item.url.toString();
    final saved = widget.isSaved(link);
    final terms = searchTerms(_submitted);
    void capture(bool ask) {
      widget.capture(
        title: item.title,
        url: link,
        excerpt: item.excerpt,
        query: _submitted,
        kind: _kind,
        ask: ask,
      );
      if (mounted) setState(() {});
    }

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(13, 9, 13, 10),
      decoration: BoxDecoration(
        color: context.desk.frost,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.desk.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                saved ? Icons.bookmark : Icons.language_outlined,
                size: 15,
                color: context.desk.readingColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.url.host,
                  style: context.desk.help,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: tr.openOriginal,
                onPressed: () => widget.openUrl(link),
                icon: const Icon(Icons.north_east, size: 16),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          SelectableText(item.title, style: context.desk.sectionTitle),
          const SizedBox(height: 8),
          if (item.excerpt.isEmpty)
            Text(tr.webResearchNoExcerpt, style: context.desk.help)
          else ...[
            Text(
              tr.clipEvidenceKind(_kind),
              style: context.desk.label.copyWith(
                color: context.desk.readingColor,
              ),
            ),
            const SizedBox(height: 4),
            LayoutBuilder(
              builder: (context, box) {
                final excerpt = searchHighlight(
                  item.excerpt,
                  terms,
                  context.desk.readingColor,
                  context.desk.prose,
                );
                final measure = TextPainter(
                  text: excerpt,
                  maxLines: 3,
                  ellipsis: '…',
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                )..layout(maxWidth: box.maxWidth);
                final long = measure.didExceedMaxLines;
                measure.dispose();
                final expanded = _expandedExcerpts.contains(link);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!long || expanded)
                      SelectableText.rich(excerpt)
                    else
                      Text.rich(
                        excerpt,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (long)
                      TextButton(
                        onPressed: () => setState(() {
                          if (expanded) {
                            _expandedExcerpts.remove(link);
                          } else {
                            _expandedExcerpts.add(link);
                          }
                        }),
                        child: Text(
                          expanded
                              ? tr.searchLessExcerpt
                              : tr.searchMoreExcerpt,
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
          const Divider(height: 16),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => capture(false),
                icon: Icon(saved ? Icons.my_location : Icons.add, size: 15),
                label: Text(
                  saved ? tr.webResearchViewSaved : tr.webResearchSave,
                ),
              ),
              if (item.excerpt.isNotEmpty)
                TextButton(
                  onPressed: () => capture(true),
                  child: Text(saved ? tr.askAgent : tr.webResearchSaveAndAsk),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _manual() {
    final update =
        _manualOpen && _url.text.isNotEmpty && widget.isSaved(_url.text.trim());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => setState(() => _manualOpen = !_manualOpen),
            icon: Icon(_manualOpen ? Icons.expand_less : Icons.add, size: 18),
            label: Text(tr.webResearchManual),
          ),
        ),
        if (_manualOpen)
          Form(
            key: _form,
            autovalidateMode: AutovalidateMode.onUserInteractionIfError,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                DeskField(
                  tr.webResearchTitle,
                  child: TextFormField(
                    focusNode: _titleFocus,
                    autofocus: true,
                    controller: _title,
                    onChanged: _remember,
                    maxLength: 300,
                    decoration: const InputDecoration(counterText: ''),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? _reject(_titleFocus, tr.webResearchRequired)
                        : null,
                  ),
                ),
                const SizedBox(height: 16),
                DeskField(
                  tr.webResearchUrl,
                  child: TextFormField(
                    focusNode: _urlFocus,
                    controller: _url,
                    onChanged: _remember,
                    keyboardType: TextInputType.url,
                    maxLength: 2048,
                    decoration: const InputDecoration(counterText: ''),
                    validator: (value) => researchSourceUri(value ?? '') == null
                        ? _reject(_urlFocus, tr.webResearchInvalidUrl)
                        : null,
                  ),
                ),
                const SizedBox(height: 16),
                DeskField(
                  tr.webResearchExcerpt,
                  child: TextFormField(
                    focusNode: _excerptFocus,
                    controller: _excerpt,
                    onChanged: _remember,
                    style: context.desk.prose,
                    minLines: 3,
                    maxLines: 6,
                    maxLength: 6000,
                    validator: (value) => value == null || value.trim().isEmpty
                        ? _reject(_excerptFocus, tr.webResearchRequired)
                        : null,
                  ),
                ),
                if (_hasDraft)
                  Wrap(
                    spacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        _saving ? tr.journalSaving : tr.journalDraft,
                        style: context.desk.help,
                      ),
                      TextButton(
                        onPressed: _saving ? null : _discard,
                        child: Text(tr.journalDiscardAction),
                      ),
                    ],
                  ),
                if (update)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      tr.webResearchUpdateHint,
                      style: context.desk.help,
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    FilledButton.tonal(
                      onPressed: _saving ? null : () => _saveManual(false),
                      child: Text(
                        update ? tr.webResearchUpdate : tr.webResearchSave,
                      ),
                    ),
                    TextButton(
                      onPressed: _saving ? null : () => _saveManual(true),
                      child: Text(
                        update
                            ? tr.webResearchUpdateAsk
                            : tr.webResearchSaveAndAsk,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
    children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: widget.onBack,
          icon: const Icon(Icons.arrow_back, size: 17),
          label: Text(tr.webResearchBack),
        ),
      ),
      const SizedBox(height: 6),
      Text(tr.webResearchAnchor, style: context.desk.help),
      const SizedBox(height: 4),
      Text(widget.anchorTitle, style: context.desk.sectionTitle),
      const SizedBox(height: 16),
      _searchBar(),
      _manual(),
      _resultsPanel(),
    ],
  );
}
