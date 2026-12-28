/// Both the local bridge and the macOS reader use this revisioned contract.
abstract interface class StudyVault {
  Future<Map<String, dynamic>> load();
  Future<Map<String, dynamic>> save(
    Map<String, dynamic> study,
    String revision,
  );
  Future<Map<String, dynamic>> migrate(
    Map<String, dynamic> legacy,
    String source,
  );
}

const vaultHeader = 'X-CicadaX-Vault';

/// Older services return a plain revision without a vault prefix.
String? revisionVault(String? revision) {
  if (revision == null) return null;
  final separator = revision.indexOf('.');
  return separator > 0 ? revision.substring(0, separator) : null;
}

class StudyVaultChanged implements Exception {
  const StudyVaultChanged();
}

/// Only a vault-relative file name may reach the browser, never note contents.
abstract interface class StudyFileIssue {
  String? get file;
}

class InvalidStudyFile extends FormatException implements StudyFileIssue {
  const InvalidStudyFile(this.file) : super('Invalid learner record in $file');
  @override
  final String file;
}

class StudySizeLimit implements Exception {
  const StudySizeLimit();
}

bool sameJson(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.entries.every(
          (entry) =>
              b.containsKey(entry.key) && sameJson(entry.value, b[entry.key]),
        );
  }
  if (a is List && b is List) {
    return a.length == b.length &&
        a.indexed.every((entry) => sameJson(entry.$2, b[entry.$1]));
  }
  return a == b;
}

/// A lost acknowledgement can only be recovered from the exact snapshot.
bool sameSubmission(Map<String, dynamic> current, Map<String, dynamic> study) {
  final submitted = {...study}
    ..remove('removeExcerpt')
    ..remove('pickedExcerpts');
  for (final key in ['deskFocus', 'coach', 'webClips']) {
    if (!submitted.containsKey(key)) {
      submitted[key] = key == 'deskFocus' ? null : <String, dynamic>{};
    }
  }
  // The directory scan returns these rows in filename order.
  final saved = {...current};
  for (final key in ['researchStudies', 'handoffs']) {
    for (final state in [submitted, saved]) {
      if (state[key] case final List rows) {
        state[key] = [...rows]
          ..sort((a, b) => '${a['id']}'.compareTo('${b['id']}'));
      }
    }
  }
  return sameJson(saved, submitted);
}
