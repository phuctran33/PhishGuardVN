import 'package:web/web.dart' as web;

const _key = 'phishguard.theme';

String? readThemePreference() {
  try {
    return web.window.localStorage.getItem(_key);
  } catch (_) {
    return null;
  }
}

void writeThemePreference(String value) {
  try {
    web.window.localStorage.setItem(_key, value);
  } catch (_) {
    // Theme selection still applies in the current tab if storage is blocked.
  }
}
