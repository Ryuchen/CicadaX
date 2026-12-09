import 'document_outline.dart';

const repositorySlug = 'Ryuchen/CicadaX';

abstract interface class DocumentSource {
  Map<String, RepositoryDoc> get files;
  Future<void> restore();
  Future<void> refresh();
  void close();
}

abstract interface class LazyDocumentSource implements DocumentSource {
  Future<void> hydrate(String path);
  Future<Map<String, String>> searchSections(String term);
}

class RepositoryDoc {
  RepositoryDoc(this.path, this.sha, this.text) : _outline = null;
  RepositoryDoc.outline(this.path, this.sha, List<DocSection> sections)
    : text = '',
      _outline = sections;
  final List<DocSection>? _outline;
  final String path, sha, text;
  bool get loaded => _outline == null;
  String get url =>
      Uri.https('github.com', '/$repositorySlug/blob/main/$path').toString();
  late final List<DocSection> sections =
      _outline ?? documentSections(path, text);
  String get title => sections.first.title;
}
