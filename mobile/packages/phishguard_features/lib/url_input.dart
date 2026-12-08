/// URL admission for the product. The model parser handles frozen feature extraction.
library;

import 'src/ip.dart';
import 'src/punycode.dart';
import 'src/url_input_idna.dart'
    if (dart.library.js_interop) 'src/url_input_idna_web.dart';

const maxUrlCodePoints = 4096;

enum UrlInputError {
  empty,
  tooLong,
  invalidCharacters,
  unsupportedScheme,
  invalidAuthority,
  invalidHostOrPort,
  invalidPort,
}

typedef UrlInput = ({String? hostname, UrlInputError? error});

final _scheme = RegExp(r'^[a-z][a-z0-9+.-]*://', caseSensitive: false);
final _unsafeCharacters = RegExp(
  r'[\\\u0000-\u0020\u007f-\u009f\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\p{Cf}\p{Cs}]',
  unicode: true,
);
final _separator = RegExp(r'[/#?]');
final _authority =
    RegExp(r'^(\[[0-9a-fA-F:.]+\]|[^:\[\]]+)(?::([0-9]{1,5}))?$');
final _ambiguousHostCharacters = RegExp(
  r'[\u034f\u180b-\u180f\u3002\ufe00-\ufe0f\uff0e\uff61\u{e0100}-\u{e01ef}]',
  unicode: true,
);
final _dnsLabel = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
final _numericEnd = RegExp(r'^(?:[0-9]+|0x[0-9a-f]*)$');

UrlInput checkUrlInput(String raw, {bool requireScheme = false}) {
  if (raw.isEmpty) return (hostname: null, error: UrlInputError.empty);
  if (raw.length > maxUrlCodePoints && raw.runes.length > maxUrlCodePoints) {
    return (hostname: null, error: UrlInputError.tooLong);
  }
  if (_unsafeCharacters.hasMatch(raw)) {
    return (hostname: null, error: UrlInputError.invalidCharacters);
  }

  final scheme = _scheme.firstMatch(raw);
  final protocol = scheme?.group(0)?.toLowerCase();
  if (protocol != 'http://' &&
      protocol != 'https://' &&
      (protocol != null || requireScheme)) {
    return (hostname: null, error: UrlInputError.unsupportedScheme);
  }
  final prefix = scheme?.end ?? (raw.startsWith('//') ? 2 : 0);
  final end = raw.indexOf(_separator, prefix);
  final authority = raw.substring(prefix, end < 0 ? raw.length : end);
  if (authority.isEmpty || authority.contains('@') || authority.contains('%')) {
    return (hostname: null, error: UrlInputError.invalidAuthority);
  }

  const invalidHost = (hostname: null, error: UrlInputError.invalidHostOrPort);
  final match = _authority.firstMatch(authority);
  final port = match?.group(2);
  if (match == null) return invalidHost;
  if (port != null && int.parse(port) > 65535) {
    return (hostname: null, error: UrlInputError.invalidPort);
  }
  final host = match.group(1)!;
  if (host.startsWith('[')) {
    final ip = parseIp(host.substring(1, host.length - 1));
    return ip != null && ip.contains(':')
        ? (hostname: ip, error: null)
        : invalidHost;
  }
  if (_ambiguousHostCharacters.hasMatch(host)) return invalidHost;
  final ascii = canonicalDnsHost(host);
  if (ascii == null || ascii.length > 253) return invalidHost;
  final labels = ascii.split('.');
  if (!labels.every(_validDnsLabel) ||
      labels.length != '.'.allMatches(host).length + 1) {
    return invalidHost;
  }
  if (_numericEnd.hasMatch(labels.last)) {
    if (ascii != host) return invalidHost;
    final ip = parseIp(ascii);
    return ip == null ? invalidHost : (hostname: ip, error: null);
  }
  return labels.length >= 2 ? (hostname: ascii, error: null) : invalidHost;
}

bool _validDnsLabel(String label) {
  if (!_dnsLabel.hasMatch(label)) return false;
  if (!label.startsWith('xn--')) return true;
  final unicode = punycodeDecode(label.substring(4));
  return unicode != null &&
      unicode.runes.any((rune) => rune >= 128) &&
      canonicalDnsHost(unicode) == label;
}

String describeUrlInputError(UrlInputError error) => switch (error) {
      UrlInputError.empty => 'Vui lòng nhập một URL.',
      UrlInputError.tooLong => 'URL tối đa 4096 ký tự.',
      UrlInputError.invalidCharacters =>
        'URL chứa khoảng trắng, ký tự điều khiển hoặc dấu gạch chéo ngược.',
      UrlInputError.unsupportedScheme => 'Chỉ hỗ trợ URL HTTP hoặc HTTPS.',
      UrlInputError.invalidAuthority =>
        'URL cần hostname rõ ràng, không chứa userinfo hoặc mã hóa trong hostname.',
      UrlInputError.invalidPort => 'Cổng (port) không hợp lệ.',
      UrlInputError.invalidHostOrPort =>
        'Kiểm tra tên miền, địa chỉ IP và cổng của URL.',
    };
