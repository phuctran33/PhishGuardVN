import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Ngôn ngữ thiết kế PhishGuardVN dùng chung với Web
/// (token lấy từ `apps/web/lib/main.dart`, design-system/phishguardvn/MASTER.md).
///
/// Tệp này CHỈ chứa trình bày: màu, kiểu chữ, kiểu nút/ô nhập và vài thành
/// phần giao diện dùng chung. Không có logic phân loại, URL, QR, engine hay
/// Share Intent ở đây.
///
/// Các widget trong ứng dụng dùng trực tiếp hằng số [PgColors] thay vì tra
/// `Theme.of(context)`, nên giao diện không đổi khi widget được dựng dưới một
/// `MaterialApp` mặc định (như trong test).
class PgColors {
  const PgColors._();

  static const Color navy = Color(0xFF081321);
  static const Color surface = Color(0xFF132536);
  static const Color glassTop = Color(0xFF192E40);
  static const Color glow = Color(0xFF132E40);
  static const Color ink = Color(0xFFEDF5FC);
  static const Color teal = Color(0xFF65DECF);
  static const Color muted = Color(0xFFADC0D0);
  static const Color line = Color(0xFF385266);
  static const Color controlBorder = Color(0xFF668598);
  static const Color danger = Color(0xFFFF9BA3);
  static const Color dangerSurface = Color(0xFF34232F);
  static const Color benignSurface = Color(0xFF133534);
  static const Color warning = Color(0xFFEBC283);

  // Biến thể có độ trong suốt (tính sẵn để dùng được trong ngữ cảnh const).
  static const Color surfaceSoft = Color(0x8C132536); // surface, alpha .55
  static const Color dangerBorder = Color(0x80FF9BA3); // danger, alpha .50
  static const Color tealBorder = Color(0x5965DECF); // teal, alpha .35
  static const Color tealBorderSoft = Color(0x4265DECF); // teal, alpha .26
  static const Color dangerTile = Color(0x1FFF9BA3); // danger, alpha .12
  static const Color tealTile = Color(0x1F65DECF); // teal, alpha .12
  static const Color disabledFill = Color(0x1FEDF5FC); // ink, alpha .12
  static const Color disabledText = Color(0x61EDF5FC); // ink, alpha .38
  static const Color shadow = Color(0x4502070D);
}

/// Nền gradient tròn giống Web, đặt phía sau Scaffold trong suốt.
const BoxDecoration pgBackdrop = BoxDecoration(
  gradient: RadialGradient(
    center: Alignment(-.76, -.5),
    radius: 1.2,
    colors: [PgColors.glow, PgColors.navy],
  ),
);

/// Theme dùng cho cả ứng dụng. Chỉ đặt các thành phần ổn định giữa các phiên
/// bản Flutter; phần còn lại được tạo kiểu trực tiếp trên từng widget.
ThemeData buildPhishGuardTheme() {
  const scheme = ColorScheme.dark(
    primary: PgColors.teal,
    onPrimary: PgColors.navy,
    secondary: PgColors.teal,
    onSecondary: PgColors.navy,
    primaryContainer: PgColors.benignSurface,
    onPrimaryContainer: PgColors.teal,
    secondaryContainer: PgColors.benignSurface,
    onSecondaryContainer: PgColors.teal,
    error: PgColors.danger,
    onError: PgColors.navy,
    errorContainer: PgColors.dangerSurface,
    onErrorContainer: PgColors.danger,
    surface: PgColors.surface,
    onSurface: PgColors.ink,
    onSurfaceVariant: PgColors.muted,
    outline: PgColors.controlBorder,
    outlineVariant: PgColors.line,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: PgColors.navy,
    filledButtonTheme: FilledButtonThemeData(style: pgPrimaryButtonStyle()),
    outlinedButtonTheme:
        OutlinedButtonThemeData(style: pgSecondaryButtonStyle()),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: PgColors.teal,
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: PgColors.muted),
    ),
    dividerTheme: const DividerThemeData(color: PgColors.line),
  );
}

