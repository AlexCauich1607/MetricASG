import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/app/theme/asg_tokens.dart';
import 'package:metric_asg/core/widgets/asg_design_system.dart';

void main() {
  group('M12.04 Visual foundations widget tests', () {
    const widths = [320.0, 390.0, 753.0, 1205.0];

    for (final width in widths) {
      testWidgets(
        'AsgPageCanvas, AsgPageHeader, AsgSectionHeader, AsgIconTile, and AsgTextField render without overflow at ${width.toInt()} dp (1.3x)',
        (tester) async {
          await tester.binding.setSurfaceSize(Size(width, 760));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final controller = TextEditingController();
          addTearDown(controller.dispose);
          var tappedTile = 0;

          await tester.pumpWidget(
            MaterialApp(
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: const TextScaler.linear(1.3)),
                      child: Scaffold(
                        body: AsgPageCanvas(
                          child: SafeArea(
                            child: SingleChildScrollView(
                              padding: EdgeInsets.all(
                                AsgBreakpoints.horizontalPaddingFor(width),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  AsgPageHeader(
                                    eyebrow: 'Resumen de sostenibilidad',
                                    eyebrowIcon: Icons.eco_outlined,
                                    icon: Icons.apartment_rounded,
                                    title: '¡Bienvenido a MetricASG!',
                                    subtitle:
                                        'Consulta y da seguimiento al desempeño ASG de tus organizaciones.',
                                    trailing: FilledButton(
                                      onPressed: () {},
                                      child: const Text('Consultar resultados'),
                                    ),
                                  ),
                                  const SizedBox(height: AsgSpacing.xl),
                                  AsgSectionHeader(
                                    title: 'Desempeño por ámbito',
                                    subtitle:
                                        'Puntuación oficial sobre 10 puntos.',
                                    trailing: TextButton(
                                      onPressed: () {},
                                      child: const Text('Ver análisis'),
                                    ),
                                  ),
                                  const SizedBox(height: AsgSpacing.md),
                                  Container(
                                    padding: const EdgeInsets.all(
                                      AsgSpacing.lg,
                                    ),
                                    decoration: buildAsgCardDecoration(),
                                    child: Row(
                                      children: [
                                        AsgIconTile(
                                          key: const ValueKey(
                                            'interactive_tile',
                                          ),
                                          icon: Icons.business_rounded,
                                          color: AsgColors.brandPrimary,
                                          semanticLabel: 'Contexto empresarial',
                                          onTap: () => tappedTile++,
                                        ),
                                        const SizedBox(width: AsgSpacing.md),
                                        const Expanded(
                                          child: Text(
                                            'Plenumsoft Organización de Sostenibilidad',
                                            style: AsgTypography.bodyPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: AsgSpacing.lg),
                                  AsgTextField(
                                    label: 'Nombre completo',
                                    requiredField: true,
                                    controller: controller,
                                    hintText: 'Ej. María López',
                                    helperText:
                                        'Visible en reportes corporativos',
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
              ),
            ),
          );

          await tester.pumpAndSettle();

          expect(find.text('RESUMEN DE SOSTENIBILIDAD'), findsOneWidget);
          expect(find.text('¡Bienvenido a MetricASG!'), findsOneWidget);
          expect(find.text('Desempeño por ámbito'), findsOneWidget);
          expect(find.text('Nombre completo *'), findsOneWidget);
          expect(find.text('Visible en reportes corporativos'), findsOneWidget);

          final tileFinder = find.byKey(const ValueKey('interactive_tile'));
          await tester.ensureVisible(tileFinder);
          await tester.pumpAndSettle();
          final tileSize = tester.getSize(tileFinder);
          expect(tileSize.width, greaterThanOrEqualTo(48));
          expect(tileSize.height, greaterThanOrEqualTo(48));

          await tester.tap(tileFinder);
          await tester.pump();
          expect(tappedTile, 1);

          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'AsgTextField preserves controller input, validation, and layout at 320 dp with 2.0x text scale and open keyboard',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final formKey = GlobalKey<FormState>();
        final controller = TextEditingController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAsgTheme(),
            home: Builder(
              builder:
                  (context) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      textScaler: const TextScaler.linear(2.0),
                      viewInsets: const EdgeInsets.only(bottom: 220),
                    ),
                    child: Scaffold(
                      body: AsgPageCanvas(
                        child: SafeArea(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(AsgSpacing.lg),
                            child: Form(
                              key: formKey,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const AsgPageHeader(
                                    eyebrow: 'Mejora continua',
                                    title: 'Plan de mejora ASG',
                                  ),
                                  const SizedBox(height: AsgSpacing.lg),
                                  AsgTextField(
                                    label: 'Responsable',
                                    requiredField: true,
                                    controller: controller,
                                    validator:
                                        (v) =>
                                            (v == null || v.trim().isEmpty)
                                                ? 'Campo obligatorio'
                                                : null,
                                  ),
                                  const SizedBox(height: AsgSpacing.md),
                                  FilledButton(
                                    onPressed:
                                        () => formKey.currentState?.validate(),
                                    child: const Text('Validar'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Validar'));
        await tester.tap(find.text('Validar'));
        await tester.pump();
        expect(find.text('Campo obligatorio'), findsOneWidget);

        await tester.enterText(find.byType(TextFormField), 'Ana');
        await tester.tap(find.text('Validar'));
        await tester.pump();
        expect(controller.text, 'Ana');
        expect(find.text('Campo obligatorio'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.04.3 Accessibility & component geometry tests', () {
    testWidgets(
      'AsgTextField associates accessible label with editable text node without duplicate outer label reading',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final controller = TextEditingController(text: 'Plenumsoft');
          final focusNode = FocusNode();
          addTearDown(controller.dispose);
          addTearDown(focusNode.dispose);

          await tester.pumpWidget(
            MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(AsgSpacing.lg),
                  child: Column(
                    children: [
                      AsgTextField(
                        label: 'Organización',
                        requiredField: true,
                        controller: controller,
                        focusNode: focusNode,
                        hintText: 'Nombre fiscal',
                      ),
                      const SizedBox(height: AsgSpacing.md),
                      const AsgTextField(
                        label: 'Notas',
                        readOnly: true,
                        initialValue: 'Solo lectura',
                      ),
                      const SizedBox(height: AsgSpacing.md),
                      AsgTextField(
                        label: 'Contraseña',
                        requiredField: true,
                        obscureText: true,
                        suffixIcon: IconButton(
                          onPressed: () {},
                          tooltip: 'Mostrar contraseña',
                          icon: const Icon(Icons.visibility_outlined),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Organización *'), findsOneWidget);
          expect(find.bySemanticsLabel('Organización *'), findsNothing);
          expect(
            find.bySemanticsLabel('Organización, obligatorio'),
            findsOneWidget,
          );

          final editableFinder = find.byType(EditableText).first;
          var editableNode = tester.getSemantics(editableFinder);
          expect(editableNode.hasFlag(SemanticsFlag.isTextField), isTrue);
          expect(editableNode.label, 'Organización, obligatorio');
          expect(editableNode.value, 'Plenumsoft');
          expect(
            editableNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );

          await tester.tap(editableFinder);
          await tester.pump();
          editableNode = tester.getSemantics(editableFinder);
          expect(editableNode.hasFlag(SemanticsFlag.isFocused), isTrue);
          expect(
            editableNode.getSemanticsData().hasAction(SemanticsAction.setText),
            isTrue,
          );

          final readOnlyNode = tester.getSemantics(
            find.byType(EditableText).at(1),
          );
          expect(readOnlyNode.hasFlag(SemanticsFlag.isTextField), isTrue);
          expect(readOnlyNode.hasFlag(SemanticsFlag.isReadOnly), isTrue);
          expect(readOnlyNode.label, 'Notas');

          final passwordNode = tester.getSemantics(
            find.byType(EditableText).at(2),
          );
          expect(passwordNode.hasFlag(SemanticsFlag.isTextField), isTrue);
          expect(passwordNode.hasFlag(SemanticsFlag.isObscured), isTrue);
          expect(passwordNode.label, 'Contraseña, obligatorio');
          expect(
            find.bySemanticsLabel('Contraseña, obligatorio'),
            findsOneWidget,
          );

          final suffixButtonNode = tester.getSemantics(find.byType(IconButton));
          expect(suffixButtonNode.hasFlag(SemanticsFlag.isButton), isTrue);
          expect(suffixButtonNode.tooltip, 'Mostrar contraseña');
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'AsgIconTile separates decorative, informative, and interactive modes without expanding inside Row or Column',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          var taps = 0;

          await tester.pumpWidget(
            MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: SizedBox(
                  width: 360,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const AsgIconTile(
                            key: ValueKey('decorative_tile'),
                            icon: Icons.eco_outlined,
                            color: Color(0xFF13B46E),
                          ),
                          const SizedBox(width: AsgSpacing.md),
                          const AsgIconTile(
                            key: ValueKey('informative_tile'),
                            icon: Icons.shield_outlined,
                            color: AsgColors.brandPrimary,
                            semanticLabel: 'Ámbito gobernanza',
                          ),
                          const SizedBox(width: AsgSpacing.md),
                          AsgIconTile(
                            key: const ValueKey('row_interactive_tile'),
                            icon: Icons.open_in_new,
                            color: AsgColors.brandAccent,
                            semanticLabel: 'Abrir detalle',
                            onTap: () => taps++,
                          ),
                        ],
                      ),
                      const SizedBox(height: AsgSpacing.md),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AsgIconTile(
                            key: const ValueKey('column_interactive_tile'),
                            icon: Icons.analytics_outlined,
                            color: const Color(0xFFA6074C),
                            semanticLabel: 'Ver análisis',
                            onTap: () => taps++,
                          ),
                        ],
                      ),
                      const SizedBox(height: AsgSpacing.md),
                      AsgIconTile(
                        key: const ValueKey(
                          'stretched_column_interactive_tile',
                        ),
                        icon: Icons.tune,
                        color: AsgColors.brandPrimary,
                        semanticLabel: 'Ajustar filtros',
                        onTap: () => taps++,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Decorative tile excluded from semantics, renders with compact 44x44 size.
          expect(
            tester.getSize(find.byKey(const ValueKey('decorative_tile'))),
            const Size(44, 44),
          );

          // Resolved icon color on bright green guarantees >= 4.5 contrast over effective tint.
          final decorativeIcon = tester.widget<Icon>(
            find.descendant(
              of: find.byKey(const ValueKey('decorative_tile')),
              matching: find.byType(Icon),
            ),
          );
          final effectiveTint = compositeOver(
            const Color(0xFF13B46E).withValues(alpha: 0.12),
            AsgColors.surfaceDefault,
          );
          expect(
            calculateContrastRatio(decorativeIcon.color!, effectiveTint),
            greaterThanOrEqualTo(4.5),
          );

          // Informative tile exposes single non-button semantic node.
          expect(find.bySemanticsLabel('Ámbito gobernanza'), findsOneWidget);
          final informativeSemantics = tester.getSemantics(
            find.byKey(const ValueKey('informative_tile')),
          );
          expect(informativeSemantics.label, 'Ámbito gobernanza');
          expect(informativeSemantics.hasFlag(SemanticsFlag.isButton), isFalse);

          // Interactive tiles stay compact 48x48 inside Row and Column.
          final rowTileSize = tester.getSize(
            find.byKey(const ValueKey('row_interactive_tile')),
          );
          final colTileSize = tester.getSize(
            find.byKey(const ValueKey('column_interactive_tile')),
          );
          expect(rowTileSize, const Size(48, 48));
          expect(colTileSize, const Size(48, 48));

          // Even inside a stretched Column, the InkWell hit area stays 48x48.
          final stretchedInkWellSize = tester.getSize(
            find.descendant(
              of: find.byKey(
                const ValueKey('stretched_column_interactive_tile'),
              ),
              matching: find.byType(InkWell),
            ),
          );
          expect(stretchedInkWellSize, const Size(48, 48));

          expect(find.bySemanticsLabel('Abrir detalle'), findsOneWidget);
          final interactiveSemantics = tester.getSemantics(
            find.byKey(const ValueKey('row_interactive_tile')),
          );
          expect(interactiveSemantics.hasFlag(SemanticsFlag.isButton), isTrue);
          expect(
            interactiveSemantics.getSemanticsData().hasAction(
              SemanticsAction.tap,
            ),
            isTrue,
          );
          expect(interactiveSemantics.label, 'Abrir detalle');

          await tester.tap(find.byKey(const ValueKey('row_interactive_tile')));
          await tester.tap(
            find.byKey(const ValueKey('column_interactive_tile')),
          );
          await tester.tap(
            find.descendant(
              of: find.byKey(
                const ValueKey('stretched_column_interactive_tile'),
              ),
              matching: find.byType(InkWell),
            ),
          );
          await tester.pump();
          expect(taps, 3);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'AsgIconTile rejects null, empty, and whitespace labels on build when interactive and supports explicit interactive constructor',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAsgTheme(),
            home: Scaffold(
              body: AsgIconTile(
                icon: Icons.settings,
                semanticLabel: '   ',
                onTap: () {},
              ),
            ),
          ),
        );
        expect(tester.takeException(), isArgumentError);

        var count = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAsgTheme(),
            home: Scaffold(
              body: AsgIconTile.interactive(
                key: const ValueKey('explicit_interactive_tile'),
                icon: Icons.notifications_outlined,
                semanticLabel: 'Abrir alertas',
                onTap: () => count++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final size = tester.getSize(
          find.byKey(const ValueKey('explicit_interactive_tile')),
        );
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
        await tester.tap(find.bySemanticsLabel('Abrir alertas'));
        await tester.pump();
        expect(count, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AsgSelectField<T> supports nullable values, long options, validation, disabled state, focus, semantics, and 48 dp target at 320 dp 2.0x',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        try {
          final formKey = GlobalKey<FormState>();
          final focusNode = FocusNode();
          addTearDown(focusNode.dispose);

          int? selectedValue;
          const longOptionLabel =
              'Servicios profesionales avanzados de consultoría en sostenibilidad ambiental, social y de gobernanza corporativa';

          await tester.pumpWidget(
            MaterialApp(
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: const TextScaler.linear(2.0)),
                      child: StatefulBuilder(
                        builder:
                            (context, setState) => Scaffold(
                              body: SingleChildScrollView(
                                padding: const EdgeInsets.all(AsgSpacing.lg),
                                child: Form(
                                  key: formKey,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      AsgSelectField<int?>(
                                        key: const ValueKey('sector_select'),
                                        label: 'Sector económico',
                                        labelIcon: Icons.account_tree_outlined,
                                        requiredField: true,
                                        focusNode: focusNode,
                                        value: selectedValue,
                                        helperText:
                                            'Selecciona el sector principal de la organización.',
                                        validator:
                                            (v) =>
                                                v == null
                                                    ? 'Selecciona un sector válido.'
                                                    : null,
                                        items: const [
                                          DropdownMenuItem<int?>(
                                            value: null,
                                            child: Text('Sin especificar'),
                                          ),
                                          DropdownMenuItem<int?>(
                                            value: 1,
                                            child: Text(longOptionLabel),
                                          ),
                                        ],
                                        onChanged:
                                            (v) => setState(
                                              () => selectedValue = v,
                                            ),
                                      ),
                                      const SizedBox(height: AsgSpacing.md),
                                      AsgSelectField<int?>(
                                        key: const ValueKey('disabled_select'),
                                        label: 'Tamaño bloqueado',
                                        value: 2,
                                        enabled: false,
                                        items: const [
                                          DropdownMenuItem<int?>(
                                            value: 2,
                                            child: Text('Mediana empresa'),
                                          ),
                                        ],
                                        onChanged: (_) {},
                                      ),
                                      const SizedBox(height: AsgSpacing.md),
                                      FilledButton(
                                        onPressed:
                                            () =>
                                                formKey.currentState
                                                    ?.validate(),
                                        child: const Text('Validar selector'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                      ),
                    ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Etiqueta externa visible y excluida de lectura duplicada; semántica asociada.
          expect(find.text('Sector económico *'), findsOneWidget);
          expect(find.bySemanticsLabel('Sector económico *'), findsNothing);
          expect(
            find.bySemanticsLabel(RegExp('Sector económico, obligatorio')),
            findsAtLeastNWidgets(1),
          );
          expect(find.text('Sin especificar'), findsOneWidget);

          // Objetivo táctil >= 48 dp y sin recorte vertical a 2.0x.
          final dropdownFinder = find.descendant(
            of: find.byKey(const ValueKey('sector_select')),
            matching: find.byType(DropdownButtonFormField<int?>),
          );
          final dropdownSize = tester.getSize(dropdownFinder);
          expect(
            dropdownSize.height,
            greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
          );
          final selectedTextSize = tester.getSize(find.text('Sin especificar'));
          expect(
            selectedTextSize.height,
            greaterThanOrEqualTo(AsgTypography.bodyPrimarySize * 2.0 * 1.35),
            reason:
                'Selected text at 2.0x must not be clipped by DropdownButton dense height',
          );
          expect(
            dropdownSize.height,
            greaterThanOrEqualTo(selectedTextSize.height + 20),
          );

          // Validación con valor nulo.
          await tester.ensureVisible(find.text('Validar selector'));
          await tester.tap(find.text('Validar selector'));
          await tester.pumpAndSettle();
          expect(find.text('Selecciona un sector válido.'), findsOneWidget);

          // Foco programático conservado.
          focusNode.requestFocus();
          await tester.pump();
          expect(focusNode.hasFocus, isTrue);

          // Seleccionar opción larga y validar nuevamente.
          await tester.ensureVisible(dropdownFinder);
          await tester.tap(dropdownFinder);
          await tester.pumpAndSettle();
          await tester.tap(find.text(longOptionLabel).last);
          await tester.pumpAndSettle();
          expect(selectedValue, 1);

          await tester.ensureVisible(find.text('Validar selector'));
          await tester.tap(find.text('Validar selector'));
          await tester.pumpAndSettle();
          expect(find.text('Selecciona un sector válido.'), findsNothing);

          // Estado deshabilitado conserva valor seleccionado y bloquea interacción.
          expect(find.text('Mediana empresa'), findsOneWidget);
          final disabledDropdown = tester.widget<DropdownButtonFormField<int?>>(
            find.descendant(
              of: find.byKey(const ValueKey('disabled_select')),
              matching: find.byType(DropdownButtonFormField<int?>),
            ),
          );
          expect(disabledDropdown.onChanged, isNull);
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'HU-076 T01: AsgSelectField<T> mantiene altura compacta (>=48 dp y <=58 dp) a escala 1.0x sin inflado por padding',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        int? selected;
        bool compact = false;
        late StateSetter updateHarness;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAsgTheme(),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(AsgSpacing.lg),
                child: StatefulBuilder(
                  builder: (context, setState) {
                    updateHarness = setState;
                    return AsgSelectField<int?>(
                      key: const ValueKey('compact_select'),
                      compact: compact,
                      label: 'Estado',
                      value: selected,
                      items: const [
                        DropdownMenuItem<int?>(
                          value: null,
                          child: Text('Todos los estados'),
                        ),
                        DropdownMenuItem<int?>(
                          value: 1,
                          child: Text('En progreso'),
                        ),
                      ],
                      onChanged: (v) => setState(() => selected = v),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final dropdownFinder = find.descendant(
          of: find.byKey(const ValueKey('compact_select')),
          matching: find.byType(DropdownButtonFormField<int?>),
        );

        final standardSize = tester.getSize(dropdownFinder);
        expect(
          standardSize.height,
          greaterThan(58.0),
          reason: 'La variante institucional conserva su altura original',
        );

        updateHarness(() => compact = true);
        await tester.pumpAndSettle();

        final size = tester.getSize(dropdownFinder);
        expect(size.height, lessThan(standardSize.height));
        expect(
          size.height,
          greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
        );
        expect(
          size.height,
          lessThanOrEqualTo(58.0),
          reason:
              'AsgSelectField a 1.0x no debe inflarse a ~72 dp por padding redundante',
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
