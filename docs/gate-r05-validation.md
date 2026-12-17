# GATE-R05 — Registro de validación del candidato

Fecha: 16 de diciembre de 2026. Base: `7d11aac30bb2a1e0911e767cc6852b33e77b01c8`. Rama: `fix/gate-r05-frontend-design`.

Estado: candidato validado en los escenarios indicados; integración, CI del PR y autorización de producción pendientes. Los registros originales se conservan fuera del repositorio en MetricASG-GATER05-Evidencias.

## Alcance y decisiones

| Tarea | Resultado |
| --- | --- |
| T01–T03 | Rediseños descartados; interfaces originales preservadas. |
| T04 | Envío de invitaciones inline preservado; gestión en modal, búsqueda literal y filtrado previo a paginación. |
| T05 | Avatares y encuadre de fotografías. |
| T06 | Preferencias de notificaciones ajustadas. |
| T07 | Ajuste visual de administración de empresas. |
| T08 | NG0956 reproducido y atribuido a ResultsPerformanceComponent; eliminación del repetidor artificial y actualización de gráfica sin recrear canvas. |
| T09 | DEC-R05-T09 A: budgets conservados; advertencias no bloqueantes aceptadas temporalmente. |
| T10 | DEC-R05-T10 A: excepción temporal para seis vulnerabilidades moderadas de desarrollo (glob, rimraf, karma, karma-jasmine, karma-jasmine-html-reporter, @angular/build); auditoría sin dev: cero vulnerabilidades. Reevaluar al existir actualización compatible; no usar npm audit fix --force. No se extiende la excepción a producción ni a severidad alta/crítica. |
| T11 | DEC-R05-T11 A: contenido legal diferido a R07, condicionado a identidad, contacto y textos autorizados. No autoriza producción. |
| T12 | Arranque acotado por timeout y prevención de renovación recursiva. |
| T13 | APT lock con LF mediante .gitattributes, sin cambio semántico. |
| T14 | README operativo actualizado; separación Compose base/override, respaldo, migración y pruebas aisladas. |
| T15 | DEC-R05-T15 A: readiness verifica conexión y heads Alembic, sin migración automática; liveness independiente. |
| T16 | Contrato vigente de indicadores y exportaciones acreditado en suites seleccionadas; sin crear campo de descripción. |

## Evidencia ejecutada

| Registro | Resultado |
| --- | --- |
| 13_Reanudacion_Backend_T04 | 60/60 pytest, PostgreSQL aislado. |
| 14_Portabilidad_APT_T13 | LF y contenido preservados. |
| 17_Validacion_T12_T14 | 57/57 focales; solapan con regresión consolidada. |
| 21_Validacion_SCSS | 19/19 consumidores Sass compilados. |
| 23_Validacion_T15 | 9/9 pytest HTTP. |
| 24_B2_1_Readiness | PostgreSQL real aislado, head d1e2f3a4b5c6, HTTP 200 en health y readiness. |
| 25_B2_2_Frontend | 609/609 Karma, 27 suites. |
| 26_Diagnostico_NG0956 | Reproducción atribuida, 609/609 repetidas; 27 archivos restaurados. |
| 27_Validacion_T08 | 133/133 focales, cero NG0956 observadas; solapamiento con las 609, no sumar íntegramente. |
| 28_B2_4_Final | Build producción exit 0, 957.14 kB inicial, 198.83 kB transferencia estimada, chunk resultados 98.52 kB, CSS modal 7.39 kB; sin elevar budgets. |
| 29_B2_5_E2E + 30_B25_Fuentes | 61/62 casos distintos aprobados, 1 conectado omitido; fallo inicial de puerto fijo corregido; 2/2 fuentes sobre artefacto productivo. |
| 31_B26_Backend_T16 | 61/61 pytest; identidad, guarda y esquema verificados. |
| 33_B27_Startup | 4/4 E2E sobre artefacto productivo: 503, conexión rechazada, timeout, perfil 401. Login interactivo en 946, 675, 11042 y 586 ms respectivamente. Una renovación por caso. |
| 34_Guardas_Finales | 41/41 SHA-256 verificados antes del cierre documental; diff --check 0; temporales 0; LF confirmado. |

No se suman ejecuciones repetidas ni pruebas focales solapadas. Las pruebas Backend se ejecutaron en infraestructura aislada, no contra datos habituales. La revisión de capturas responsive reutilizó una muestra de empresa, miembros, usuarios administrativos, información de empresas y resultados en 320, 768 y 1440 px; no constituye comparación pixel a pixel ni revisión completa de todos los estados.

## Limitaciones y seguimiento

- Una prueba conectada OBS-R02-B2-01 omitida por requerir Backend y credenciales de integración; no se acredita ni se fuerza contra datos habituales.
- Las suites conectadas HU-077/HU-079 no se ejecutaron en esta intervención. Se mantienen las aprobaciones visuales previas de T04–T07; no se dispone de captura final del modal abierto ni de preferencias de notificaciones abiertas después de la optimización Sass. Comprobación visual dirigida pendiente; no afirmar nueva aprobación de esos estados.
- Las pruebas de arranque simulan transporte en navegador real; no incluyen apagado físico de servicios ni contención real entre pestañas. No equivalen a despliegue productivo.
- Karma registró dos 404 de fuentes en su servidor; Playwright confirmó entrega de fuentes locales en el artefacto de producción. No se cambió infraestructura Karma.
- No se recuperó stats.json. Las métricas proceden del log de compilación. Advertencias CSS y npm dev sujetas a las decisiones anteriores.
- Las verificaciones axe automatizadas no constituyen certificación WCAG; existen comprobaciones incompletas.
- El candidato no introduce migraciones, modificaciones Docker/Compose, dependencias ni cambios móviles. El entorno habitual no fue objeto de esta validación ni fue actualizado con este candidato.
- Integración a main, CI, revisión visual residual, cierre de documentación de planificación y autorización de producción quedan pendientes de su evidencia correspondiente.

