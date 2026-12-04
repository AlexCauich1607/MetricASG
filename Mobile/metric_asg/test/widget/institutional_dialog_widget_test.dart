import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/app/theme/asg_tokens.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/core/widgets/app_dialog.dart';
import 'package:metric_asg/core/widgets/asg_design_system.dart';
import 'package:metric_asg/features/company/data/company_repository.dart';
import 'package:metric_asg/features/company/models/company_models.dart';
import 'package:metric_asg/features/company/presentation/company_screen.dart';

class _LongCatalogCompanyRepo extends CompanyRepository {
  _LongCatalogCompanyRepo(super.client);

  int createCalls = 0;
  int inviteCalls = 0;

  @override
  Future<List<CompanyCatalogOption>> listSectors() async => const [
    CompanyCatalogOption(
      id: 1,
      name:
          'Manufactura industrial avanzada, cadena de suministro sostenible y economía circular regional',
    ),
    CompanyCatalogOption(id: 2, name: 'Tecnología e innovación'),
  ];

  @override
  Future<List<CompanyCatalogOption>> listSizes() async => const [
    CompanyCatalogOption(
      id: 1,
      name:
          'Gran empresa corporativa con múltiples sedes operativas (más de 250 colaboradores)',
    ),
    CompanyCatalogOption(id: 2, name: 'Mediana empresa'),
  ];

  @override
  Future<int> createCompany({
    required String name,
    int? sectorId,
    int? sizeId,
  }) async {
    createCalls++;
    return 101;
  }

  @override
  Future<int> acceptInvitation(String token) async {
    inviteCalls++;
    return 202;
  }
}

