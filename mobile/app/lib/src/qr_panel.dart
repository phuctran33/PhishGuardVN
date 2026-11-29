import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Khung giao diện đọc QR từ ảnh (Issue #37, tuần 8).
///
/// Đây là skeleton: chỉ trình bày luồng chọn ảnh -> giải mã offline -> xem
/// trước URL -> xác nhận. Chưa chọn file, chưa giải mã, chưa gọi classifier;
/// chức năng được hoàn thiện ở tuần 9.
class QrPanel extends StatelessWidget {
  const QrPanel({super.key, required this.engineLabel});

  /// Tên engine đang chọn; QR sau khi xác nhận sẽ dùng engine này.
  final String engineLabel;

  @override
  Widget build(BuildContext context) {
    return PgPanel(
      key: const Key('qr_panel'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              PgIconTile(icon: Icons.qr_code_rounded, size: 36),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Đọc QR từ ảnh · đang phát triển (tuần 9)',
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
          const Text(
            'Chức năng này chưa hoạt động trong bản hiện tại.',
            style: TextStyle(color: PgColors.muted, fontSize: 13, height: 1.5),
          ),
          const SizedBox(height: 8),
          const _Step(
            index: 1,
            text: 'Chọn ảnh chứa mã QR (PNG, JPEG hoặc WebP; tối đa 8 MiB, '
                '4 megapixel; một mã mỗi ảnh).',
          ),
          const _Step(
            index: 2,
            text: 'Giải mã ngay trên máy; ảnh không được tải lên.',
          ),
          const _Step(
            index: 3,
            text: 'Xem trước URL đầy đủ. Chỉ nhận http hoặc https.',
          ),
          _Step(
            index: 4,
            text: 'Xác nhận, rồi phân tích bằng engine đang chọn: '
                '$engineLabel.',
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            key: const Key('qr_pick_button'),
            onPressed: null,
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
            icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
            label: const Text('Chọn ảnh QR (chưa khả dụng)'),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.index, required this.text});

  final int index;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: PgColors.benignSurface,
                border: Border.all(color: PgColors.tealBorder),
                shape: BoxShape.circle,
              ),
              child: Text(
                '$index',
                style: const TextStyle(
                  color: PgColors.teal,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  text,
                  style: const TextStyle(
                    color: PgColors.ink,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}
