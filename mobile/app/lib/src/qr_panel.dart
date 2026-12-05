import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'qr_decoder.dart';
import 'qr_payload.dart';
import 'qr_picker.dart';

enum _QrPhase { idle, reading, failed, preview }

/// Đọc QR từ ảnh (W9). Luồng: chọn ảnh -> đọc cục bộ -> xem lại nội dung -> xác nhận.
///
/// Không bao giờ tự phân tích khi vừa giải mã: chỉ khi người dùng bấm xác nhận thì
/// [onConfirmUrl] mới được gọi với URL http(s). Nội dung không phải URL chỉ được hiển thị.
class QrPanel extends StatefulWidget {
  const QrPanel({
    super.key,
    required this.engineLabel,
    required this.canAnalyze,
    required this.onConfirmUrl,
    this.picker = const FileSelectorQrImagePicker(),
    this.decode = decodeQrInIsolate,
  });

  /// Tên engine đang chọn; URL được xác nhận sẽ dùng engine này.
  final String engineLabel;

  /// `false` khi engine đang chọn không khả dụng: không cho xác nhận phân tích.
  final bool canAnalyze;

  /// Gọi khi người dùng xác nhận một URL từ QR.
  final void Function(String url) onConfirmUrl;

  final QrImagePicker picker;
  final QrDecode decode;

  @override
  State<QrPanel> createState() => _QrPanelState();
}

class _QrPanelState extends State<QrPanel> {
  _QrPhase _phase = _QrPhase.idle;
  QrFailureCode? _failure;
  QrPayload? _payload;
  int _token = 0;

  Future<void> _pick() async {
    if (_phase == _QrPhase.reading) return;
    final token = ++_token;
    setState(() {
      _phase = _QrPhase.reading;
      _failure = null;
      _payload = null;
    });
    try {
      final bytes = await widget.picker.pick();
      if (!mounted || token != _token) return;
      if (bytes == null) {
        setState(() => _phase = _QrPhase.idle);
        return;
      }
      final result = await widget.decode(bytes);
      if (!mounted || token != _token) return;
      final text = result.text;
      if (text != null) {
        setState(() {
          _payload = classifyQrPayload(text);
          _phase = _QrPhase.preview;
        });
      } else {
        setState(() {
          _failure = result.failure ?? QrFailureCode.unreadableImage;
          _phase = _QrPhase.failed;
        });
      }
    } on QrFailure catch (e) {
      if (!mounted || token != _token) return;
      setState(() {
        _failure = e.code;
        _phase = _QrPhase.failed;
      });
    } on Object {
      if (!mounted || token != _token) return;
      setState(() {
        _failure = QrFailureCode.pickerFailed;
        _phase = _QrPhase.failed;
      });
    }
  }

  void _reset() {
    _token++;
    setState(() {
      _phase = _QrPhase.idle;
      _failure = null;
      _payload = null;
    });
  }

  void _confirm(String url) {
    _reset();
    widget.onConfirmUrl(url);
  }

