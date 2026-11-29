import 'package:flutter/services.dart';

/// Tên kênh nền tảng khớp với `MainActivity.kt`.
const String shareChannelName = 'com.phishguardvn.phishguard_android/share';

/// Nội dung văn bản Android chuyển tới qua ACTION_SEND.
///
/// [sequence] tăng dần theo từng intent (do phía Kotlin cấp) để Dart bỏ qua
/// nội dung đã xử lý.
class SharedTextPayload {
  const SharedTextPayload({required this.sequence, required this.text});

  final int sequence;
  final String text;
}

/// Nguồn nội dung chia sẻ. Có thể thay bằng bản giả trong test.
abstract interface class ShareSource {
  /// Lấy và xóa nội dung đang chờ; `null` nếu không có. Mỗi nội dung chỉ được
  /// trả đúng một lần nên không bị mất khi app đang khởi tạo và không bị xử lý
  /// trùng.
  Future<SharedTextPayload?> takePending();

  /// Đăng ký nhận thông báo "có nội dung mới" (warm start). Trả về hàm hủy.
  void Function() listen(void Function() onAvailable);
}

class MethodChannelShareSource implements ShareSource {
  MethodChannelShareSource({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(shareChannelName);

  final MethodChannel _channel;

  @override
  Future<SharedTextPayload?> takePending() async {
    try {
      final result = await _channel
          .invokeMapMethod<String, Object?>('takePendingSharedText');
      if (result == null) {
        return null;
      }
      final sequence = result['sequence'];
      final text = result['text'];
      if (sequence is int && text is String) {
        return SharedTextPayload(sequence: sequence, text: text);
      }
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  void Function() listen(void Function() onAvailable) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sharedTextAvailable') {
        onAvailable();
      }
      return null;
    });
    return () => _channel.setMethodCallHandler(null);
  }
}