## B3.3-B3.4 - Complementary validation

Validation date: 2026-12-17.

### Scope

- Approved institutional UI refinements.
- Administrative company directory and company details.
- Dashboard loading skeletons and notification presentation.
- Company membership role changes and voluntary departure.
- Last active administrator protection and concurrent role changes.
- Login and registration validation and feedback.
- Password composition parity across Backend, Web and Flutter.
- Preservation of historical login credentials.
- Focused CSS optimization without increasing Angular budgets.

### Decisions

- DEC-R05-V01 through V10: approved visual decisions.
- DEC-R05-F01: company membership role management.
- DEC-R05-F02: authentication interaction refinements.
- DEC-R05-F03: new-password composition requirements.
- DEC-R05-T09: preserve Angular budget thresholds.
- DEC-R05-T10: temporary exception for six moderate development dependency findings identified during the earlier audit.
- DEC-R05-T11: legal identity and privacy work deferred to GATE-R07.

### Complementary regression

| Validation | Result |
|---|---|
| Backend functional regression | 163/163 passed |
| Real PostgreSQL role concurrency | 2/2 passed |
| Initial focused Web regression | 168/171 passed |
| Corrective Web regression | 54/54 passed |
| Post-CSS optimization regression | 56/56 passed |
| Flutter complete regression | 533/533 passed |
| Flutter static analysis | No issues found |
| Android debug build | Passed |
| Production Angular build | Passed |
| Autonomous Backend image build | Passed |
| Git diff integrity | Passed |

Repeated test executions are not counted as distinct test cases.
The three initial Web failures were corrected and revalidated.

### Production Web artifact

- Initial bundle: 959.04 kB.
- Estimated initial transfer: 199.13 kB.
- Initial budget error threshold: 1 MB.
- Component stylesheet error threshold: 8 kB.
- Missing local CSS font references: 0.
- Artifact files: 95.
- Artifact bytes: 7035754.
- Results lazy chunk: 98.52 kB.

Optimized component stylesheet sizes reported by Angular:

| Component | Final size |
|---|---:|
| Admin Companies | 7.57 kB |
| Dashboard Summary | 7.35 kB |
| Admin Dashboard | 6.86 kB |
| Admin Ambits | 6.56 kB |
| Company Members | 8.00 kB (rounded) |

All mandatory Angular budgets passed.

### Backend artifact

Local image: metricasg-api:gater05-final

Image identifier:

    sha256:390b5fb403e57d86e9d28ff5c249310e161762c36c63c803cecd96a39196a43d

Image size: 478206504 bytes.

SHA-256 correspondence between image and worktree verified for:

- app/core/password_policy.py
- app/services/company_membership_service.py
- app/controllers/company_membership_controller.py

The existing APT lock content was preserved.
No new database migration was introduced by the complementary work.

### Mobile artifact

- APK type: Android debug.
- APK size: 201274523 bytes.
- SHA-256:

      50B71910A92C5CE114E601EE921514C9891C6FCC44DCF3A5B60A10EC489742F8

- pubspec.lock preserved.
- Dependency resolution completed using the local cache.

### Visual acceptance

The project owner explicitly confirmed on 2026-12-17
that the four affected interfaces retained their approved
appearance after CSS optimization:

- Administrative companies.
- Administrative ambits.
- Administrative dashboard skeletons.
- Company members and role management.

### Residual observations

- Angular warning-level budgets remain accepted technical debt.
- Company Members stylesheet has negligible remaining budget margin.
- Karma font URL warnings persist in the test environment.
- Static production font references resolve to existing files;
  this check does not independently certify browser font rendering.
- Flutter reports available dependency updates and future Android
  x86 support removal. Neither prevented successful validation.
- The Android debug APK is not a production release artifact.
- Legal and privacy acceptance remains outside GATE-R05.
- No production deployment or migration is authorized.
- The habitual local API still uses the earlier candidate image.

### Evidence references

- 71: Backend functional regression.
- 72: Initial focused Web regression.
- 74: Corrective regression and PostgreSQL concurrency.
- 76: Flutter dependency recovery and complete regression.
- 77: Initial final-build budget failure.
- 79: CSS optimization and successful final builds.
- 80: Final integrity and artifact correspondence.
- Project conversation: post-optimization visual acceptance.

### Integration status

Complementary technical validation completed.
Official GATE-R05 closure remains conditional on successful
Git integration through the protected pull request workflow.

## B3.5 - CI reconciliation

Date: 2026-12-17.

The initial pull request validation identified outdated
Backend test-count assertions and Web registration expectations.

Backend CI inventory:

- Migration tests: 4 (unchanged).
- Unit tests: 171 (previously 167).
- General regression: 2056 (previously 2019).
- Dedicated concurrency tests: 16 (unchanged).
- Expected total: 2247.

Exact test-count assertions and zero failure, error and skip
requirements are preserved.

Web corrections:

- Registration success dialog and explicit login navigation.
- Visible disabled Next button until valid personal information.
- Accessible registration success dialog semantics.

Focused Playwright validation:

- Registration accessibility: 4/4 passed.
- Independent personal registration: 1/1 passed.

Evidence: 82, 83, 84, 85 and 86.

No CSS, dependency, database migration or budget changes.
Full remote CI acceptance remains pending.