  @override
  Widget build(BuildContext context) {
    final reading = _phase == _QrPhase.reading;
    return PgPanel(
      key: const Key('qr_panel'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              PgIconTile(icon: Icons.qr_code_rounded, size: 36),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Đọc QR từ ảnh',
                  style: TextStyle(
                    color: PgColors.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            key: const Key('qr_pick_button'),
            onPressed: reading ? null : _pick,
            style: FilledButton.styleFrom(
              backgroundColor: PgColors.benignSurface,
              foregroundColor: PgColors.teal,
              disabledBackgroundColor: PgColors.benignSurface,
              disabledForegroundColor: PgColors.muted,
              minimumSize: const Size(48, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              textStyle:
                  const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            icon: const Icon(Icons.image_search_rounded, size: 20),
            label: Text(reading ? 'Đang đọc ảnh QR…' : 'Chọn ảnh QR'),
          ),
          const SizedBox(height: 8),
          const Text(
            'PNG, JPEG hoặc WebP · tối đa 8 MiB, 4 megapixel · một mã QR mỗi ảnh. '
            'Ảnh được đọc ngay trên máy, không tải lên.',
            style: TextStyle(color: PgColors.muted, fontSize: 12, height: 1.5),
          ),
          const SizedBox(height: 4),
          Text(
            'Sau khi bạn xác nhận, ứng dụng phân tích bằng engine đang chọn: '
            '${widget.engineLabel}.',
            style: const TextStyle(color: PgColors.muted, fontSize: 12, height: 1.5),
          ),
          if (reading) _reading(),
          if (_phase == _QrPhase.failed) _failureBox(),
          if (_phase == _QrPhase.preview) _previewBox(),
        ],
      ),
    );
  }

  Widget _reading() => const Padding(
        key: Key('qr_loading'),
        padding: EdgeInsets.only(top: 14),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: PgColors.teal),
            ),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Đang đọc ảnh QR… Ảnh chỉ được xử lý trên máy.',
                style: TextStyle(color: PgColors.ink, fontSize: 13, height: 1.4),
              ),
            ),
          ],
        ),
      );

  Widget _failureBox() => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: PgPanel(
          key: const Key('qr_error'),
          color: PgColors.dangerSurface,
          borderColor: PgColors.dangerBorder,
          radius: 14,
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(Icons.error_outline_rounded, color: PgColors.danger, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  describeQrFailure(_failure ?? QrFailureCode.unreadableImage),
                  style: const TextStyle(color: PgColors.ink, fontSize: 13, height: 1.45),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _previewBox() {
    final payload = _payload;
    if (payload is QrUrlPayload) return _urlPreview(payload);
    if (payload is QrTextPayload) return _textPreview(payload);
    return const SizedBox.shrink();
  }

  Widget _urlPreview(QrUrlPayload payload) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: PgPanel(
          key: const Key('qr_preview'),
          color: PgColors.benignSurface,
          borderColor: PgColors.tealBorder,
          radius: 14,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'URL đọc từ QR — chưa gửi phân tích',
                style: TextStyle(
                  color: PgColors.teal,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 8),
              SelectableText(
                payload.url,
                key: const Key('qr_payload_text'),
                style: const TextStyle(color: PgColors.ink, fontSize: 14, height: 1.45),
              ),
              if (payload.trimmed) ...[
                const SizedBox(height: 6),
                const Text(
                  'Đã bỏ khoảng trắng ở hai đầu nội dung QR.',
                  style: TextStyle(color: PgColors.warning, fontSize: 12, height: 1.4),
                ),
              ],
              if (!widget.canAnalyze) ...[
                const SizedBox(height: 6),
                const Text(
                  'Engine đang chọn không khả dụng nên chưa thể phân tích. Hãy chọn engine khác.',
                  style: TextStyle(color: PgColors.warning, fontSize: 12, height: 1.4),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('qr_confirm_button'),
                onPressed: widget.canAnalyze ? () => _confirm(payload.url) : null,
                style: pgPrimaryButtonStyle(),
                child: const Text('Xác nhận và phân tích', textAlign: TextAlign.center),
              ),
              const SizedBox(height: 4),
              TextButton(
                key: const Key('qr_cancel_button'),
                onPressed: _reset,
                child: const Text('Hủy'),
              ),
            ],
          ),
        ),
      );

  Widget _textPreview(QrTextPayload payload) {
    final shown = payload.raw.runes.length > _maxShownRunes
        ? '${String.fromCharCodes(payload.raw.runes.take(_maxShownRunes))}…'
        : payload.raw;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: PgPanel(
        key: const Key('qr_text_preview'),
        color: PgColors.dangerSurface,
        borderColor: PgColors.dangerBorder,
        radius: 14,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Nội dung đọc từ QR không phải URL http(s)',
              style: TextStyle(
                color: PgColors.danger,
                fontWeight: FontWeight.w700,
                fontSize: 14,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 8),
            SelectableText(
              shown.isEmpty ? '(không có nội dung)' : shown,
              key: const Key('qr_payload_text'),
              style: const TextStyle(color: PgColors.ink, fontSize: 14, height: 1.45),
            ),
            const SizedBox(height: 8),
            Text(
              key: const Key('qr_not_url_notice'),
              _describeTextReason(payload.reason),
              style: const TextStyle(color: PgColors.ink, fontSize: 13, height: 1.45),
            ),
            const SizedBox(height: 4),
            TextButton(
              key: const Key('qr_cancel_button'),
              onPressed: _reset,
              child: const Text('Đóng'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Văn bản QR dài hơn mức này chỉ hiển thị phần đầu (không ảnh hưởng nội dung thật).
const int _maxShownRunes = 600;

String _describeTextReason(QrTextReason reason) {
  const base = 'Không thể phân tích nội dung này như URL. Ứng dụng không tự thêm scheme.';
  switch (reason) {
    case QrTextReason.empty:
      return 'Mã QR không có nội dung. $base';
    case QrTextReason.notHttp:
      return 'Chỉ hỗ trợ URL bắt đầu bằng http:// hoặc https://. $base';
    case QrTextReason.bareDomain:
      return 'Nội dung giống tên miền nhưng không có http:// hoặc https://. $base';
    case QrTextReason.malformedUrl:
      return 'URL sai định dạng (không có tên máy chủ). $base';
    case QrTextReason.whitespace:
      return 'Nội dung chứa khoảng trắng hoặc ký tự điều khiển nên không phải một URL. $base';
    case QrTextReason.tooLong:
      return 'URL dài hơn 4096 ký tự. $base';
  }
}
