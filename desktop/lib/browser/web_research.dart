import 'package:material_ui/material_ui.dart';

import '../backend/web_clip.dart';
import '../backend/search_excerpt.dart';
import '../language.dart';
import '../search_highlight.dart';
import '../visuals.dart';

class WebResearchPane extends StatefulWidget {
  const WebResearchPane({
    super.key,
    required this.anchorTitle,
    required this.initialQuery,
    required this.search,
    required this.isSaved,
    required this.openUrl,
    required this.capture,
    required this.onBack,
  });

  final String anchorTitle, initialQuery;
  final Future<Map<String, dynamic>> Function(String query) search;
  final bool Function(String url) isSaved;
  final ValueChanged<String> openUrl;
  final void Function({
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
  final _title = TextEditingController();
  final _url = TextEditingController();
  final _excerpt = TextEditingController();
  final _form = GlobalKey<FormState>();
  final _resultHeading = GlobalKey();
  _SearchState _status = _SearchState.idle;
  String _submitted = '', _kind = 'web';
  bool _manualOpen = false;
  final _expandedExcerpts = <String>{};
  List<({String title, Uri url, String excerpt})> _results = [];

  @override
  void dispose() {
    _query.dispose();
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

  void _saveManual(bool ask) {
    if (_form.currentState?.validate() != true) return;
    widget.capture(
      title: _title.text.trim(),
      url: researchSourceUri(_url.text)!.toString(),
      excerpt: _excerpt.text.trim(),
      query: '',
      kind: 'manual',
      ask: ask,
    );
  }

  Widget _searchBar() {
    final loading = _status == _SearchState.loading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _query,
          maxLength: _queryLimit,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _submit(),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: tr.webResearchQuery,
            counterText: '',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.search, size: 20),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          tr.webResearchPrivacy,
          style: const TextStyle(fontSize: 12, color: muted, height: 1.4),
        ),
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
        const Divider(height: 28, color: line),
        if (liveMessage != null)
          Semantics(
            liveRegion: true,
            child: Text(
              liveMessage,
              style: const TextStyle(color: muted, height: 1.5),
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
            style: readingHeading(16),
          ),
          const SizedBox(height: 4),
          Text(_submitted, style: const TextStyle(fontSize: 12, color: muted)),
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
        color: frost,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                saved ? Icons.bookmark : Icons.language_outlined,
                size: 15,
                color: readingColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.url.host,
                  style: const TextStyle(fontSize: 12, color: muted),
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
          SelectableText(item.title, style: readingHeading(17)),
          const SizedBox(height: 9),
          if (item.excerpt.isEmpty)
            Text(
              tr.webResearchNoExcerpt,
              style: const TextStyle(fontSize: 13, color: muted),
            )
          else ...[
            Text(
              tr.clipEvidenceKind(_kind),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: readingColor,
              ),
            ),
            const SizedBox(height: 3),
            LayoutBuilder(
              builder: (context, box) {
                final excerpt = searchHighlight(
                  item.excerpt,
                  terms,
                  readingColor,
                  const TextStyle(
                    color: ink,
                    fontSize: 14,
                    height: 1.5,
                    fontFamily: 'MiSans',
                  ),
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
          const Divider(height: 18),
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

  Widget _manual() => Column(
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              TextFormField(
                controller: _title,
                maxLength: 300,
                decoration: InputDecoration(
                  labelText: tr.webResearchTitle,
                  border: const OutlineInputBorder(),
                  counterText: '',
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? tr.webResearchRequired
                    : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _url,
                keyboardType: TextInputType.url,
                maxLength: 2048,
                decoration: InputDecoration(
                  labelText: tr.webResearchUrl,
                  border: const OutlineInputBorder(),
                  counterText: '',
                ),
                validator: (value) => researchSourceUri(value ?? '') == null
                    ? tr.webResearchInvalidUrl
                    : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _excerpt,
                minLines: 3,
                maxLines: 6,
                maxLength: 6000,
                decoration: InputDecoration(
                  labelText: tr.webResearchExcerpt,
                  alignLabelWithHint: true,
                  border: const OutlineInputBorder(),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? tr.webResearchRequired
                    : null,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilledButton.tonal(
                    onPressed: () => _saveManual(false),
                    child: Text(tr.webResearchSave),
                  ),
                  TextButton(
                    onPressed: () => _saveManual(true),
                    child: Text(tr.webResearchSaveAndAsk),
                  ),
                ],
              ),
            ],
          ),
        ),
    ],
  );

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
      Text(
        tr.webResearchAnchor,
        style: const TextStyle(fontSize: 12, color: muted),
      ),
      const SizedBox(height: 4),
      Text(widget.anchorTitle, style: readingHeading(22)),
      const SizedBox(height: 18),
      _searchBar(),
      _manual(),
      _resultsPanel(),
    ],
  );
}
