package com.phishguardvn.phishguard_android

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Nhận văn bản chia sẻ (ACTION_SEND, text/plain) và chuyển cho Dart.
 *
 * Thiết kế chống mất và chống xử lý trùng:
 * - Nội dung được giữ trong [SharedTextStore] (mức tiến trình) cho tới khi Dart
 *   gọi `takePendingSharedText`; lệnh này lấy rồi xóa, nên khởi động nguội hay
 *   bootstrap chậm đều không làm mất nội dung, và mỗi nội dung chỉ giao một lần.
 * - `onNewIntent` (khởi động ấm) chỉ gửi thông báo `sharedTextAvailable`; nếu
 *   Dart chưa lắng nghe thì thông báo bị bỏ qua và Dart sẽ tự lấy khi sẵn sàng.
 * - Intent mở lại từ Recents (LAUNCHED_FROM_HISTORY) hoặc activity được khôi phục
 *   (savedInstanceState != null) không được xử lý lại.
 * - Không ghi log nội dung chia sẻ.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        if (savedInstanceState == null) {
            captureSharedText(intent)
        }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        shareChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "takePendingSharedText" -> result.success(SharedTextStore.take())
                else -> result.notImplemented()
            }
        }
        channel = shareChannel
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (captureSharedText(intent)) {
            channel?.invokeMethod("sharedTextAvailable", null)
        }
    }

    private fun captureSharedText(intent: Intent?): Boolean {
        if (intent == null) return false
        if (intent.action != Intent.ACTION_SEND) return false
        val type = intent.type ?: return false
        if (!type.substringBefore(';').equals("text/plain", ignoreCase = true)) return false
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return false
        val shared = runCatching { intent.getCharSequenceExtra(Intent.EXTRA_TEXT) }.getOrNull()
            ?: return false
        if (shared.length > MAX_SHARED_TEXT_UNITS) return false
        val text = shared.toString()
        // Đánh dấu đã tiêu thụ để intent gốc không bị xử lý lại.
        intent.removeExtra(Intent.EXTRA_TEXT)
        SharedTextStore.put(text)
        return true
    }

    companion object {
        private const val MAX_SHARED_TEXT_UNITS = 32_768
        private const val CHANNEL = "com.phishguardvn.phishguard_android/share"
    }
}

/** Kho nội dung chia sẻ đang chờ Dart lấy. Chỉ giữ nội dung mới nhất. */
private object SharedTextStore {
    private var sequence = 0
    private var pendingSequence = 0
    private var pending: String? = null

    @Synchronized
    fun put(text: String) {
        sequence += 1
        pendingSequence = sequence
        pending = text
    }

    @Synchronized
    fun take(): Map<String, Any>? {
        val text = pending ?: return null
        val payload = mapOf<String, Any>("sequence" to pendingSequence, "text" to text)
        pending = null
        return payload
    }
}