/// Nút chính: nền teal, chữ navy, cao 54dp, bo 12 (giống nút "Kiểm tra URL" Web).
ButtonStyle pgPrimaryButtonStyle() => FilledButton.styleFrom(
      backgroundColor: PgColors.teal,
      foregroundColor: PgColors.navy,
      disabledBackgroundColor: PgColors.disabledFill,
      disabledForegroundColor: PgColors.disabledText,
      minimumSize: const Size(48, 54),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
    );

/// Nút phụ: viền xám xanh, chữ teal, bo 12.
ButtonStyle pgSecondaryButtonStyle() => OutlinedButton.styleFrom(
      foregroundColor: PgColors.teal,
      disabledForegroundColor: PgColors.disabledText,
      side: const BorderSide(color: PgColors.controlBorder),
      minimumSize: const Size(48, 50),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
    );

/// Ô nhập: nền navy, viền xám xanh, viền teal khi focus, nhãn luôn nổi như Web.
InputDecoration pgInputDecoration({
  required String labelText,
  String? hintText,
}) {
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    labelText: labelText,
    hintText: hintText,
    floatingLabelBehavior: FloatingLabelBehavior.always,
    labelStyle: const TextStyle(color: PgColors.muted),
    floatingLabelStyle: const TextStyle(color: PgColors.muted),
    hintStyle: const TextStyle(color: PgColors.muted),
    filled: true,
    fillColor: PgColors.navy,
    contentPadding: const EdgeInsets.all(18),
    border: border(PgColors.controlBorder),
    enabledBorder: border(PgColors.controlBorder),
    focusedBorder: border(PgColors.teal, 2),
  );
}

/// AppBar trong suốt, có đường kẻ dưới, dùng chung cho các màn hình.
AppBar pgAppBar({required Widget title, List<Widget>? actions}) => AppBar(
      title: title,
      actions: actions,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: PgColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 16,
      toolbarHeight: 60,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      actionsIconTheme: const IconThemeData(color: PgColors.muted),
      shape: const Border(bottom: BorderSide(color: PgColors.line)),
    );

/// Dấu hiệu thương hiệu: ô teal chứa khiên + chữ "PhishGuardVN" (VN màu teal).
class PgBrandMark extends StatelessWidget {
  const PgBrandMark({super.key});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: PgColors.teal,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.shield_outlined,
              color: PgColors.navy,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          const Flexible(
            child: Text.rich(
              TextSpan(
                text: 'PhishGuard',
                children: [
                  TextSpan(
                    text: 'VN',
                    style: TextStyle(color: PgColors.teal),
                  ),
                ],
              ),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: PgColors.ink,
                letterSpacing: -.45,
              ),
            ),
          ),
        ],
      );
}

/// Khối nội dung bo góc có viền, dùng cho thẻ nhập, kết quả, banner và các khung
/// phụ. Có sẵn một `Material` trong suốt để ListTile/ExpansionTile bên trong vẫn
/// có hiệu ứng chạm.
class PgPanel extends StatelessWidget {
  const PgPanel({
    super.key,
    required this.child,
    this.color = PgColors.surfaceSoft,
    this.gradient,
    this.borderColor = PgColors.line,
    this.radius = 18,
    this.padding = const EdgeInsets.all(16),
    this.shadow = false,
  });

  final Widget child;
  final Color color;
  final Gradient? gradient;
  final Color borderColor;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: gradient == null ? color : null,
        gradient: gradient,
        border: Border.all(color: borderColor),
        borderRadius: borderRadius,
        boxShadow: shadow
            ? const [
                BoxShadow(
                  color: PgColors.shadow,
                  blurRadius: 34,
                  offset: Offset(0, 16),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Material(
          type: MaterialType.transparency,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Ô icon vuông bo góc (giống ô icon ở thẻ "Quét đường dẫn" và thẻ kết quả).
class PgIconTile extends StatelessWidget {
  const PgIconTile({
    super.key,
    required this.icon,
    this.color = PgColors.teal,
    this.background = PgColors.benignSurface,
    this.borderColor = PgColors.tealBorderSoft,
    this.size = 40,
  });

  final IconData icon;
  final Color color;
  final Color background;
  final Color borderColor;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: background,
          border: Border.all(color: borderColor),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(icon, color: color, size: size * .55),
      );
}
