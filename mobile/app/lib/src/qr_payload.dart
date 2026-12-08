import 'package:phishguard_features/url_input.dart';

/// QR exposes the payload as text until the reader confirms the exact URL.
sealed class QrPayload {
  const QrPayload(this.raw);
  final String raw;
}

final class QrUrlPayload extends QrPayload {
  const QrUrlPayload(super.raw);
  String get url => raw;
}

enum QrTextReason {
  empty,
  notHttp,
  bareDomain,
  malformedUrl,
  whitespace,
  tooLong
}

final class QrTextPayload extends QrPayload {
  const QrTextPayload(super.raw, {required this.reason});
  final QrTextReason reason;
}

QrPayload classifyQrPayload(String raw) {
  final reason = switch (checkUrlInput(raw, requireScheme: true).error) {
    null => null,
    UrlInputError.empty => QrTextReason.empty,
    UrlInputError.unsupportedScheme => checkUrlInput(raw).error == null
        ? QrTextReason.bareDomain
        : QrTextReason.notHttp,
    UrlInputError.invalidCharacters => QrTextReason.whitespace,
    UrlInputError.tooLong => QrTextReason.tooLong,
    UrlInputError.invalidAuthority ||
    UrlInputError.invalidHostOrPort ||
    UrlInputError.invalidPort =>
      QrTextReason.malformedUrl,
  };
  return reason == null
      ? QrUrlPayload(raw)
      : QrTextPayload(raw, reason: reason);
}
