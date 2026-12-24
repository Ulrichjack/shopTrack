import 'package:flutter/material.dart';

/// Palette du web = celle de l'app Android (`lib/core/constants/app_colors.dart`).
/// Choix d'Ulrich (décembre 2026) : le web reproduit Android. Les noms sont
/// restés ceux de l'ancienne palette pour que tous les écrans suivent.
abstract final class WebPalette {
  /// Texte principal.
  static const ink = Color(0xFF212121);

  /// Le vert d'action : boutons, onglet choisi, liens.
  static const pine = Color(0xFF1D9E75);

  /// Vert très clair : onglet choisi, badges.
  static const mint = Color(0xFFE1F5EE);

  /// Vert foncé : carte du bénéfice, bloc « valeur du stock ».
  static const pineDark = Color(0xFF085041);

  /// Fond des pages.
  static const canvas = Color(0xFFF5F5F5);
  static const paper = Color(0xFFFFFFFF);

  /// Fond des champs et des blocs discrets.
  static const soft = Color(0xFFEEEEEE);
  static const line = Color(0xFFE0E0E0);
  static const muted = Color(0xFF757575);
  static const amber = Color(0xFFFFB02E);
  static const danger = Color(0xFFD32F2F);

  /// Rouge clair des cartes « Sorties » (comme Android).
  static const dangerSoft = Color(0xFFEF5350);
}

ThemeData webTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: WebPalette.pine,
        primary: WebPalette.pine,
        surface: WebPalette.paper,
        error: WebPalette.danger,
      ).copyWith(
        surfaceContainerLowest: WebPalette.paper,
        surfaceContainerLow: WebPalette.paper,
        surfaceContainer: WebPalette.paper,
        surfaceContainerHigh: WebPalette.paper,
        surfaceContainerHighest: WebPalette.soft,
        secondaryContainer: WebPalette.mint,
        onSecondaryContainer: WebPalette.ink,
      );
  final rond = BorderRadius.circular(12);
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'NotoSansWeb',
    scaffoldBackgroundColor: WebPalette.canvas,
    colorScheme: scheme,
    iconTheme: const IconThemeData(size: 22, color: WebPalette.muted),
    dividerTheme: const DividerThemeData(color: WebPalette.line, space: 1),
    appBarTheme: const AppBarTheme(
      backgroundColor: WebPalette.pine,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      titleTextStyle: TextStyle(
        fontFamily: 'NotoSansWeb',
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 62,
      backgroundColor: WebPalette.paper,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      iconTheme: WidgetStateProperty.resolveWith(
        (etat) => IconThemeData(
          size: 24,
          color: etat.contains(WidgetState.selected)
              ? WebPalette.pine
              : WebPalette.muted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (etat) => TextStyle(
          fontSize: 12,
          color: etat.contains(WidgetState.selected)
              ? WebPalette.pine
              : WebPalette.muted,
          fontWeight: etat.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w400,
        ),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: WebPalette.muted,
      subtitleTextStyle: TextStyle(color: WebPalette.muted, fontSize: 13),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: WebPalette.paper,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: WebPalette.paper,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    chipTheme: const ChipThemeData(
      backgroundColor: WebPalette.soft,
      side: BorderSide.none,
    ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        fontSize: 24,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: WebPalette.ink,
      ),
      headlineMedium: TextStyle(
        fontSize: 22,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: WebPalette.ink,
      ),
      headlineSmall: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: WebPalette.ink,
      ),
      bodyLarge: TextStyle(fontSize: 15, color: WebPalette.ink),
      bodyMedium: TextStyle(fontSize: 14, color: WebPalette.ink),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: WebPalette.paper,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      // Cases encadrées comme sur Android : sur un panneau blanc, une case
      // sans bord était invisible.
      border: OutlineInputBorder(
        borderRadius: rond,
        borderSide: const BorderSide(color: WebPalette.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: rond,
        borderSide: const BorderSide(color: WebPalette.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: rond,
        borderSide: const BorderSide(color: WebPalette.pine, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: WebPalette.pine,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 46),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
        textStyle: const TextStyle(
          fontFamily: 'NotoSansWeb',
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: WebPalette.pine,
        minimumSize: const Size(0, 42),
        side: const BorderSide(color: WebPalette.pine, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: WebPalette.pine),
    ),
  );
}
