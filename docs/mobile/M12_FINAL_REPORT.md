# MetricASG-Mobile — Informe final M12

## 1. Identificación

- Fecha de cierre técnico: 04/12/2026.
- Proyecto: MetricASG-Mobile.
- Rama: `feat/mobile-mvp`.
- Versión: `0.1.0+1`.
- Alcance: MVP Android demostrativo.
- Línea base de M12.14: `7fb6cf3`.

## 2. Objetivo

Consolidar la adaptación institucional de MetricASG a una aplicación
móvil Flutter, preservando las funcionalidades, contratos REST,
reglas de negocio, permisos y resultados oficiales del sistema web.

## 3. Alcance funcional

- Autenticación y registro.
- Restauración y cierre de sesión.
- Inicio y resultados empresariales.
- Selección y gestión empresarial.
- Evaluaciones y autoguardado.
- Navegación por indicadores.
- Gestión de evidencias.
- Resultados ASG.
- Evolución histórica y comparaciones.
- Benchmarking.
- Generación y consulta de informes PDF.
- Plan de mejora.
- Recomendaciones mediante IA.
- Perfil y configuración de cuenta.
- Centro de notificaciones.
- Navegación adaptativa vertical y horizontal.

No se incorporaron exportaciones CSV ni Excel al alcance móvil.

## 4. Checkpoints principales

| Historia | Checkpoint |
|---|---|
| M12.11 — Análisis ASG | `b585a3b` |
| M12.12 — Mejora continua e IA | `4afe5ba` |
| M12.13 — Autenticación, perfil y notificaciones | `7fb6cf3` |
| M12.14 — Estabilización y entrega | Commit que incorpora este informe |

## 5. Resultados de validación

| Verificación | Resultado |
|---|---|
| Regresión automatizada | 496/496 |
| Autenticación complementaria | 19/19 |
| Pruebas fallidas | 0 |
| Análisis estático | Sin errores |
| Validación física reportada | 24/24 |
| Compilación Android debug | Exitosa |
| Instalación en tablet | Exitosa |
| Integridad del APK local e instalado | Verificada |

Las pruebas complementarias de autenticación corresponden a una
configuración alternativa y no se suman a las 496 pruebas.

### Evolución de pruebas

| Historia | Pruebas aprobadas |
|---|---:|
| M12.11 | 405 |
| M12.12 | 462 |
| M12.13 | 486 |
| M12.14 | 496 |

Incremento acumulado respecto a M12.11: 91 pruebas (22.47%).

## 6. Validación física

Dispositivo: Samsung Galaxy Tab S7 FE, modelo SM-T733.

| Área | Criterios aprobados |
|---|---:|
| Autenticación y sesión | 3/3 |
| Inicio y empresa | 3/3 |
| Evaluación y evidencias | 4/4 |
| Análisis ASG | 4/4 |
| Mejora continua e IA | 5/5 |
| Perfil y notificaciones | 3/3 |
| Adaptabilidad | 2/2 |
| Total | 24/24 |

Resultados reportados por el operador durante las pruebas físicas.

## 7. Estabilización final

M12.14 incorporó correcciones focalizadas en:

- Propiedad individual de bloqueos asíncronos.
- Aislamiento mediante generación de autenticación.
- Revisión del contexto empresarial.
- Revisiones locales de evaluación.
- Serialización de operaciones de sesión.
- Persistencia empresarial y compensación de selecciones.
- Confirmaciones de cierre de sesión.
- Descarte de errores obsoletos.
- Protección frente a fallos tardíos de renovación de tokens.

Las pruebas controladas utilizan repositorios simulados y señales
explícitas de inicio de operaciones mediante Completer.

## 8. Defectos originales

- BUG-MOB-011: asociación de indicadores en acciones.
- BUG-MOB-012: procedencia e indicador en detalles.

Ambos fueron atendidos dentro de los escenarios funcionales y
contratos evaluados. Sus pruebas de regresión permanecen aprobadas.

## 9. Deuda técnica residual

| ID | Estado |
|---|---|
| DT-M12-01 | Diferido: descripción de indicadores en datos reales |
| DT-M12-02 | Diferido: altura de selectores |
| DT-M12-03 | Diferido: botón IA en dos líneas |
| DT-M12-04 | Diferido: altura del selector de indicadores |
| DT-M12-05 | Corregido: propiedad de bloqueos |
| DT-M12-06 | Corregido en escenarios probados |
| DT-M12-07 | Corregido en escenarios probados |
| DT-M12-08 | Corregido en escenarios probados |
| DT-M12-09 | Corregido: duplicación de notificaciones |
| DT-M12-10 | Corregido en cliente |
| DT-M12-11 | Corrección parcial de identidad y persistencia |
| DT-M12-12 | Corregido: confirmación de logout |
| DT-M12-13 | Cobertura parcial de navegación contextual |
| DT-M12-14 | Corregido en escenarios probados |

### Riesgos pendientes antes de producción

1. Coordinar integralmente las escrituras de SessionStorage entre
   ApiClient y AuthStateNotifier.
2. Acreditar el aislamiento cuando una renovación de tokens ya
   inició su escritura antes de un cambio de sesión.
3. Acreditar el aislamiento cuando una limpieza de almacenamiento
   se encuentra en ejecución durante una nueva autenticación.
4. Completar cobertura de navegación vinculada durante cambios de
   evaluación de recomendaciones.
5. Completar la validación de Benchmarking con un grupo real
   suficiente de empresas comparables.
6. Configurar una API HTTPS de producción.
7. Configurar firma Android de distribución.

Las pruebas aprobadas no constituyen una certificación exhaustiva
de seguridad ni ausencia de condiciones de carrera.

## 10. Entregable Android

- Archivo: MetricASG-Mobile_0.1.0_demo.apk.
- Tamaño: 221245579 bytes.
- Application ID: com.metricasg.metric_asg.
- Tipo: APK debug demostrativo.
- Android minSdk: 24.
- Android targetSdk: 35.
- API: http://127.0.0.1:8000.
- Conexión: ADB reverse tcp:8000 tcp:8000.

SHA-256:

BFDFA038217685FE1AF75E2C564B14B7B57F6E5CF21487AC22B9D8F8BC061440

El APK empaquetado coincide con el instalado y validado según
el registro de entrega generado el 04/12/2026 a las 16:59:37.

## 11. Reproducción de compilación

Desde Mobile/metric_asg:

```powershell
flutter analyze --no-pub
flutter test --no-pub --reporter expanded

flutter build apk --debug --no-pub `
    "--dart-define=API_BASE_URL=http://127.0.0.1:8000"
```

La compilación debe realizarse con las dependencias previamente
resueltas y el entorno Flutter/Android configurado.

## 12. Dictamen

El MVP cumple los criterios funcionales evaluados y dispone
de una compilación demostrativa Android validada.

La entrega no constituye una versión de producción. Los riesgos
residuales y requisitos de despliegue se mantienen documentados
para una fase posterior.

El cierre no incorpora modificaciones adicionales al Backend
ni nuevas funcionalidades fuera del alcance establecido.