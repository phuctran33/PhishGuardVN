import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phishguard_android/src/share_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(shareChannelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('takePending trả nội dung và số thứ tự do phía Kotlin cấp', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'takePendingSharedText');
      return <String, Object?>{
        'sequence': 3,
        'text': 'Xem https://example.com/',
      };
    });

    final payload = await MethodChannelShareSource().takePending();

    expect(payload, isNotNull);
    expect(payload!.sequence, 3);
    expect(payload.text, 'Xem https://example.com/');
  });

  test('không có nội dung chờ: trả null', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);

    expect(await MethodChannelShareSource().takePending(), isNull);
  });

  test('dữ liệu sai kiểu: trả null, không ném lỗi', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      return <String, Object?>{'sequence': 'ba', 'text': 42};
    });

    expect(await MethodChannelShareSource().takePending(), isNull);
  });

  test('lỗi nền tảng: trả null, không ném lỗi', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'loi', message: 'thử nghiệm');
    });

    expect(await MethodChannelShareSource().takePending(), isNull);
  });

  test('chưa có phía native (MissingPluginException): trả null', () async {
    messenger.setMockMethodCallHandler(channel, null);

    expect(await MethodChannelShareSource().takePending(), isNull);
  });

  test('listen: thông báo sharedTextAvailable gọi callback, hủy thì ngừng',
      () async {
    final source = MethodChannelShareSource();
    var notified = 0;
    final cancel = source.listen(() => notified++);

    Future<void> sendFromNative(String method) async {
      await messenger.handlePlatformMessage(
        shareChannelName,
        const StandardMethodCodec().encodeMethodCall(MethodCall(method)),
        (_) {},
      );
    }

    await sendFromNative('sharedTextAvailable');
    expect(notified, 1);

    await sendFromNative('phuongThucLa');
    expect(notified, 1);

    cancel();
    await sendFromNative('sharedTextAvailable');
    expect(notified, 1);
  });
}
