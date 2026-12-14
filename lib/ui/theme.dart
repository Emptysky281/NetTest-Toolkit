// Shared workbench palette with Windows-specific font fallbacks.
import 'dart:io';

import 'package:flutter/material.dart';

final bool kWin = Platform.isWindows;

const kSeed = Color(0xFF087D71);
const kRail = Color(0xFF11273A);
const kInk = Color(0xFF152F43);
const kBg = Color(0xFFF0F4F7); // window background behind the cards
const kCardBorder = Color(0xFFE2E6EE);
const kMuted = Color(0xFF667085); // secondary text
const kLogBg = Color(0xFF101D2C);
const kLogBar = Color(0xFF192F43);

/// Monospace for logs, payloads and hex. Windows: Cascadia Mono / Consolas, YaHei for any CJK in the text.
TextStyle mono({double size = 12, Color? color, double? height}) => TextStyle(
  fontFamily: kWin ? 'Cascadia Mono' : 'monospace',
  fontFamilyFallback: kWin
      ? const ['Cascadia Code', 'Consolas', 'Microsoft YaHei UI']
      : null,
  fontSize: size,
  color: color,
  height: height,
);

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: kSeed, surface: Colors.white)
      .copyWith(
        primary: kSeed,
        onPrimary: Colors.white,
        onSurface: kInk,
        surfaceContainerLow: const Color(0xFFF2F7F8),
      );
  final font = kWin ? 'Microsoft YaHei UI' : null;
  final radius = BorderRadius.circular(8);
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: c, width: w),
  );
  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    visualDensity: VisualDensity.compact,
    fontFamily: kWin ? 'Microsoft YaHei UI' : null,
    scaffoldBackgroundColor: kBg,
    dividerTheme: const DividerThemeData(
      color: kCardBorder,
      space: 1,
      thickness: 1,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: border(const Color(0xFFD0D5DD)),
      enabledBorder: border(const Color(0xFFD0D5DD)),
      focusedBorder: border(scheme.primary, 1.6),
      labelStyle: const TextStyle(color: kMuted, fontSize: 13),
      floatingLabelStyle: TextStyle(color: scheme.primary, fontSize: 13),
      hintStyle: const TextStyle(color: Color(0xFF98A2B3), fontSize: 13),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: TextStyle(
          fontFamily: font,
          fontWeight: FontWeight.w600,
          fontSize: 13.5,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: RoundedRectangleBorder(borderRadius: radius),
        side: const BorderSide(color: Color(0xFFD0D5DD)),
        backgroundColor: Colors.white,
        textStyle: TextStyle(fontFamily: font, fontSize: 13.5),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: TextStyle(fontFamily: font, fontSize: 13.5),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: kRail,
      useIndicator: true,
      indicatorColor: Color(0xFF235357),
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
      ),
      selectedIconTheme: IconThemeData(color: Color(0xFF71EBD2), size: 22),
      unselectedIconTheme: IconThemeData(color: Color(0xFFA8BED1), size: 21),
      selectedLabelTextStyle: TextStyle(
        fontFamily: font,
        color: Colors.white,
        fontWeight: FontWeight.w600,
        fontSize: 14,
      ),
      unselectedLabelTextStyle: TextStyle(
        fontFamily: font,
        color: Color(0xFFC2D1DE),
        fontSize: 13,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(fontFamily: font, fontSize: 12),
      ),
      backgroundColor: Colors.white,
      indicatorColor: Color(0xFFD5F4ED),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 400),
    ),
  );
  if (!kWin) return base;
  // Segoe UI for Latin letters and digits, YaHei for Chinese
  return base.copyWith(
    textTheme: base.textTheme.apply(
      fontFamilyFallback: const ['Segoe UI', 'Microsoft YaHei'],
    ),
  );
}

/// White rounded card used for groups of options on the Windows layout.
BoxDecoration cardDecoration() => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(10),
  border: Border.all(color: kCardBorder),
  boxShadow: const [
    BoxShadow(color: Color(0x0A101828), blurRadius: 6, offset: Offset(0, 1)),
  ],
);
