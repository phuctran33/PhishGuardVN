import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Banner thông báo cho URL ứng viên (Share hiện tại, QR tuần 9).
///
/// Chỉ trình bày thông tin; không phân tích gì.
class CandidateBanner extends StatelessWidget {
  const CandidateBanner({
    super.key,
    required this.title,
    required this.message,
    this.isError = false,
    this.onDismiss,
  });

  final String title;
  final String message;
  final bool isError;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = PgColors.of(context);
    final accent = isError ? colors.danger : colors.teal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PgPanel(
        color: isError ? colors.dangerSurface : colors.benignSurface,
        borderColor: isError ? colors.dangerBorder : colors.tealBorder,
        radius: 14,
        padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                isError ? Icons.error_outline_rounded : Icons.input_rounded,
                color: accent,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  top: 2,
                  bottom: 2,
                  right: onDismiss == null ? 10 : 0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      message,
                      style: TextStyle(
                        color: colors.ink,
                        fontSize: 13,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (onDismiss != null)
              IconButton(
                key: const Key('candidate_banner_dismiss'),
                tooltip: 'Đóng thông báo',
                onPressed: onDismiss,
                icon: Icon(Icons.close_rounded, color: colors.muted),
              ),
          ],
        ),
      ),
    );
  }
}
