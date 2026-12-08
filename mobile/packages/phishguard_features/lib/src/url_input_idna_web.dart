// @dart=3.3

import 'dart:js_interop';

@JS('URL')
extension type _BrowserUrl._(JSObject _) implements JSObject {
  external factory _BrowserUrl(String input);
  external String get hostname;
}

/// Ask the browser which hostname it would use. This operation never navigates.
String? canonicalDnsHost(String host) {
  try {
    return _BrowserUrl('http://$host').hostname;
  } on Object {
    return null;
  }
}
