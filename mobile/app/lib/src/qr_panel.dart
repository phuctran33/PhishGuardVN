import 'dart:typed_data';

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
    this.camera = const CameraQrImagePicker(),
    this.decode = decodeQrInIsolate,
  });

  /// Tên engine đang chọn; URL được xác nhận sẽ dùng engine này.
  final String engineLabel;

  /// `false` khi engine đang chọn không khả dụng: không cho xác nhận phân tích.
  final bool canAnalyze;

  /// Gọi khi người dùng xác nhận một URL từ QR.
  final void Function(String url) onConfirmUrl;

  final QrImagePicker picker;
  final CameraQrImagePicker camera;
  final QrDecode decode;

  @override
  State<QrPanel> createState() => _QrPanelState();
}

class _QrPanelState extends State<QrPanel> {
  _QrPhase _phase = _QrPhase.idle;
  QrFailureCode? _failure;
  QrPayload? _payload;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _restorePhoto();
  }

  Future<void> _restorePhoto() async {
    final photo = await widget.camera.recover();
    if (mounted && photo != null && _token == 0) {
      await _read(() async => photo);
    }
  }

  Future<void> _read(Future<Uint8List?> Function() pick) async {
    if (_phase == _QrPhase.reading) return;
    final token = ++_token;
    setState(() {
      _phase = _QrPhase.reading;
      _failure = null;
      _payload = null;
    });
    try {
      final bytes = await pick();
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
          Row(
            children: [
              const PgIconTile(icon: Icons.qr_code_rounded, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Quét mã QR',
                  style: TextStyle(
                    color: PgColors.of(context).ink,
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
            onPressed: reading ? null : () => _read(widget.picker.pick),
            icon: const Icon(Icons.image_search_rounded, size: 20),
            label: Text(reading ? 'Đang đọc ảnh QR…' : 'Chọn ảnh QR'),
          ),
          OutlinedButton.icon(
            key: const Key('qr_camera_button'),
            onPressed: reading ? null : () => _read(widget.camera.pick),
            icon: const Icon(Icons.photo_camera_outlined, size: 20),
            label: const Text('Chụp ảnh QR'),
          ),
          const SizedBox(height: 8),
          Text(
            'Ảnh PNG, JPEG hoặc WebP tối đa 8 MiB, 4 megapixel. Ảnh được đọc tại chỗ.',
            style: TextStyle(
                color: PgColors.of(context).muted, fontSize: 12, height: 1.5),
          ),
          const SizedBox(height: 4),
          Text(
            'Mô hình phân tích sau khi bạn xác nhận · ${widget.engineLabel}',
            style: TextStyle(
                color: PgColors.of(context).muted, fontSize: 12, height: 1.5),
          ),
          if (reading) _reading(),
          if (_phase == _QrPhase.failed) _failureBox(),
          if (_phase == _QrPhase.preview) _previewBox(),
        ],
      ),
    );
  }

  Widget _reading() => Padding(
        key: const Key('qr_loading'),
        padding: const EdgeInsets.only(top: 14),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: PgColors.of(context).teal),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Đang đọc ảnh QR… Ảnh chỉ được xử lý trên máy.',
                style: TextStyle(
                    color: PgColors.of(context).ink, fontSize: 13, height: 1.4),
              ),
            ),
          ],
        ),
      );

  Widget _failureBox() => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: PgPanel(
          key: const Key('qr_error'),
          color: PgColors.of(context).dangerSurface,
          borderColor: PgColors.of(context).dangerBorder,
          radius: 14,
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(Icons.error_outline_rounded,
                    color: PgColors.of(context).danger, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  describeQrFailure(_failure ?? QrFailureCode.unreadableImage),
                  style: TextStyle(
                      color: PgColors.of(context).ink,
                      fontSize: 13,
                      height: 1.45),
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
          color: PgColors.of(context).benignSurface,
          borderColor: PgColors.of(context).tealBorder,
          radius: 14,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'URL đọc từ QR — chưa gửi phân tích',
                style: TextStyle(
                  color: PgColors.of(context).teal,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 8),
              SelectableText(
                payload.url,
                key: const Key('qr_payload_text'),
                style: TextStyle(
                    color: PgColors.of(context).ink,
                    fontSize: 14,
                    height: 1.45),
              ),
              if (!widget.canAnalyze) ...[
                const SizedBox(height: 6),
                Text(
                  'Engine đang chọn không khả dụng nên chưa thể phân tích. Hãy chọn engine khác.',
                  style: TextStyle(
                      color: PgColors.of(context).warning,
                      fontSize: 12,
                      height: 1.4),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('qr_confirm_button'),
                onPressed:
                    widget.canAnalyze ? () => _confirm(payload.url) : null,
                child: const Text('Xác nhận và phân tích',
                    textAlign: TextAlign.center),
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
        color: PgColors.of(context).dangerSurface,
        borderColor: PgColors.of(context).dangerBorder,
        radius: 14,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Nội dung đọc từ QR không phải URL http(s)',
              style: TextStyle(
                color: PgColors.of(context).danger,
                fontWeight: FontWeight.w700,
                fontSize: 14,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 8),
            SelectableText(
              shown.isEmpty ? '(không có nội dung)' : shown,
              key: const Key('qr_payload_text'),
              style: TextStyle(
                  color: PgColors.of(context).ink, fontSize: 14, height: 1.45),
            ),
            const SizedBox(height: 8),
            Text(
              key: const Key('qr_not_url_notice'),
              _describeTextReason(payload.reason),
              style: TextStyle(
                  color: PgColors.of(context).ink, fontSize: 13, height: 1.45),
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
  const base =
      'Không thể phân tích nội dung này như URL. Ứng dụng không tự thêm scheme.';
  switch (reason) {
    case QrTextReason.empty:
      return 'Mã QR không có nội dung. $base';
    case QrTextReason.notHttp:
      return 'Chỉ hỗ trợ URL bắt đầu bằng http:// hoặc https://. $base';
    case QrTextReason.bareDomain:
      return 'Nội dung giống tên miền nhưng không có http:// hoặc https://. $base';
    case QrTextReason.malformedUrl:
      return 'Kiểm tra hostname và cổng của URL. $base';
    case QrTextReason.whitespace:
      return 'Nội dung chứa khoảng trắng, ký tự điều khiển hoặc dấu gạch chéo ngược nên không phải một URL. $base';
    case QrTextReason.tooLong:
      return 'URL dài hơn 4096 ký tự. $base';
  }
}
