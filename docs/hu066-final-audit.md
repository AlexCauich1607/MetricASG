# HU-066 — Auditoría final y estabilización

## 1. Identificación

- Fecha: 01/12/2026.
- Proyecto: MetricASG.
- Rama: `chore/HU-066-final-audit`.
- Línea base: `368d850`.
- Revisión funcional validada: `fb56a4e`.
- Estado: validación local aprobada; integración CI pendiente.

## 2. Objetivo y alcance

Consolidar la modernización del frontend mediante verificaciones responsive, accesibilidad, navegación, regresión funcional, integridad de exportaciones y documentación de incidencias. Se preservaron la arquitectura Angular, lógica de negocio Backend, restricciones empresariales, resultados históricos y motor de reportes. No se introdujeron migraciones.

## 3. Trazabilidad

| Tarea | Resultado | Commit |
|---|---|---|
| T01. Responsive y navegación global | Aprobada | `01dc0cc` |
| T02. Accesibilidad | Aprobada con limitaciones | `ca7209a` |
| T03. Regresión funcional | Aprobada | `bdb7633` |
| T04. PDF, CSV, XLSX y reportes | Aprobada con limitaciones | `fb56a4e` |
| T05. Documentación y estabilización | Validación local aprobada | Commit documental de cierre |

## 4. Evidencia automatizada

| Suite | Casos aprobados |
|---|---:|
| Backend funcional | 1353 |
| Backend PDF y reportes | 404 |
| Frontend unitarias | 1598 |
| Frontend E2E | 84 |
| Total | 3439 |

El total no duplica ejecuciones anteriores de los mismos casos. Backend: suites complementarias en Docker y PostgreSQL 15 aislados, sin datos de la base habitual. Frontend: build de producción, Karma y Playwright consolidados sobre `fb56a4e`, todos con código de salida 0. Duraciones respectivas: 39.10, 97.67 y 388.89 segundos.

### Responsive y navegación

19 rutas × seis resoluciones: 114 combinaciones sin desbordamiento. Seis comprobaciones manuales satisfactorias reportadas. Cobertura de selector empresarial, navegación global e interna, redirecciones, permisos y bloqueo durante evaluación. Véase [matriz responsive](../Frontend/metric-asg/docs/responsive-test-matrix.md).

### Accesibilidad

38 auditorías axe a 390 y 1440 px: 98 ocurrencias iniciales de reglas infringidas y cero finales. Persisten 239 ocurrencias de nodos indeterminados en 35 auditorías. Siete comprobaciones manuales satisfactorias reportadas. Se corrigieron etiquetas, nombres accesibles, contraste confirmado, jerarquía de encabezados, landmarks, listas de descripción, navegación e idioma. Se incorporó @axe-core/playwright como dependencia de desarrollo. No se declara conformidad integral WCAG 2.2 AA.

### Regresión funcional

Se verificaron roles, guards, aislamiento empresarial, evaluaciones, metodologías, resultados, recomendaciones IA, planes de mejora, miembros, invitaciones y notificaciones. Se incorporaron seis pruebas unitarias del contrato HTTP de NotificationService. Los proveedores externos reales no formaron parte de la regresión aislada.

## 5. Exportaciones

404 casos Backend aprobados; ocho comprobaciones manuales satisfactorias reportadas; siete archivos reales revisados; 174 celdas comparadas entre CSV y XLSX (encabezados incluidos), sin discrepancias; 22 páginas PDF inspeccionadas; correspondencia del historial y plan de mejora con PDF.

La comparativa CSV/XLSX utilizó un par distinto del PDF. Se verificó consistencia independiente respecto al historial, no equivalencia directa del mismo par. Los archivos empresariales no deben versionarse.

### Integridad institucional

La primera ejecución obtuvo 401/404. Los tres fallos se debieron a conversión LF a CRLF de `Backend/app/reports/styles/corporate.css` durante el snapshot Git. Se incorporó una regla específica en `.gitattributes`, sin modificar el CSS ni sus hashes esperados.

- Tamaño: 28720 bytes; 1476 LF; 0 CRLF.
- SHA-256: `2b1db1139a48258dc2480a183069b8868425a47d909631f194c7daf86adda0f2`.
- Revalidación: 3/3; integridad binaria del archivo exportado desde el commit aprobada.

## 6. Compilación y rendimiento

| Indicador | Resultado |
|---|---:|
| Bundle inicial | 867.62 kB |
| Transferencia inicial estimada | 186.36 kB |
| Advertencia / error inicial | 500 kB / 1 MB |
| Advertencias de presupuesto inicial | 1 |
| Advertencias de estilos | 53 |
| Advertencias no ESM | 17 |
| Total de advertencias | 71 |
| Errores de compilación | 0 |

Presupuestos Angular intactos. Ambits (7.94 kB) y User Home (7.93 kB) próximos al límite de 8 kB por componente. La transferencia estimada no equivale a rendimiento medido en producción. La permanencia del generador PDF anterior y dependencias jsPDF/html2canvas requiere revisión independiente antes de retirarlas.

