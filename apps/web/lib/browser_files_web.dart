import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

bool saveBrowserFile(String name, String type, Uint8List bytes) {
  try {
    final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: type));
    final url = web.URL.createObjectURL(blob);
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = name;
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    Future<void>.delayed(
      const Duration(seconds: 2),
      () => web.URL.revokeObjectURL(url),
    );
    return true;
  } on Object {
    return false;
  }
}

void openDocumentation(String url) {
  web.window.open(url, '_blank', 'noopener,noreferrer');
}
