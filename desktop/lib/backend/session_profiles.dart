import 'dart:convert';

/// Session credentials never enter the serialized provider preferences.
class SessionProfiles {
  String? key(String provider, String base) => _keys[(provider, base)];
  final _keys = <(String, String), String>{};
  Map<String, dynamic> settings(
    String method,
    Map<String, Object> args,
    String? saved,
    void Function(String) persist,
  ) {
    final data = jsonDecode(
      saved ?? '{"provider":"openAI","enabled":false,"profiles":{}}',
    ) as Map<String, dynamic>;
    final profiles = data['profiles'] as Map, provider = args['provider'];
    if (method == 'saveModelProfile') {
      data['provider'] = provider;
      data['enabled'] = args['enabled'];
      if (args['enabled'] == true) {
        final base = args['base'] as String;
        _keys.removeWhere((k, _) => k.$1 == provider && k.$2 != base);
        if (args['key'] case final String key when key.isNotEmpty) {
          _keys[(provider as String, base)] = key;
        }
        profiles[provider] = {'base': base, 'model': args['model']};
      }
    } else if (method == 'forgetModelProfile') {
      profiles.remove(provider);
      _keys.removeWhere((k, _) => k.$1 == provider);
      if (provider == data['provider']) data['enabled'] = false;
    }
    if (method != 'modelProfile') persist(jsonEncode(data));
    for (final entry in profiles.entries) {
      entry.value['hasKey'] = _keys.containsKey((
        entry.key as String,
        entry.value['base'] as String,
      ));
    }
    return data;
  }
}
