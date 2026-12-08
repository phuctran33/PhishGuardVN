import 'package:phishguard_features/url_input.dart';

const messageLimit = 8000;
const maxCaptureUrls = 12;

class CapturedUrl {
  const CapturedUrl(this.url, this.host, this.start);

  final String url;
  final String host;
  final int start;
  int get end => start + url.length;
}

final _urls = RegExp(
  r'''https?://[^\s<>"'“”‘’]+|(?:[\p{L}\p{N}-]{1,63}\.)+[\p{L}][\p{L}\p{N}-]{1,62}(?::[0-9]+)?(?:[/?#][^\s<>"'“”‘’]*)?''',
  caseSensitive: false,
  unicode: true,
);
final _prefix = RegExp(r'[\p{L}\p{N}.@_/\\%\-=?#]', unicode: true);
final _otherScheme = RegExp(
  r'\b(?:about|blob|data|file|ftp|javascript|mailto|sms|tel|wss?):$',
  caseSensitive: false,
);
final _suffix = RegExp(r'[.,;!]+$');
final _afterWrapper = RegExp(r'^[.,;!]*$');
/// The DNS hostname shown before confirming the unmodified URL.
String? captureHost(String url) => checkUrlInput(url).hostname;

List<CapturedUrl> captureUrls(String text) {
  final input = text.length > messageLimit
      ? text.substring(0, messageLimit)
      : text;
  final hits = <CapturedUrl>[];
  for (final match in _urls.allMatches(input)) {
    if (text.length > input.length && match.end == input.length) break;
    if (match.start > 0 && _prefix.hasMatch(input[match.start - 1])) continue;
    if (match.start > 0 &&
        input[match.start - 1] == ':' &&
        _otherScheme.hasMatch(input.substring(0, match.start))) {
      continue;
    }
    var value = match.group(0)!;
    if (match.start > 0) {
      final opening = input[match.start - 1];
      final closing = const {'(': ')', '[': ']', '{': '}'}[opening];
      final wrapperEnd = closing == null ? -1 : value.lastIndexOf(closing);
      if (closing != null &&
          wrapperEnd >= 0 &&
          _afterWrapper.hasMatch(value.substring(wrapperEnd + 1))) {
        final inside = value.substring(0, wrapperEnd);
        if (closing.allMatches(inside).length >=
            opening.allMatches(inside).length) {
          value = inside;
        }
      }
    }
    final authority = value.contains('://')
        ? value.split('://').skip(1).join('://')
        : value;
    if (!authority.contains(RegExp(r'[/#?]')) && value != text) {
      value = value.replaceFirst(_suffix, '');
    }
    if (match.end < input.length && input[match.end] == '@') continue;
    if (match.end + 1 < input.length &&
        input[match.end] == ':' &&
        !RegExp(r'\s').hasMatch(input[match.end + 1])) {
      continue;
    }
    final host = captureHost(value);
    if (host != null) hits.add(CapturedUrl(value, host, match.start));
    if (hits.length >= maxCaptureUrls) break;
  }
  return hits;
}

enum HostComparison { same, different, reviewIdna }

HostComparison compareCaptureHosts(String left, String right) {
  if (left == right) return HostComparison.same;
  // Both sides normally come from captureHost. Preserve the review state
  // if a comparison is ever supplied with an unvalidated hostname.
  final a = captureHost(left.contains(':') ? '[$left]' : left);
  final b = captureHost(right.contains(':') ? '[$right]' : right);
  if (a == null || b == null) return HostComparison.reviewIdna;
  return a == b ? HostComparison.same : HostComparison.different;
}
