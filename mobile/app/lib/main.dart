import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'src/app_theme.dart';
import 'src/bootstrap.dart';
import 'src/home_page.dart';
import 'src/parity_page.dart';
import 'src/share_channel.dart';

void main() => runApp(const PhishGuardApp());

class PhishGuardApp extends StatefulWidget {
  const PhishGuardApp({
    super.key,
    this.bootstrap = bootstrapApp,
    this.shareSource,
  });

  /// Có thể thay trong test để dựng các trạng thái khởi tạo khác nhau.
  final Future<AppRuntime> Function() bootstrap;

  /// Nguồn nội dung chia sẻ; mặc định là kênh nền tảng Android. Có thể thay
  /// trong test.
  final ShareSource? shareSource;

  @override
  State<PhishGuardApp> createState() => _PhishGuardAppState();
}

class _PhishGuardAppState extends State<PhishGuardApp> {
  static const _themeKey = 'theme';
  ThemeMode _mode = ThemeMode.system;
  bool _selected = false;

  @override
  void initState() {
    super.initState();
    _restoreTheme();
  }

  Future<void> _restoreTheme() async {
    try {
      final name = await SharedPreferencesAsync().getString(_themeKey);
      if (!mounted || _selected) return;
      setState(() => _mode = ThemeMode.values.firstWhere(
            (mode) => mode.name == name,
            orElse: () => ThemeMode.system,
          ));
    } catch (_) {
      // System theme works while local preferences are inaccessible.
    }
  }

  Future<void> _changeTheme(ThemeMode mode) async {
    setState(() {
      _selected = true;
      _mode = mode;
    });
    try {
      await SharedPreferencesAsync().setString(_themeKey, mode.name);
    } catch (_) {
      // The selection still applies to the current session.
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'PhishGuardVN',
        debugShowCheckedModeBanner: false,
        theme: buildPhishGuardTheme(),
        darkTheme: buildPhishGuardTheme(Brightness.dark),
        themeMode: _mode,
        home: _Boot(
          bootstrap: widget.bootstrap,
          shareSource: widget.shareSource,
          themeMode: _mode,
          onThemeChanged: _changeTheme,
        ),
      );
}

/// Nạp extractor E2, Student và Teacher độc lập trước khi vào màn hình chính.
/// Chỉ khi cả hai engine đều không dùng được mới hiện màn hình lỗi; Student lỗi
/// nhưng Teacher nạp được (hoặc ngược lại) thì app vẫn khởi động và báo lỗi
/// rõ ràng của engine đó trên màn hình chính, không tự chuyển engine.
class _Boot extends StatefulWidget {
  const _Boot({
    required this.bootstrap,
    required this.themeMode,
    required this.onThemeChanged,
    this.shareSource,
  });

  final Future<AppRuntime> Function() bootstrap;
  final ShareSource? shareSource;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;

  @override
  State<_Boot> createState() => _BootState();
}

class _BootState extends State<_Boot> {
  late Future<AppRuntime> _future;
  late final ShareSource _share =
      widget.shareSource ?? MethodChannelShareSource();

  @override
  void initState() {
    super.initState();
    _future = widget.bootstrap();
  }

  void _retry() {
    final future = widget.bootstrap();

    setState(() {
      _future = future;
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AppRuntime>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Scaffold(
                body: Center(child: CircularProgressIndicator()));
          }
          if (snap.hasError) {
            return _BootError(error: snap.error!, onRetry: _retry);
          }
          return HomePage(
            runtime: snap.data!,
            shareSource: _share,
            themeMode: widget.themeMode,
            onThemeChanged: widget.onThemeChanged,
          );
        },
      );
}

class _BootError extends StatelessWidget {
  const _BootError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final extractorInfo = error is BootstrapFailure
        ? (error as BootstrapFailure).extractorInfo
        : null;
    final colors = PgColors.of(context);
    return Scaffold(
      appBar: pgAppBar(
        context,
        title: Text(
          'Chưa sẵn sàng phân tích',
          style: TextStyle(
            color: colors.ink,
            fontSize: 19,
            fontWeight: FontWeight.w700,
            letterSpacing: -.3,
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            key: const Key('boot_error'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PgPanel(
                color: colors.dangerSurface,
                borderColor: colors.dangerBorder,
                radius: 14,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            Icons.error_outline_rounded,
                            color: colors.danger,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Không khởi tạo được engine nào (Student MLP, Teacher v2). Ứng dụng sẽ không đưa ra kết quả phân loại.',
                            style: TextStyle(
                              color: colors.ink,
                              fontSize: 14,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SelectableText(
                      describeBootError(error),
                      style: TextStyle(
                        color: colors.muted,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const Key('retry_button'),
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Thử lại'),
              ),
              if (extractorInfo != null) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: const Key('open_parity_button'),
                  onPressed: () =>
                      Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) =>
                        ParityPage(extractor: extractorInfo.extractor),
                  )),
                  icon: const Icon(Icons.fact_check_outlined),
                  label:
                      const Text('Mở kiểm tra parity E2 (không phải dự đoán)'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
