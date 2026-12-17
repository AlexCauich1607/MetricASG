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
