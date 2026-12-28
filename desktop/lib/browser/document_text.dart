import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../backend/obsidian_links.dart';
import '../visuals.dart';
import 'mermaid_diagram.dart';
import 'document_navigation.dart';

/// A quoted run of labelled notes is a common outline convention. Keep
/// ordinary quotations, continuations and fenced examples on the GFM path.
class _NoteQuote extends md.BlockquoteSyntax {
  const _NoteQuote();
  static final field = RegExp(
    r'^([\p{L}][\p{L}\p{N} /-]{0,18})(：|: )(.+)$',
    unicode: true,
  );

  @override
  List<md.Line> parseChildLines(md.BlockParser parser) {
    final lines = super.parseChildLines(parser);
    if (lines.length < 2 ||
        !lines.every((line) => field.hasMatch(line.content))) {
      return lines;
    }
    return [
      for (final (i, line) in lines.indexed) ...[
        if (i != 0) md.Line(''),
        md.Line(
          line.content.replaceFirstMapped(
            field,
            (m) => '**${m[1]}${m[2]!.trimRight()}** ${m[3]}',
          ),
        ),
      ],
    ];
  }
}

class _DiagramFence extends md.FencedCodeBlockSyntax {
  const _DiagramFence();
  @override
  md.Node parse(md.BlockParser parser) {
    final pre = super.parse(parser) as md.Element;
    final code = pre.children!.single as md.Element;
    if (code.attributes['class']?.toLowerCase() == 'language-mermaid') {
      return md.Element.text('mermaid-diagram', code.textContent);
    }
    return pre;
  }
}

class _DiagramBuilder extends MarkdownElementBuilder {
  @override
  bool isBlockElement() => true;
  @override
  Widget visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final source = element.textContent.trimRight();
    return MermaidDiagram(key: ValueKey(source), source: source);
  }
}

class _CitationSyntax extends md.InlineSyntax {
  _CitationSyntax(this.count) : super(r'\[S(\d+)\](?![\[(])');
  final int count;
  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final id = int.tryParse(match[1]!);
    if (id == null || id < 1 || id > count) return false;
    parser.addNode(
      md.Element.text('a', match[0]!)
        ..attributes['href'] = 'cicadax-citation:$id',
    );
    return true;
  }
}

class _CodeBlock implements SyntaxHighlighter {
  const _CodeBlock(this.style);
  final TextStyle style;

  @override
  TextSpan format(String source) => TextSpan(text: source, style: style);
}

class DocumentText extends StatelessWidget {
  static const _headingGap = EdgeInsets.only(top: 8);
  const DocumentText(
    this.data, {
    super.key,
    this.baseUrl,
    this.citationCount = 0,
    this.onCitation,
    this.onSelection,
    this.selectionFocus,
  });
  final String data;
  final String? baseUrl;
  final int citationCount;
  final ValueChanged<int>? onCitation;
  final ValueChanged<String>? onSelection;
  final FocusNode? selectionFocus;

  Uri? resolve(String? href) {
    if (href == null || href.trim().isEmpty) return null;
    final relative = Uri.tryParse(href);
    if (relative == null) return null;
    final uri = Uri.tryParse(baseUrl ?? '')?.resolveUri(relative);
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? uri
        : null;
  }

  void open(Uri uri) =>
      web.window.open(uri.toString(), '_blank', 'noopener,noreferrer');

  Widget image(Uri source, String? title, String? alt) {
    final link = resolve(source.toString());
    final label = alt?.isNotEmpty == true ? alt! : title ?? source.path;
    if (link == null) return Text(label);
    final parts = link.pathSegments;
    if (link.host == 'github.com' &&
        parts.length > 4 &&
        parts[2] == 'blob' &&
        parts[0] == 'Ryuchen' &&
        parts[1] == 'CicadaX') {
      final raw = Uri(
        scheme: 'https',
        host: 'raw.githubusercontent.com',
        pathSegments: [...parts.take(2), ...parts.skip(3)],
      );
      return Image.network(
        raw.toString(),
        semanticLabel: label,
        errorBuilder: (_, _, _) =>
            TextButton(onPressed: () => open(link), child: Text(label)),
      );
    }
    return TextButton.icon(
      onPressed: () => open(link),
      icon: const Icon(Icons.image_outlined),
      label: Text(label),
    );
  }

