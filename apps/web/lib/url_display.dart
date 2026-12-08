final _schemePrefix = RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*://');

// Only the display of optional components uses Dart's URI parser. The API
// supplies the canonical hostname, domain, subdomain and path.
String urlForDisplay(String input) {
  if (_schemePrefix.hasMatch(input)) return input;
  return input.startsWith('//') ? 'http:$input' : 'http://$input';
}
