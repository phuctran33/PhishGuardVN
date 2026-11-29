import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Khung khối Brand Detector (Issue #37, tuần 8).
///
/// Skeleton: chưa tính tín hiệu thương hiệu nào. Khi hoàn thiện (tuần 9), khối
/// này là kết quả riêng, tách hoàn toàn khỏi nhãn phishing/benign của Student
/// hoặc Teacher.
class BrandPanel extends StatelessWidget {
  const BrandPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return PgPanel(
      key: const Key('brand_panel'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              PgIconTile(icon: Icons.verified_user_outlined, size: 36),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Brand Detector · quy tắc',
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
            'Đang phát triển (tuần 9). Bản hiện tại chưa tính tín hiệu '
            'thương hiệu nào.',
            style: TextStyle(color: PgColors.ink, fontSize: 14, height: 1.5),
          ),
          const SizedBox(height: 6),
          const Text(
            'Khi hoàn thiện, khối này sẽ hiển thị bằng chứng theo quy tắc và '
            'luôn tách biệt với nhãn của Student hoặc Teacher.',
            style: TextStyle(color: PgColors.muted, fontSize: 13, height: 1.5),
          ),
        ],
      ),
    );
  }
}
