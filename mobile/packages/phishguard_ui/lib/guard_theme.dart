import 'package:flutter/material.dart';

const guardBodyFont = 'packages/phishguard_ui/GuardRoboto';
const guardHeadingFont = 'packages/phishguard_ui/BeVietnamPro';

@immutable
class GuardPalette {
  const GuardPalette({
    required this.brightness,
    required this.canvas,
    required this.surface,
    required this.panel,
    required this.line,
    required this.control,
    required this.ink,
    required this.muted,
    required this.primary,
    required this.onPrimary,
    required this.signal,
    required this.signalSurface,
    required this.danger,
    required this.dangerSurface,
    required this.warning,
    required this.warningSurface,
    required this.info,
    required this.infoSurface,
  });

  final Brightness brightness;
  final Color canvas, surface, panel, line, control, ink, muted;
  final Color primary, onPrimary, signal, signalSurface;
  final Color danger, dangerSurface, warning, warningSurface, info, infoSurface;

  static const light = GuardPalette(
    brightness: Brightness.light,
    canvas: Color(0xFFF1F6F3),
    surface: Color(0xFFFFFFFF),
    panel: Color(0xFFE7F0EB),
    line: Color(0xFFD0DED7),
    control: Color(0xFF6B8278),
    ink: Color(0xFF102A2A),
    muted: Color(0xFF49615A),
    primary: Color(0xFF126257),
    onPrimary: Color(0xFFFFFFFF),
    signal: Color(0xFF176355),
    signalSurface: Color(0xFFE3F4EC),
    danger: Color(0xFF8A2D42),
    dangerSurface: Color(0xFFFDEBF0),
    warning: Color(0xFF785018),
    warningSurface: Color(0xFFFBF0DC),
    info: Color(0xFF325986),
    infoSurface: Color(0xFFE6EFF9),
  );

  static const dark = GuardPalette(
    brightness: Brightness.dark,
    canvas: Color(0xFF102025),
    surface: Color(0xFF182D32),
    panel: Color(0xFF213B3F),
    line: Color(0xFF395257),
    control: Color(0xFF72968E),
    ink: Color(0xFFECF6F1),
    muted: Color(0xFFB1C5BE),
    primary: Color(0xFFACE7CA),
    onPrimary: Color(0xFF12342E),
    signal: Color(0xFFA4E7C3),
    signalSurface: Color(0xFF1D3D35),
    danger: Color(0xFFFFB1BA),
    dangerSurface: Color(0xFF452C37),
    warning: Color(0xFFF0CD94),
    warningSurface: Color(0xFF453923),
    info: Color(0xFFBDDAFF),
    infoSurface: Color(0xFF22394D),
  );

  static GuardPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  ThemeData buildTheme() {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: primary,
          brightness: brightness,
        ).copyWith(
          primary: primary,
          onPrimary: onPrimary,
          primaryContainer: signalSurface,
          onPrimaryContainer: signal,
          surface: surface,
          onSurface: ink,
          onSurfaceVariant: muted,
          surfaceContainerLow: panel,
          surfaceContainerHighest: panel,
          error: danger,
          errorContainer: dangerSurface,
          onErrorContainer: danger,
          outline: control,
          outlineVariant: line,
          tertiary: info,
          tertiaryContainer: infoSurface,
          onTertiaryContainer: info,
        );
    final theme = ThemeData(
      colorScheme: scheme,
      fontFamily: guardBodyFont,
      scaffoldBackgroundColor: canvas,
      useMaterial3: true,
      dividerColor: line,
    );
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    final focusRing = WidgetStateProperty.resolveWith<BorderSide?>(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(color: primary, width: 2)
          : null,
    );
    OutlineInputBorder fieldBorder(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color, width: width),
        );
    return theme.copyWith(
      textTheme: theme.textTheme.copyWith(
        bodyMedium: theme.textTheme.bodyMedium?.copyWith(
          fontSize: 15,
          height: 1.45,
        ),
        titleLarge: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -.35,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style:
            FilledButton.styleFrom(
              minimumSize: const Size(48, 48),
              shape: buttonShape,
            ).copyWith(
              side: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? BorderSide(color: onPrimary, width: 2)
                    : null,
              ),
            ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: buttonShape,
        ).copyWith(side: focusRing),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style:
            OutlinedButton.styleFrom(
              minimumSize: const Size(48, 48),
              shape: buttonShape,
            ).copyWith(
              side: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? BorderSide(color: primary, width: 2)
                    : BorderSide(color: control),
              ),
            ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48))
            .copyWith(side: focusRing),
      ),
      popupMenuTheme: PopupMenuThemeData(
        shape: buttonShape,
        color: surface,
        surfaceTintColor: Colors.transparent,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: brightness == Brightness.light ? ink : panel,
        contentTextStyle: TextStyle(
          color: brightness == Brightness.light ? Colors.white : ink,
        ),
        closeIconColor: brightness == Brightness.light ? Colors.white : ink,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: canvas,
        labelStyle: TextStyle(color: muted),
        hintStyle: TextStyle(color: muted),
        errorMaxLines: 3,
        border: fieldBorder(control),
        enabledBorder: fieldBorder(control),
        focusedBorder: fieldBorder(primary, 2),
        errorBorder: fieldBorder(danger),
        focusedErrorBorder: fieldBorder(danger, 2),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),
      ),
    );
  }
}

Duration guardMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : const Duration(milliseconds: 180);
