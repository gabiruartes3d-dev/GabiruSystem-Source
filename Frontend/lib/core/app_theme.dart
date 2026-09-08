import 'package:flutter/material.dart';

abstract final class AppTheme {
  static const seed = Color(0xFF171717);
  static const ink = Color(0xFF171717);

  static ThemeData light() => _theme(Brightness.light);
  static ThemeData dark() => _theme(Brightness.dark);

  static ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final colors = dark
        ? const ColorScheme.dark(
            primary: Color(0xFF4DA3FF),
            onPrimary: Color(0xFF06111E),
            primaryContainer: Color(0xFF173353),
            onPrimaryContainer: Color(0xFFDCEEFF),
            secondary: Color(0xFFAEB7C4),
            onSecondary: Color(0xFF111317),
            surface: Color(0xFF0F1013),
            onSurface: Color(0xFFF3F4F6),
            onSurfaceVariant: Color(0xFFC7CBD2),
            surfaceDim: Color(0xFF0B0C0F),
            surfaceBright: Color(0xFF35383E),
            surfaceContainerLowest: Color(0xFF090A0C),
            surfaceContainerLow: Color(0xFF15171B),
            surfaceContainer: Color(0xFF1B1D22),
            surfaceContainerHigh: Color(0xFF22252B),
            surfaceContainerHighest: Color(0xFF2B2F36),
            error: Color(0xFFF87171),
            onError: Color(0xFF2D0608),
            errorContainer: Color(0xFF55151A),
            onErrorContainer: Color(0xFFFFD9DC),
            outline: Color(0xFF69717D),
            outlineVariant: Color(0xFF454B54),
          )
        : const ColorScheme.light(
            primary: Color(0xFF171717),
            onPrimary: Colors.white,
            primaryContainer: Color(0xFFF1F1F1),
            onPrimaryContainer: Color(0xFF171717),
            secondary: Color(0xFF52525B),
            onSecondary: Colors.white,
            surface: Colors.white,
            onSurface: Color(0xFF171717),
            onSurfaceVariant: Color(0xFF52525B),
            surfaceDim: Color(0xFFE4E4E7),
            surfaceBright: Colors.white,
            surfaceContainerLowest: Colors.white,
            surfaceContainerLow: Color(0xFFFAFAFA),
            surfaceContainer: Color(0xFFF5F5F5),
            surfaceContainerHigh: Color(0xFFEFEFF1),
            surfaceContainerHighest: Color(0xFFE7E7EA),
            error: Color(0xFFDC2626),
            onError: Colors.white,
            errorContainer: Color(0xFFFEE2E2),
            onErrorContainer: Color(0xFF7F1D1D),
            outline: Color(0xFFD4D4D8),
            outlineVariant: Color(0xFFE5E7EB),
          );
    final muted = colors.surfaceContainer;
    final mutedText = dark ? const Color(0xFFB5BAC3) : const Color(0xFF5F636B);
    final disabledText = dark
        ? const Color(0xFFA4AAB4)
        : const Color(0xFF6B7280);
    final fieldFill = dark
        ? colors.surfaceContainer
        : colors.surfaceContainerLow;
    final menuSurface = dark
        ? colors.surfaceContainerHigh
        : colors.surfaceContainerLowest;
    final baseTextTheme = ThemeData(brightness: brightness, useMaterial3: true)
        .textTheme
        .apply(bodyColor: colors.onSurface, displayColor: colors.onSurface);

    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: colors.outline),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colors,
      // Navegação com movimento curto e previsível: reforça a mudança de
      // contexto sem atrasar formulários nem ocultar o conteúdo de destino.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
      scaffoldBackgroundColor: colors.surface,
      canvasColor: colors.surface,
      disabledColor: disabledText,
      hintColor: mutedText,
      focusColor: colors.primary.withValues(alpha: .14),
      hoverColor: colors.primary.withValues(alpha: .08),
      dividerColor: colors.outlineVariant,
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,
      textTheme: baseTextTheme,
      primaryTextTheme: baseTextTheme,
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.primary,
        selectionColor: colors.primary.withValues(alpha: .30),
        selectionHandleColor: colors.primary,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outlineVariant),
        ),
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 64,
        backgroundColor: colors.surface.withValues(alpha: .96),
        foregroundColor: colors.onSurface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: colors.onSurface,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surfaceContainer,
        indicatorColor: colors.primaryContainer,
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        iconTheme: WidgetStatePropertyAll(
          IconThemeData(color: colors.onSurfaceVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: fieldFill,
        hintStyle: TextStyle(color: mutedText, fontSize: 14),
        labelStyle: TextStyle(color: colors.onSurfaceVariant),
        floatingLabelStyle: TextStyle(
          color: colors.primary,
          fontWeight: FontWeight.w600,
        ),
        helperStyle: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
        errorStyle: TextStyle(color: colors.error, fontSize: 12),
        prefixStyle: TextStyle(color: colors.onSurface),
        suffixStyle: TextStyle(color: colors.onSurfaceVariant),
        counterStyle: TextStyle(color: colors.onSurfaceVariant),
        iconColor: colors.onSurfaceVariant,
        prefixIconColor: colors.onSurfaceVariant,
        suffixIconColor: colors.onSurfaceVariant,
        focusColor: colors.primary.withValues(alpha: .14),
        hoverColor: colors.primary.withValues(alpha: .08),
        border: border,
        enabledBorder: border,
        disabledBorder: border.copyWith(
          borderSide: BorderSide(color: colors.outlineVariant),
        ),
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: colors.primary, width: 1.6),
        ),
        errorBorder: border.copyWith(
          borderSide: BorderSide(color: colors.error),
        ),
        focusedErrorBorder: border.copyWith(
          borderSide: BorderSide(color: colors.error, width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        isDense: true,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          side: BorderSide(color: colors.outlineVariant),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.onSurface,
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      listTileTheme: ListTileThemeData(
        selectedColor: colors.onSurface,
        selectedTileColor: muted,
        iconColor: mutedText,
        textColor: mutedText,
        dense: true,
        minTileHeight: 44,
        minLeadingWidth: 24,
        horizontalTitleGap: 12,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: menuSurface,
        elevation: 8,
        surfaceTintColor: Colors.transparent,
        textStyle: TextStyle(color: colors.onSurface),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          return TextStyle(
            color: states.contains(WidgetState.disabled)
                ? disabledText
                : colors.onSurface,
          );
        }),
        iconColor: colors.onSurfaceVariant,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outline),
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(menuSurface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          side: WidgetStatePropertyAll(BorderSide(color: colors.outline)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ),
      menuButtonTheme: MenuButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.disabled)
                ? disabledText
                : colors.onSurface;
          }),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outlineVariant),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        titleTextStyle: TextStyle(
          color: colors.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: TextStyle(
          color: colors.onSurfaceVariant,
          fontSize: 14,
          height: 1.4,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        backgroundColor: colors.surfaceContainerHighest,
        contentTextStyle: TextStyle(
          color: colors.onSurface,
          fontWeight: FontWeight.w600,
        ),
        actionTextColor: colors.primary,
      ),
      dividerTheme: DividerThemeData(
        color: colors.outlineVariant,
        thickness: 1,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: muted,
        selectedColor: colors.primaryContainer,
        disabledColor: colors.surfaceContainerHighest,
        side: BorderSide(color: colors.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        labelStyle: TextStyle(
          color: colors.onSurface,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: TextStyle(
          color: colors.onPrimaryContainer,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: menuSurface,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: colors.primaryContainer,
        headerForegroundColor: colors.onPrimaryContainer,
        weekdayStyle: TextStyle(color: colors.onSurfaceVariant),
        dayForegroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return disabledText;
          if (states.contains(WidgetState.selected)) return colors.onPrimary;
          return colors.onSurface;
        }),
        yearForegroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return disabledText;
          if (states.contains(WidgetState.selected)) return colors.onPrimary;
          return colors.onSurface;
        }),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: menuSurface,
        entryModeIconColor: colors.onSurfaceVariant,
        helpTextStyle: TextStyle(color: colors.onSurfaceVariant),
        hourMinuteColor: colors.surfaceContainerHighest,
        hourMinuteTextColor: colors.onSurface,
        dayPeriodTextColor: colors.onSurface,
        dialBackgroundColor: colors.surfaceContainerHighest,
        dialHandColor: colors.primary,
        dialTextColor: colors.onSurface,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: colors.primary),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: dark ? const Color(0xFFF4F4F5) : const Color(0xFF18181B),
          borderRadius: BorderRadius.circular(6),
        ),
        textStyle: TextStyle(
          color: dark ? const Color(0xFF18181B) : Colors.white,
        ),
      ),
    );
  }
}
