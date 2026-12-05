import 'package:flutter/material.dart';

import 'src/app_theme.dart';
import 'src/bootstrap.dart';
import 'src/home_page.dart';
import 'src/parity_page.dart';
import 'src/share_channel.dart';

void main() => runApp(const PhishGuardApp());

class PhishGuardApp extends StatelessWidget {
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
  Widget build(BuildContext context) => MaterialApp(
        title: 'PhishGuard VN',
        debugShowCheckedModeBanner: false,
        theme: buildPhishGuardTheme(),
        home: _Boot(bootstrap: bootstrap, shareSource: shareSource),
      );
}

/// Nạp extractor E2, Student và Teacher độc lập trước khi vào màn hình chính.
/// Chỉ khi cả hai engine đều không dùng được mới hiện màn hình lỗi; Student lỗi
/// nhưng Teacher nạp được (hoặc ngược lại) thì app vẫn khởi động và báo lỗi
/// rõ ràng của engine đó trên màn hình chính, không tự chuyển engine.
class _Boot extends StatefulWidget {
  const _Boot({required this.bootstrap, this.shareSource});

  final Future<AppRuntime> Function() bootstrap;
  final ShareSource? shareSource;

  @override
  State<_Boot> createState() => _BootState();
}

class _BootState extends State<_Boot> {
  late Future<AppRuntime> _future;
  late final ShareSource _share = widget.shareSource ?? MethodChannelShareSource();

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
          return HomePage(runtime: snap.data!, shareSource: _share);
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
    return DecoratedBox(
      decoration: pgBackdrop,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: pgAppBar(
          title: const Text(
            'Chưa sẵn sàng phân tích',
            style: TextStyle(
              color: PgColors.ink,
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
                  color: PgColors.dangerSurface,
                  borderColor: PgColors.dangerBorder,
                  radius: 14,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: EdgeInsets.only(top: 1),
                            child: Icon(
                              Icons.error_outline_rounded,
                              color: PgColors.danger,
                              size: 22,
                            ),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Không khởi tạo được engine nào (Student MLP, Teacher v2). Ứng dụng sẽ không đưa ra kết quả phân loại.',
                              style: TextStyle(
                                color: PgColors.ink,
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
                        style: const TextStyle(
                          color: PgColors.muted,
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
                  style: pgPrimaryButtonStyle(),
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
                    style: pgSecondaryButtonStyle(),
                    icon: const Icon(Icons.fact_check_outlined),
                    label:
                        const Text('Mở kiểm tra parity E2 (không phải dự đoán)'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
