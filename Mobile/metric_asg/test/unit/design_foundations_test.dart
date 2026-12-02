import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/app/theme/asg_tokens.dart';

void main() {
  group('M12.04 Institutional design tokens', () {
    test('preserves official Angular colors and dynamic color parsing', () {
      expect(AsgColors.brandPrimary, const Color(0xFF00245D));
      expect(AsgColors.brandAccent, const Color(0xFF5D9732));
      expect(AsgColors.actionSuccess, const Color(0xFF467326));
      expect(AsgColors.textPrimary, const Color(0xFF13243D));
      expect(AsgColors.textMuted, const Color(0xFF595959));
      expect(AsgColors.surfaceDefault, const Color(0xFFFFFFFF));
      expect(AsgColors.surfaceMuted, const Color(0xFFF4F7F3));
      expect(AsgColors.surfaceBlue, const Color(0xFFE0ECF7));

      // Tokens complementarios Angular SCSS
      expect(AsgColors.focus, const Color(0xFF1565C0));
      expect(AsgColors.eyebrowSurface, const Color(0xFFE6EFDE));
      expect(AsgColors.eyebrowBorder, const Color(0xFFD3E3C5));
      expect(AsgColors.modalHeaderSurface, const Color(0xFFF5F8FC));
      expect(AsgColors.modalFooterSurface, const Color(0xFFF8FAFC));
      expect(AsgColors.divider, const Color(0xFFE2E8F0));
      expect(AsgColors.formBorder, const Color(0xFFD8E1EA));
      expect(AsgColors.iconMuted, const Color(0xFF526E8E));
      expect(AsgColors.placeholder, const Color(0xFF64748B));

      // Colores dinámicos de API independientes de ámbitos
      expect(parseAsgColor('#a6074c'), const Color(0xFFA6074C));
      expect(parseAsgColor('#13b46e'), const Color(0xFF13B46E));
      expect(parseAsgColor('#0a4057'), const Color(0xFF0A4057));
      expect(
        parseAsgColor('invalido', fallback: AsgColors.textMuted),
        AsgColors.textMuted,
      );
    });

    test(
      'defines institutional typography scale, spacing, radii, and shadows',
      () {
        final textTheme = buildAsgTextTheme();
        expect(textTheme.displaySmall?.fontSize, inInclusiveRange(40, 48));
        expect(textTheme.displaySmall?.fontWeight, FontWeight.w700);
        expect(textTheme.headlineLarge?.fontSize, 32);
        expect(textTheme.headlineLarge?.fontWeight, FontWeight.w700);
        expect(textTheme.headlineMedium?.fontSize, 24);
        expect(textTheme.headlineMedium?.fontWeight, FontWeight.w700);
        expect(textTheme.titleLarge?.fontSize, 18);
        expect(textTheme.titleMedium?.fontSize, 18);
        expect(textTheme.bodyLarge?.fontSize, 16);
        expect(textTheme.bodyMedium?.fontSize, 14);
        expect(textTheme.bodySmall?.fontSize, 12);

        expect(AsgSpacing.xs, 4);
        expect(AsgSpacing.sm, 8);
        expect(AsgSpacing.md, 12);
        expect(AsgSpacing.lg, 16);
        expect(AsgSpacing.xl, 24);
        expect(AsgSpacing.xxl, 32);
        expect(AsgSpacing.xxxl, 48);
        expect(AsgSpacing.huge, 64);

        expect(AsgRadii.sm, 8);
        expect(AsgRadii.card, 12);
        expect(AsgRadii.dialog, 16);
        expect(AsgShadows.card.single.blurRadius, 6);
        expect(AsgShadows.dialog.single.blurRadius, 16);

        final theme = buildAsgTheme();
        expect(theme.inputDecorationTheme.fillColor, AsgColors.surfaceDefault);
        expect(
          theme.filledButtonTheme.style?.minimumSize?.resolve({}),
          const Size(48, 48),
        );
        expect(
          theme.outlinedButtonTheme.style?.minimumSize?.resolve({}),
          const Size(48, 48),
        );
      },
    );
  });

  group('M12.04 Institutional breakpoints boundary tests', () {
    test('classifies 599/600, 839/840, and 1199/1200 accurately', () {
      expect(AsgBreakpoints.classify(320), AsgScreenSize.compact);
      expect(AsgBreakpoints.classify(390), AsgScreenSize.compact);
      expect(AsgBreakpoints.classify(599), AsgScreenSize.compact);
      expect(AsgBreakpoints.isCompact(599), isTrue);

      expect(AsgBreakpoints.classify(600), AsgScreenSize.medium);
      expect(AsgBreakpoints.classify(753), AsgScreenSize.medium);
      expect(AsgBreakpoints.classify(839), AsgScreenSize.medium);
      expect(AsgBreakpoints.isMedium(600), isTrue);
      expect(AsgBreakpoints.isMedium(839), isTrue);
      expect(AsgBreakpoints.isCompact(600), isFalse);

      expect(AsgBreakpoints.classify(840), AsgScreenSize.expanded);
      expect(AsgBreakpoints.classify(899), AsgScreenSize.expanded);
      expect(AsgBreakpoints.classify(1199), AsgScreenSize.expanded);
      expect(AsgBreakpoints.isInstitutionalExpanded(839), isFalse);
      expect(AsgBreakpoints.isInstitutionalExpanded(840), isTrue);
      expect(AsgBreakpoints.isInstitutionalExpanded(1199), isTrue);

      expect(AsgBreakpoints.classify(1200), AsgScreenSize.large);
      expect(AsgBreakpoints.classify(1205), AsgScreenSize.large);
      expect(AsgBreakpoints.isLarge(1199), isFalse);
      expect(AsgBreakpoints.isLarge(1200), isTrue);
      expect(AsgBreakpoints.isInstitutionalExpanded(1205), isTrue);

      expect(AsgBreakpoints.horizontalPaddingFor(599), 16);
      expect(AsgBreakpoints.horizontalPaddingFor(600), 24);
      expect(AsgBreakpoints.horizontalPaddingFor(840), 24);
      expect(AsgBreakpoints.horizontalPaddingFor(1200), 32);

      expect(AsgBreakpoints.gapFor(599), 12);
      expect(AsgBreakpoints.gapFor(600), 16);
      expect(AsgBreakpoints.gapFor(840), 16);
      expect(AsgBreakpoints.gapFor(1200), 24);
    });

    test(
      'preserves M10 backwards-compatible mediumMax and isExpanded in 840-899 dp',
      () {
        expect(AsgBreakpoints.mediumMax, 900);
        expect(AsgBreakpoints.institutionalMediumMax, 840);
        expect(AsgBreakpoints.railMin, 840);
        expect(AsgBreakpoints.isExpanded(839), isFalse);
        expect(AsgBreakpoints.isExpanded(840), isFalse);
        expect(AsgBreakpoints.isExpanded(899), isFalse);
        expect(AsgBreakpoints.isExpanded(900), isTrue);
        expect(AsgBreakpoints.isExpanded(1205), isTrue);
      },
    );
  });

  group('M12.04.3 Dynamic contrast resolver tests', () {
    test('calculates contrast ratio and blends semi-transparent colors', () {
      expect(
        calculateContrastRatio(Colors.black, Colors.white),
        closeTo(21.0, 0.1),
      );
      expect(
        calculateContrastRatio(Colors.white, Colors.white),
        closeTo(1.0, 0.01),
      );
      expect(
        calculateContrastRatio(AsgColors.error, AsgColors.errorSurface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        calculateContrastRatio(AsgColors.success, AsgColors.successSurface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        calculateContrastRatio(AsgColors.warning, AsgColors.warningSurface),
        greaterThanOrEqualTo(4.5),
      );

      final blended = compositeOver(
        const Color(0xFF13B46E).withValues(alpha: 0.12),
        AsgColors.surfaceMuted,
      );
      expect(blended.a, 1.0);
    });

    test(
      'resolves accessible foreground colors for light, dark, maturity, and semi-transparent inputs',
      () {
        final lightInputs = [
          const Color(0xFFE9F25A),
          AsgColors.gaugeAccent,
          const Color(0xFFFDE68A),
        ];
        for (final color in lightInputs) {
          final resolved = resolveAccessibleForegroundColor(
            preferred: color,
            background: AsgColors.surfaceDefault,
          );
          expect(
            calculateContrastRatio(resolved, AsgColors.surfaceDefault),
            greaterThanOrEqualTo(4.5),
          );
        }

        final darkOnDark = resolveAccessibleForegroundColor(
          preferred: AsgColors.brandPrimary,
          background: AsgColors.brandPrimary,
        );
        expect(
          calculateContrastRatio(darkOnDark, AsgColors.brandPrimary),
          greaterThanOrEqualTo(4.5),
        );

        // Colores oficiales de madurez desde seed.py / Angular conservados como dato.
        final maturityColors = [
          parseAsgColor('#a6074c'),
          parseAsgColor('#13b46e'),
          parseAsgColor('#0a4057'),
        ];
        expect(maturityColors[0], const Color(0xFFA6074C));
        expect(maturityColors[1], const Color(0xFF13B46E));
        expect(maturityColors[2], const Color(0xFF0A4057));

        for (final apiColor in maturityColors) {
          final softTint = apiColor.withValues(alpha: 0.12);
          final resolvedNormal = resolveAccessibleForegroundColor(
            preferred: apiColor,
            background: softTint,
            baseCanvas: AsgColors.surfaceDefault,
            minContrast: 4.5,
          );
          final resolvedGraphical = resolveAccessibleForegroundColor(
            preferred: apiColor,
            background: softTint,
            baseCanvas: AsgColors.surfaceMuted,
            minContrast: 3.0,
          );
          expect(
            calculateContrastRatio(
              resolvedNormal,
              softTint,
              baseCanvas: AsgColors.surfaceDefault,
            ),
            greaterThanOrEqualTo(4.5),
          );
          expect(
            calculateContrastRatio(
              resolvedGraphical,
              softTint,
              baseCanvas: AsgColors.surfaceMuted,
            ),
            greaterThanOrEqualTo(3.0),
          );
        }

        final semiTransparentFg = const Color(
          0xFF37AB48,
        ).withValues(alpha: 0.4);
        final resolvedAlpha = resolveAccessibleForegroundColor(
          preferred: semiTransparentFg,
          background: AsgColors.surfaceMuted,
        );
        expect(resolvedAlpha.a, 1.0);
        expect(
          calculateContrastRatio(resolvedAlpha, AsgColors.surfaceMuted),
          greaterThanOrEqualTo(4.5),
        );
      },
    );
  });
}