  @override
  Widget build(BuildContext context) => SelectionArea(
    focusNode: selectionFocus,
    onSelectionChanged: onSelection == null
        ? null
        : (value) => onSelection!(value?.plainText ?? ''),
    child: MarkdownBody(
      data: data,
      extensionSet: md.ExtensionSet.gitHubFlavored,
      inlineSyntaxes: [
        if (Uri.tryParse(baseUrl ?? '')?.scheme == 'cicadax-study')
          ObsidianLinkSyntax(),
        if (onCitation != null) _CitationSyntax(citationCount),
      ],
      blockSyntaxes: const [_DiagramFence(), _NoteQuote()],
      builders: {'mermaid-diagram': _DiagramBuilder()},
      onTapLink: (_, href, _) {
        if (onCitation != null &&
            href != null &&
            href.startsWith('cicadax-citation:')) {
          final id = int.tryParse(href.substring('cicadax-citation:'.length));
          if (id != null && id > 0 && id <= citationCount) onCitation!(id - 1);
          return;
        }
        final local = Uri.tryParse(baseUrl ?? '');
        final reference = Uri.tryParse(href ?? '');
        if (local?.scheme == 'cicadax-study' && reference != null) {
          if (ObsidianLink.locate(local!, reference) case final target?) {
            DocumentNavigation.follow(context, target);
            return;
          }
          if (!reference.hasAuthority && !reference.hasScheme) {
            DocumentNavigation.follow(context, local.resolveUri(reference));
            return;
          }
        }
        final link = resolve(href);
        if (link == null) return;
        final relative = Uri.tryParse(href ?? '');
        if (relative != null && !relative.hasScheme && !relative.hasAuthority) {
          var target = link;
          if (relative.path.startsWith('/') &&
              baseUrl?.startsWith(
                    'https://github.com/Ryuchen/CicadaX/blob/main/',
                  ) ==
                  true) {
            target = Uri.parse(
              'https://github.com/Ryuchen/CicadaX/blob/main$relative',
            );
          }
          if (DocumentNavigation.follow(context, target)) return;
          open(target);
        } else {
          open(link);
        }
      },
      imageBuilder: image,
      syntaxHighlighter: _CodeBlock(context.desk.code),
      styleSheet: MarkdownStyleSheet(
        p: context.desk.prose,
        strong: const TextStyle(
          fontFamily: 'MiSans-Bold',
          fontWeight: FontWeight.w700,
        ),
        a: TextStyle(
          color: context.desk.readingColor,
          decoration: TextDecoration.underline,
          decorationColor: context.desk.readingColor,
        ),
        h1: context.desk.pageTitle,
        h2: context.desk.sectionTitle,
        h3: context.desk.sectionTitle,
        h4: context.desk.sectionTitle,
        h5: context.desk.itemTitle,
        h6: context.desk.itemTitle,
        blockSpacing: 8,
        pPadding: data.contains('\n\n')
            ? const EdgeInsets.only(bottom: 8)
            : EdgeInsets.zero,
        h2Padding: _headingGap,
        h3Padding: _headingGap,
        h4Padding: _headingGap,
        h5Padding: _headingGap,
        h6Padding: _headingGap,
        listIndent: 20,
        listBullet: context.desk.prose.copyWith(color: context.desk.secondary),
        code: context.desk.prose.copyWith(
          fontFamily: 'monospace',
          fontFamilyFallback: const ['MiSans'],
          backgroundColor: context.desk.frost,
        ),
        codeblockPadding: const EdgeInsets.all(12),
        codeblockDecoration: BoxDecoration(
          color: context.desk.frost,
          border: Border.all(color: context.desk.line),
          borderRadius: BorderRadius.circular(8),
        ),
        tableColumnWidth: const IntrinsicColumnWidth(),
        tableBorder: TableBorder.all(color: context.desk.line),
        tableHead: context.desk.label,
        tableHeadAlign: TextAlign.left,
        tableBody: context.desk.prose,
        tableHeadCellsDecoration: BoxDecoration(color: context.desk.frost),
        tableCellsPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 8,
        ),
        blockquote: context.desk.prose.copyWith(color: context.desk.secondary),
        blockquotePadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 8,
        ),
        blockquoteDecoration: BoxDecoration(
          color: context.desk.frost,
          border: Border(left: BorderSide(color: context.desk.readingColor)),
        ),
        horizontalRuleDecoration: BoxDecoration(
          border: Border(top: BorderSide(color: context.desk.line)),
        ),
      ),
    ),
  );
}
