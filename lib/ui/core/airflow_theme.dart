import 'package:flutter/material.dart';

class AirFlowColors extends ThemeExtension<AirFlowColors> {
  const AirFlowColors({
    required this.background,
    required this.surface,
    required this.surfaceSubtle,
    required this.hoverSurface,
    required this.border,
    required this.borderSubtle,
    required this.foreground,
    required this.muted,
    required this.placeholder,
    required this.primary,
    required this.primaryForeground,
    required this.success,
    required this.accentGlow,
    required this.danger,
  });

  final Color background;
  final Color surface;
  final Color surfaceSubtle;
  final Color hoverSurface;
  final Color border;
  final Color borderSubtle;
  final Color foreground;
  final Color muted;
  final Color placeholder;
  final Color primary;
  final Color primaryForeground;
  final Color success;
  final Color accentGlow;
  final Color danger;

  static const light = AirFlowColors(
    background: Color(0xFFF5F7FA),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFEFF2F6),
    hoverSurface: Color(0xFFEAEEF4),
    border: Color(0xFFD6DCE6),
    borderSubtle: Color(0xFFE6EAF0),
    foreground: Color(0xFF111318),
    muted: Color(0xFF667085),
    placeholder: Color(0xFF98A2B3),
    primary: Color(0xFF111318),
    primaryForeground: Color(0xFFFFFFFF),
    success: Color(0xFF10B981),
    accentGlow: Color(0xFF34D399),
    danger: Color(0xFFE5484D),
  );

  static const dark = AirFlowColors(
    background: Color(0xFF0C0E12),
    surface: Color(0xFF14171D),
    surfaceSubtle: Color(0xFF1C2029),
    hoverSurface: Color(0xFF232936),
    border: Color(0xFF2F3646),
    borderSubtle: Color(0xFF232834),
    foreground: Color(0xFFF2F4F7),
    muted: Color(0xFF94A0B4),
    placeholder: Color(0xFF647084),
    primary: Color(0xFFF2F4F7),
    primaryForeground: Color(0xFF0C0E12),
    success: Color(0xFF34D399),
    accentGlow: Color(0xFF10B981),
    danger: Color(0xFFF26D6D),
  );

  @override
  ThemeExtension<AirFlowColors> copyWith({
    Color? background,
    Color? surface,
    Color? surfaceSubtle,
    Color? hoverSurface,
    Color? border,
    Color? borderSubtle,
    Color? foreground,
    Color? muted,
    Color? placeholder,
    Color? primary,
    Color? primaryForeground,
    Color? success,
    Color? accentGlow,
    Color? danger,
  }) {
    return AirFlowColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      hoverSurface: hoverSurface ?? this.hoverSurface,
      border: border ?? this.border,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      foreground: foreground ?? this.foreground,
      muted: muted ?? this.muted,
      placeholder: placeholder ?? this.placeholder,
      primary: primary ?? this.primary,
      primaryForeground: primaryForeground ?? this.primaryForeground,
      success: success ?? this.success,
      accentGlow: accentGlow ?? this.accentGlow,
      danger: danger ?? this.danger,
    );
  }

  @override
  ThemeExtension<AirFlowColors> lerp(
    covariant ThemeExtension<AirFlowColors>? other,
    double t,
  ) {
    if (other is! AirFlowColors) return this;
    return AirFlowColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      hoverSurface: Color.lerp(hoverSurface, other.hoverSurface, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      foreground: Color.lerp(foreground, other.foreground, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      placeholder: Color.lerp(placeholder, other.placeholder, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primaryForeground: Color.lerp(
        primaryForeground,
        other.primaryForeground,
        t,
      )!,
      success: Color.lerp(success, other.success, t)!,
      accentGlow: Color.lerp(accentGlow, other.accentGlow, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}

extension AirFlowThemeContext on BuildContext {
  AirFlowColors get af => Theme.of(this).extension<AirFlowColors>()!;
}

ThemeData buildAirFlowTheme(Brightness brightness) {
  final colors = brightness == Brightness.dark
      ? AirFlowColors.dark
      : AirFlowColors.light;

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: colors.background,
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: colors.primary,
      onPrimary: colors.primaryForeground,
      secondary: colors.surfaceSubtle,
      onSecondary: colors.foreground,
      error: colors.danger,
      onError: colors.primaryForeground,
      surface: colors.surface,
      onSurface: colors.foreground,
    ),
    textTheme: TextTheme(
      titleLarge: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
        color: colors.foreground,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.25,
        color: colors.foreground,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        color: colors.foreground,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        color: colors.muted,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: colors.foreground,
      ),
    ),
    extensions: [colors],
  );
}
