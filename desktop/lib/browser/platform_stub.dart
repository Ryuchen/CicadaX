Never _unavailable() => throw UnsupportedError('Web platform only');
bool openSource(String url) => _unavailable();
void writePreference(String key, String value) => _unavailable();
Map<String, dynamic> settings(String method, Map<String, Object> args) =>
    _unavailable();
Future<(int, String)> modelRequest(
  String provider,
  String base,
  String operation,
  String newKey,
  Map<String, Object>? body,
) => _unavailable();
