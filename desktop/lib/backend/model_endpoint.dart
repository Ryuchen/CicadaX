const _loopback = {'localhost', '127.0.0.1', '::1'};

bool validModelEndpoint(Uri uri) =>
    uri.hasAuthority &&
    uri.host.isNotEmpty &&
    !uri.authority.contains('@') &&
    !uri.hasQuery &&
    !uri.hasFragment &&
    (uri.scheme == 'https' ||
        uri.scheme == 'http' && _loopback.contains(uri.host));

Duration modelTimeout(Uri uri, {required bool listing}) {
  if (listing) return const Duration(seconds: 15);
  // Local inference can include model loading and a long first token delay.
  return Duration(seconds: _loopback.contains(uri.host) ? 180 : 75);
}
