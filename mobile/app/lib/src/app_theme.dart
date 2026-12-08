import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phishguard_ui/guard_theme.dart';

/// Map the mobile cards to the same semantic colors as the Web workspace.
class PgColors {
  const PgColors(this.palette);

  static PgColors of(BuildContext context) =>
      PgColors(GuardPalette.of(context));

  final GuardPalette palette;
  Color get navy => palette.canvas;
  Color get surface => palette.surface;
  Color get ink => palette.ink;
  Color get teal => palette.primary;
  Color get onTeal => palette.onPrimary;
  Color get muted => palette.muted;
  Color get line => palette.line;
  Color get danger => palette.danger;
  Color get dangerSurface => palette.dangerSurface;
  Color get benignSurface => palette.signalSurface;
  Color get warning => palette.warning;
  Color get warningSurface => palette.warningSurface;
  Color get info => palette.info;
  Color get infoSurface => palette.infoSurface;
  Color get dangerBorder => danger.withValues(alpha: .5);
  Color get tealBorder => teal.withValues(alpha: .36);
  Color get tealBorderSoft => teal.withValues(alpha: .25);
  Color get dangerTile => danger.withValues(alpha: .13);
  Color get tealTile => teal.withValues(alpha: .13);
}

ThemeData buildPhishGuardTheme([Brightness brightness = Brightness.light]) =>
    (brightness == Brightness.light ? GuardPalette.light : GuardPalette.dark)
        .buildTheme()
        .copyWith(materialTapTargetSize: MaterialTapTargetSize.padded);

InputDecoration pgInputDecoration({
  required String labelText,
  String? hintText,
}) =>
    InputDecoration(labelText: labelText, hintText: hintText);

AppBar pgAppBar(
  BuildContext context, {
  required Widget title,
  List<Widget>? actions,
}) {
  final colors = PgColors.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  return AppBar(
    title: title,
    actions: actions,
    backgroundColor: colors.navy,
    surfaceTintColor: Colors.transparent,
    foregroundColor: colors.ink,
    elevation: 0,
    scrolledUnderElevation: 0,
    centerTitle: false,
    titleSpacing: 16,
    toolbarHeight: 60,
    systemOverlayStyle:
        dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    shape: Border(bottom: BorderSide(color: colors.line)),
  );
}

class PgBrandMark extends StatelessWidget {
  const PgBrandMark({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = PgColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: colors.teal,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(Icons.shield_outlined, color: colors.onTeal, size: 20),
        ),
        const SizedBox(width: 10),
        const Flexible(
          child: Text(
            'PhishGuardVN',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontFamily: guardHeadingFont,
                fontSize: 19,
                fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class PgPanel extends StatelessWidget {
  const PgPanel({
    super.key,
    required this.child,
    this.color,
    this.borderColor,
    this.radius = 16,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final Color? color, borderColor;
  final double radius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = PgColors.of(context);
    final shape = RoundedRectangleBorder(
      side: BorderSide(color: borderColor ?? colors.line),
      borderRadius: BorderRadius.circular(radius),
    );
    return Material(
      color: color ?? colors.surface,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

class PgIconTile extends StatelessWidget {
  const PgIconTile({
    super.key,
    required this.icon,
    this.color,
    this.background,
    this.borderColor,
    this.size = 40,
  });

  final IconData icon;
  final Color? color, background, borderColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = PgColors.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background ?? colors.benignSurface,
        border: Border.all(color: borderColor ?? colors.tealBorderSoft),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, color: color ?? colors.teal, size: size * .55),
    );
  }
}