## 7. Incidencias residuales

| ID | Prioridad | Hallazgo | Acción posterior |
|---|---|---|---|
| AUD-01 | Media | Relaciones ORM superpuestas | Revisar consistencia de escritura y relaciones |
| AUD-02 | Media local | Scheduler detenido, exit 137 | Diagnosticar terminación y validar despliegue |
| AUD-03 | Baja | Query.get obsoleto | Migrar a APIs SQLAlchemy vigentes |
| AUD-04 | Baja | APIs Pydantic obsoletas | Actualizar configuración y serialización |
| AUD-05 | Baja | API Starlette/AnyIO obsoleta | Revisar compatibilidad |
| AUD-06 | Baja | Icono metrics no registrado durante pruebas | Revisar entorno unitario |
| AUD-07 | Baja | NG0956, seguimiento por identidad | Identificar colección y clave estable |
| AUD-08 | Baja | Condicional duplicado en navbar | Simplificar de forma controlada |
| AUD-09 | Media | Emisión y corte PDF en UTC | Definir contrato temporal y pruebas de frontera |
| AUD-10 | Baja | Descripción incompleta del dato exportado | Revisar origen y calidad del dato |
| AUD-11 | Media | Bundle inicial supera advertencia | Analizar composición y carga diferida |
| AUD-12 | Media | 53 advertencias de estilos | Reducir duplicación y revisar estilos compartidos |
| AUD-13 | Media | 17 advertencias no ESM | Revisar dependencias y generador PDF anterior |

La regresión funcional registró 636 advertencias: 627 Query.get, 6 Pydantic, 2 relaciones ORM superpuestas y 1 Starlette/AnyIO. La ejecución inicial de reportes registró 86 adicionales. No se ocultaron advertencias ni se actualizaron dependencias fuera del alcance.

### Disponibilidad operativa

API y PostgreSQL activos. Mailpit detenido (exit 0); scheduler detenido (exit 137, OOMKilled=false). Causa no determinada. Política de reinicio unless-stopped. El scheduler ejecuta trabajos al iniciar y programa las ejecuciones posteriores a las 09:00 de la zona configurada. No se reinició sobre datos habituales para evitar notificaciones o correos no previstos. La disponibilidad de scheduler, SMTP e IA real debe verificarse antes de un despliegue que dependa de estos servicios; su indisponibilidad puede ser bloqueante para ese despliegue.

### Contrato temporal

El Backend opera en UTC y el entorno local en UTC−06:00. `asg_report_service.py` obtiene la fecha de emisión mediante `datetime.now(timezone.utc)`; `presentation.py` usa `datetime.now(timezone.utc).date()` para el corte. Los recordatorios usan `settings.reminder_timezone`. La diferencia de fecha está explicada; puede afectar la clasificación de vencimientos alrededor del cambio de día. No está establecido inequívocamente que el reporte deba usar la zona de recordatorios. Definir una política explícita y pruebas de límites de día y año en una historia posterior.

## 8. Limitaciones y condiciones de cierre

- Las rutas protegidas E2E utilizan sesiones y datos simulados; Chromium y escenarios finitos.
- Axe no determina todos los contrastes. Las comprobaciones manuales fueron reportadas por el operador; no hay registro numérico exhaustivo.
- No se comparó directamente el mismo par de evaluaciones en PDF y CSV/XLSX.
- No se verificaron SMTP ni proveedores IA reales, ni disponibilidad productiva del scheduler.
- Falta CI del PR definitivo.

No se identificaron defectos críticos o altos abiertos atribuibles a HU-066 dentro de los escenarios verificados. Las incidencias residuales requieren seguimiento independiente.

## 9. Evidencias locales de referencia

- `HU066_T01_Playwright_Serial.log`
- `HU066_T01_Protected.log`
- `HU066_T01_Navigation.log`
- `HU066_T01_Final.log`
- `HU066_T02_AxeAudit.txt`
- `HU066_T02_FinalAxe.txt`
- `HU066_T02_TargetedAxe.txt`
- `HU066_T02_AdminFinal.txt`
- `HU066_T03_BackendRegression.txt`
- `HU066_T03_FrontendRegression.txt`
- `HU066_T03_NotificationTests.txt`
- `HU066_T04_BackendExports.txt`
- `HU066_T04_StylesheetIntegrity.txt`
- `HU066_T04_ExportReview.txt`
- `HU066_T05_FinalRegression.txt`
- `HU066_T05_OperationalReview.txt`

Los nombres identifican evidencias locales, no archivos versionados ni artefactos CI publicados.

## 10. Dictamen

Validación local satisfactoria dentro del alcance documentado. Integración condicionada a revisión del diff, CI aprobado, merge y sincronización de main. La aceptación de HU-066 no constituye certificación de accesibilidad ni autorización de despliegue productivo.