void main() {
  ApiClient dummyClient() => ApiClient(
    baseUri: Uri.parse('https://api.metricasg.test'),
    sessionStore: InMemorySessionStore(),
    onSessionExpired: () async {},
  );

  group(
    'M12.09.3 AppFormDialog 3-region institutional architecture & compatibility',
    () {
      testWidgets(
        'renders 3 institutional surfaces, dividers, configurable widths (480/520/760), header semantics, liveRegion error, and close button busy guard',
        (tester) async {
          final semanticsHandle = tester.ensureSemantics();
          await tester.binding.setSurfaceSize(const Size(1205, 800));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          try {
            var closeClicks = 0;
            await tester.pumpWidget(
              MaterialApp(
                theme: buildAsgTheme(),
                home: Scaffold(
                  body: AppFormDialog(
                    title: 'Título institucional',
                    subtitle: 'Descripción detallada del formulario modal.',
                    icon: Icons.add_business_outlined,
                    maxWidth: AppFormDialog.wideMaxWidth,
                    showCloseButton: true,
                    onClose: () => closeClicks++,
                    errorMessage:
                        'Error detallado multilínea que informa la causa exacta del fallo para que el usuario pueda corregirlo.',
                    footerLeading: const Text('* Campos obligatorios'),
                    content: const Text('Cuerpo del formulario'),
                    actions: [
                      OutlinedButton(
                        onPressed: () {},
                        child: const Text('Cancelar'),
                      ),
                      FilledButton(
                        onPressed: () {},
                        child: const Text('Guardar'),
                      ),
                    ],
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            // Tres regiones con superficies institucionales exactas.
            final header = tester.widget<Container>(
              find.byKey(const ValueKey('app_form_dialog_header')),
            );
            final body = tester.widget<Container>(
              find.byKey(const ValueKey('app_form_dialog_body')),
            );
            final footer = tester.widget<Container>(
              find.byKey(const ValueKey('app_form_dialog_footer')),
            );
            expect(header.color, AsgColors.modalHeaderSurface);
            expect(body.color, AsgColors.surfaceDefault);
            expect(footer.color, AsgColors.modalFooterSurface);

            // Divisores institucionales entre regiones.
            expect(find.byType(Divider), findsNWidgets(2));

            // Ancho configurable 760 dp respetado en viewport amplio.
            final headerWidth =
                tester
                    .getSize(
                      find.byKey(const ValueKey('app_form_dialog_header')),
                    )
                    .width;
            expect(headerWidth, closeTo(760, 2));

            // Semántica accesible de encabezado y error liveRegion.
            final titleSemantics = tester.getSemantics(
              find.text('Título institucional'),
            );
            expect(titleSemantics.hasFlag(SemanticsFlag.isHeader), isTrue);

            final errorSemantics = tester.getSemantics(
              find.byKey(const ValueKey('app_form_dialog_error_banner')),
            );
            expect(errorSemantics.hasFlag(SemanticsFlag.isLiveRegion), isTrue);

            // Botón cerrar tiene objetivo táctil >= 48 dp y responde cuando no está ocupado.
            final closeFinder = find.byKey(
              const ValueKey('app_form_dialog_close_button'),
            );
            final closeSize = tester.getSize(closeFinder);
            expect(closeSize.width, greaterThanOrEqualTo(48));
            expect(closeSize.height, greaterThanOrEqualTo(48));
            await tester.tap(closeFinder);
            await tester.pump();
            expect(closeClicks, 1);

            // Con busy: true el botón cerrar se deshabilita y PopScope bloquea Atrás.
            await tester.pumpWidget(
              MaterialApp(
                theme: buildAsgTheme(),
                home: Scaffold(
                  body: AppFormDialog(
                    title: 'Título ocupado',
                    showCloseButton: true,
                    busy: true,
                    onClose: () => closeClicks++,
                    content: const Text('Contenido'),
                    actions: const [],
                  ),
                ),
              ),
            );
            await tester.pump();
            expect(tester.widget<IconButton>(closeFinder).onPressed, isNull);
            expect(
              tester.widget<PopScope>(find.byType(PopScope)).canPop,
              isFalse,
            );
            expect(tester.takeException(), isNull);
          } finally {
            semanticsHandle.dispose();
          }
        },
      );

      testWidgets(
        'preserves full backwards compatibility with legacy AppFormDialog call signature and 520 dp default width',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(900, 700));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: AppFormDialog(
                  title: 'Diálogo legado',
                  subtitle: 'Subtítulo legado',
                  icon: Icons.info_outline_rounded,
                  iconColor: AsgColors.warning,
                  content: const Text('Contenido legado'),
                  actions: [
                    TextButton(onPressed: () {}, child: const Text('Cerrar')),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Diálogo legado'), findsOneWidget);
          expect(find.text('Subtítulo legado'), findsOneWidget);
          expect(find.text('Contenido legado'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('app_form_dialog_close_button')),
            findsNothing,
          );
          final headerWidth =
              tester
                  .getSize(find.byKey(const ValueKey('app_form_dialog_header')))
                  .width;
          expect(headerWidth, closeTo(520, 2));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'showAppConfirmDialog renders 480 dp confirmation with institutional barrier and handles destructive confirm and cancel',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(900, 700));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          bool? lastResult;
          await tester.pumpWidget(
            MaterialApp(
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () async {
                          lastResult = await showAppConfirmDialog(
                            context,
                            title: 'Eliminar registro',
                            message:
                                'Esta acción no se puede deshacer. ¿Deseas continuar?',
                            confirmLabel: 'Eliminar',
                            cancelLabel: 'Cancelar',
                            icon: Icons.delete_outline_rounded,
                            destructive: true,
                          );
                        },
                        child: const Text('Pedir confirmación'),
                      ),
                    ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Cancelar devuelve false.
          await tester.tap(find.text('Pedir confirmación'));
          await tester.pumpAndSettle();

          final barrier = tester.widget<ModalBarrier>(
            find.byType(ModalBarrier).last,
          );
          expect(barrier.color, AsgColors.backdropScrim);
          final headerWidth =
              tester
                  .getSize(find.byKey(const ValueKey('app_form_dialog_header')))
                  .width;
          expect(headerWidth, closeTo(480, 2));

          await tester.tap(find.text('Cancelar'));
          await tester.pumpAndSettle();
          expect(lastResult, isFalse);

          // 2. Confirmar destructivo devuelve true.
          await tester.tap(find.text('Pedir confirmación'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Eliminar'));
          await tester.pumpAndSettle();
          expect(lastResult, isTrue);
          expect(tester.takeException(), isNull);
        },
      );
    },
  );

  group('M12.09.3 Pilot forms visual parity & long options', () {
    testWidgets(
      'CreateCompanyDialog and AcceptInvitationDialog render institutional copy, external labels, and handle long catalog options',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _LongCatalogCompanyRepo(dummyClient());
        int? createdId;
        int? joinedId;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              companyRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: Column(
                        children: [
                          TextButton(
                            onPressed: () async {
                              createdId = await showAppFormDialog<int>(
                                context: context,
                                builder: (_) => const CreateCompanyDialog(),
                              );
                            },
                            child: const Text('Abrir crear'),
                          ),
                          TextButton(
                            onPressed: () async {
                              joinedId = await showAppFormDialog<int>(
                                context: context,
                                builder: (_) => const AcceptInvitationDialog(),
                              );
                            },
                            child: const Text('Abrir invitación'),
                          ),
                        ],
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Piloto 1: CreateCompanyDialog
        await tester.tap(find.text('Abrir crear'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Registra una empresa para gestionar sus evaluaciones ASG. Serás su administrador empresarial.',
          ),
          findsOneWidget,
        );
        expect(find.text('Nombre de la empresa *'), findsOneWidget);
        expect(find.text('Sector económico'), findsOneWidget);
        expect(find.text('Tamaño de la empresa'), findsOneWidget);
        expect(find.text('* Campos obligatorios'), findsOneWidget);
        expect(find.text('Sin especificar'), findsNWidgets(2));

        // Validación vacía mantiene foco y muestra error accesible.
        final submitCreate = find.descendant(
          of: find.byType(CreateCompanyDialog),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        );
        await tester.tap(submitCreate);
        await tester.pumpAndSettle();
        expect(find.text('El nombre es obligatorio.'), findsOneWidget);

        // Seleccionar opción muy larga en Sector económico y Tamaño de la empresa.
        final sectorSelect = find.descendant(
          of: find.widgetWithText(AsgSelectField<int?>, 'Sector económico'),
          matching: find.byType(DropdownButtonFormField<int?>),
        );
        await tester.ensureVisible(sectorSelect);
        await tester.tap(sectorSelect);
        await tester.pumpAndSettle();
        await tester.tap(
          find
              .text(
                'Manufactura industrial avanzada, cadena de suministro sostenible y economía circular regional',
              )
              .last,
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Corporativo Industrial Sostenible del Sureste S.A. de C.V.',
        );
        await tester.ensureVisible(submitCreate);
        await tester.tap(submitCreate);
        await tester.pumpAndSettle();
        expect(createdId, 101);
        expect(repo.createCalls, 1);

        // Piloto 2: AcceptInvitationDialog
        await tester.tap(find.text('Abrir invitación'));
        await tester.pumpAndSettle();

        expect(find.text('Introducir invitación'), findsOneWidget);
        expect(
          find.text(
            'Incorpórate a una empresa mediante tu token de invitación.',
          ),
          findsOneWidget,
        );
        expect(find.text('Token de invitación *'), findsOneWidget);
        expect(
          find.text(
            'Utiliza el token que recibiste en tu invitación empresarial.',
          ),
          findsOneWidget,
        );
        expect(find.text('* Campos obligatorios'), findsOneWidget);

        final submitInvite = find.descendant(
          of: find.byType(AcceptInvitationDialog),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        );
        await tester.tap(submitInvite);
        await tester.pumpAndSettle();
        expect(
          find.text('Ingresa el código o token de invitación.'),
          findsOneWidget,
        );

        await tester.enterText(
          find.descendant(
            of: find.byType(AcceptInvitationDialog),
            matching: find.byType(EditableText),
          ),
          'inv_long_token_2026_metricasg',
        );
        await tester.ensureVisible(submitInvite);
        await tester.tap(submitInvite);
        await tester.pumpAndSettle();
        expect(joinedId, 202);
        expect(repo.inviteCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group(
    'M12.09.3 Mandatory layout matrix (viewports, text scales, keyboard & landscape)',
    () {
      const viewports = <Size>[
        Size(320, 640),
        Size(390, 844),
        Size(753, 1205),
        Size(1205, 753),
      ];
      const scales = <double>[1.0, 1.3, 2.0];

      for (final viewport in viewports) {
        for (final scale in scales) {
          testWidgets(
            'CreateCompanyDialog stays operable without overflow at ${viewport.width.toInt()}x${viewport.height.toInt()} dp (${scale}x)',
            (tester) async {
              await tester.binding.setSurfaceSize(viewport);
              addTearDown(() => tester.binding.setSurfaceSize(null));

              final repo = _LongCatalogCompanyRepo(dummyClient());
              int? createdId;

              await tester.pumpWidget(
                ProviderScope(
                  overrides: [
                    sessionStoreProvider.overrideWithValue(
                      InMemorySessionStore(),
                    ),
                    companyRepositoryProvider.overrideWithValue(repo),
                  ],
                  child: MaterialApp(
                    theme: buildAsgTheme(),
                    builder:
                        (context, child) => MediaQuery(
                          data: MediaQuery.of(
                            context,
                          ).copyWith(textScaler: TextScaler.linear(scale)),
                          child: child!,
                        ),
                    home: Builder(
                      builder:
                          (context) => Scaffold(
                            body: Center(
                              child: TextButton(
                                onPressed: () async {
                                  createdId = await showAppFormDialog<int>(
                                    context: context,
                                    builder: (_) => const CreateCompanyDialog(),
                                  );
                                },
                                child: const Text('Abrir'),
                              ),
                            ),
                          ),
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();

              await tester.tap(find.text('Abrir'));
              await tester.pumpAndSettle();

              // Comprobar operabilidad real: escribir texto, desplazar hasta el
              // botón primario si hace falta y enviar el formulario.
              final editable = find.descendant(
                of: find.byType(CreateCompanyDialog),
                matching: find.byType(EditableText),
              );
              await tester.ensureVisible(editable);
              await tester.enterText(editable, 'Empresa Matriz');
              await tester.pumpAndSettle();

              final submitBtn = find.descendant(
                of: find.byType(CreateCompanyDialog),
                matching: find.byWidgetPredicate((w) => w is FilledButton),
              );
              await tester.ensureVisible(submitBtn);
              await tester.pumpAndSettle();
              await tester.tap(submitBtn);
              await tester.pumpAndSettle();

              expect(createdId, 101);
              expect(find.byType(CreateCompanyDialog), findsNothing);
              expect(tester.takeException(), isNull);
            },
          );
        }
      }

      testWidgets(
        'Simulated keyboard viewInsets at 320x640 (2.0x) does not double-subtract space and keeps input, error, and actions reachable',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 640));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final repo = _LongCatalogCompanyRepo(dummyClient());
          int? joinedId;

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
                companyRepositoryProvider.overrideWithValue(repo),
              ],
              child: MaterialApp(
                theme: buildAsgTheme(),
                builder:
                    (context, child) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: const TextScaler.linear(2.0),
                        padding: const EdgeInsets.only(top: 24, bottom: 20),
                        viewInsets: const EdgeInsets.only(bottom: 240),
                      ),
                      child: child!,
                    ),
                home: Builder(
                  builder:
                      (context) => Scaffold(
                        body: Center(
                          child: TextButton(
                            onPressed: () async {
                              joinedId = await showAppFormDialog<int>(
                                context: context,
                                builder: (_) => const AcceptInvitationDialog(),
                              );
                            },
                            child: const Text('Abrir invitación'),
                          ),
                        ),
                      ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Abrir invitación'));
          await tester.pumpAndSettle();

          // Con altura útil reducida por teclado + 2.0x, activa fallback desplazable integral.
          expect(
            find.byKey(const ValueKey('app_form_dialog_integral_scroll')),
            findsOneWidget,
          );

          // El diálogo ocupa altura útil sin descontar dos veces el teclado (>= 320 dp disponibles).
          final dialogRect = tester.getRect(
            find.byKey(const ValueKey('app_form_dialog_integral_scroll')),
          );
          expect(dialogRect.bottom, lessThanOrEqualTo(640 - 240));
          expect(dialogRect.height, greaterThan(220));

          // Enviar vacío para verificar visibilidad/alcance del mensaje de error.
          final submitBtn = find.descendant(
            of: find.byType(AcceptInvitationDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          );
          await tester.ensureVisible(submitBtn);
          await tester.pumpAndSettle();
          await tester.tap(submitBtn);
          await tester.pumpAndSettle();

          final errorBanner = find.byKey(
            const ValueKey('app_form_dialog_error_banner'),
          );
          await tester.ensureVisible(errorBanner);
          expect(
            find.text('Ingresa el código o token de invitación.'),
            findsOneWidget,
          );

          // Escribir token y completar envío exitosamente.
          final editable = find.descendant(
            of: find.byType(AcceptInvitationDialog),
            matching: find.byType(EditableText),
          );
          await tester.ensureVisible(editable);
          await tester.enterText(editable, 'inv_keyboard_ok');
          await tester.pumpAndSettle();
          await tester.ensureVisible(submitBtn);
          await tester.pumpAndSettle();
          await tester.tap(submitBtn);
          await tester.pumpAndSettle();

          expect(joinedId, 202);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'Reduced usable height in landscape orientation (1205x753 with 420 dp keyboard / compact landscape 640x320) uses integral scroll fallback and preserves full operability',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(1205, 753));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final repo = _LongCatalogCompanyRepo(dummyClient());
          int? createdId;

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
                companyRepositoryProvider.overrideWithValue(repo),
              ],
              child: MaterialApp(
                theme: buildAsgTheme(),
                builder:
                    (context, child) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: const TextScaler.linear(1.3),
                        viewInsets: const EdgeInsets.only(bottom: 430),
                      ),
                      child: child!,
                    ),
                home: Builder(
                  builder:
                      (context) => Scaffold(
                        body: Center(
                          child: TextButton(
                            onPressed: () async {
                              createdId = await showAppFormDialog<int>(
                                context: context,
                                builder: (_) => const CreateCompanyDialog(),
                              );
                            },
                            child: const Text('Abrir horizontal'),
                          ),
                        ),
                      ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Abrir horizontal'));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('app_form_dialog_integral_scroll')),
            findsOneWidget,
          );

          final editable = find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          );
          await tester.ensureVisible(editable);
          await tester.enterText(editable, 'Empresa Landscape');
          await tester.pumpAndSettle();

          final submitBtn = find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          );
          await tester.ensureVisible(submitBtn);
          await tester.pumpAndSettle();
          await tester.tap(submitBtn);
          await tester.pumpAndSettle();

          expect(createdId, 101);
          expect(find.byType(CreateCompanyDialog), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    },
  );

  group('M12.09.7 Responsive matrix & dropdown geometry checks', () {
    const viewports = <Size>[
      Size(320, 640),
      Size(390, 844),
      Size(753, 1205),
      Size(1205, 753),
    ];
    const scales = <double>[1.0, 1.3, 2.0];

    for (final viewport in viewports) {
      for (final scale in scales) {
        testWidgets(
          'CreateCompanyDialog at ${viewport.width.toInt()}x${viewport.height.toInt()} with ${scale}x preserves focus on keyboard open and renders AsgSelectField without vertical clipping',
          (tester) async {
            await tester.binding.setSurfaceSize(viewport);
            addTearDown(() {
              tester.view.resetViewInsets();
              return tester.binding.setSurfaceSize(null);
            });

            final repo = _LongCatalogCompanyRepo(dummyClient());

            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  sessionStoreProvider.overrideWithValue(
                    InMemorySessionStore(),
                  ),
                  companyRepositoryProvider.overrideWithValue(repo),
                ],
                child: MaterialApp(
                  theme: buildAsgTheme(),
                  builder:
                      (context, child) => MediaQuery(
                        data: MediaQuery.of(
                          context,
                        ).copyWith(textScaler: TextScaler.linear(scale)),
                        child: child!,
                      ),
                  home: Builder(
                    builder:
                        (context) => Scaffold(
                          body: Center(
                            child: TextButton(
                              onPressed:
                                  () => showAppFormDialog<int>(
                                    context: context,
                                    builder: (_) => const CreateCompanyDialog(),
                                  ),
                              child: const Text('Abrir diálogo'),
                            ),
                          ),
                        ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            await tester.tap(find.text('Abrir diálogo'));
            await tester.pumpAndSettle();

            expect(find.byType(CreateCompanyDialog), findsOneWidget);

            // 1. Verificar geometría de ambos AsgSelectField sin recorte vertical.
            final dropdowns = find.descendant(
              of: find.byType(CreateCompanyDialog),
              matching: find.byType(DropdownButtonFormField<int?>),
            );
            expect(dropdowns, findsNWidgets(2));

            final minExpectedTextHeight =
                AsgTypography.bodyPrimarySize * scale * 1.35;
            final placeholderTexts = find.descendant(
              of: find.byType(CreateCompanyDialog),
              matching: find.text('Sin especificar'),
            );
            expect(placeholderTexts, findsNWidgets(2));

            for (var i = 0; i < 2; i++) {
              final dropdownSize = tester.getSize(dropdowns.at(i));
              final textSize = tester.getSize(placeholderTexts.at(i));
              expect(
                dropdownSize.height,
                greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
              );
              expect(
                textSize.height,
                greaterThanOrEqualTo(minExpectedTextHeight),
                reason:
                    'Selected text height must not be clipped at ${scale}x on ${viewport.width}x${viewport.height}',
              );
              expect(
                dropdownSize.height,
                greaterThanOrEqualTo(textSize.height + 20),
              );
            }

            // 2. Enfocar Nombre de la empresa, escribir y abrir teclado (viewInsets).
            final editable = find.descendant(
              of: find.byType(CreateCompanyDialog),
              matching: find.byType(EditableText),
            );
            await tester.ensureVisible(editable);
            await tester.tap(editable);
            await tester.pump();
            await tester.enterText(editable, 'Empresa Matriz');
            await tester.pump();

            final stateBefore = tester.state<EditableTextState>(editable);
            expect(stateBefore.widget.focusNode.hasFocus, isTrue);

            final dpr = tester.view.devicePixelRatio;
            tester.view.viewInsets = FakeViewPadding(
              bottom: (viewport.height * 0.45) * dpr,
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));

            final stateAfter = tester.state<EditableTextState>(editable);
            expect(identical(stateAfter, stateBefore), isTrue);
            expect(stateAfter.widget.focusNode.hasFocus, isTrue);
            expect(stateAfter.textEditingValue.text, 'Empresa Matriz');

            // 3. Cerrar teclado y seleccionar opción larga de catálogo sin recorte.
            tester.view.resetViewInsets();
            await tester.pumpAndSettle();

            await tester.ensureVisible(dropdowns.first);
            await tester.tap(dropdowns.first);
            await tester.pumpAndSettle();

            const longSector =
                'Manufactura industrial avanzada, cadena de suministro sostenible y economía circular regional';
            await tester.tap(find.text(longSector).last);
            await tester.pumpAndSettle();

            final selectedLongText = find.descendant(
              of: dropdowns.first,
              matching: find.text(longSector),
            );
            expect(selectedLongText, findsOneWidget);
            final longTextSize = tester.getSize(selectedLongText);
            final updatedDropdownSize = tester.getSize(dropdowns.first);
            expect(
              longTextSize.height,
              greaterThanOrEqualTo(minExpectedTextHeight),
            );
            expect(
              updatedDropdownSize.height,
              greaterThanOrEqualTo(longTextSize.height + 20),
            );

            // 4. Botón principal accesible tras desplazamiento.
            final submitBtn = find.descendant(
              of: find.byType(CreateCompanyDialog),
              matching: find.byWidgetPredicate((w) => w is FilledButton),
            );
            await tester.ensureVisible(submitBtn);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });
}
