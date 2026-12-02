# Especificaciones por módulo y orden de implementación
## Piloto autorizado solo mediante instrucción posterior
Dashboard + shell + mínimo de componentes compartidos. Fuente Angular: `user-home`, `user-navbar`, `user-layout`, componentes `shared` que consumen. Flutter: `features/dashboard/presentation/dashboard_screen.dart`, `app/router/app_router.dart`, `core/widgets/asg_app_bar.dart`, `asg_design_system.dart`. Presentar plan de archivos, impacto global y referencias. No editar hasta autorización. Comparar 390, 753, 1205 dp con misma fixture y capturas. Usuario aprueba antes de extender.

## Bloques posteriores (no autorizados por este documento)
- Empresa: header web, datos por bloques semánticos, miembros con rol/estado, crear e introducir invitación accesibles con membresías según permisos. Mantener contexto y carga segura.
- Autodiagnóstico: periodo, progreso local vs confirmado, pregunta y opciones integradas, selección verde como web, sin fuga de madurez, índice único agrupado dinámicamente, evidencias existentes separadas de acciones, confirmación con resumen. No hardcodear 30/10. Mantener recuperación cámara y autosave.
- Análisis: encabezados exactos, tabs institucionales; resultados con hero, tarjetas y PDF independiente; barras horizontales y radar 0–10; histórico por fecha real y por ámbito; comparar dentro de evolución si se aprueba navegación, preservar acceso directo existente hasta entonces. Benchmark vacío contextual y datos agregados; IA con jerarquía y advertencia, sin inventar estructura ni contenido. BUG-MOB-009/010: corregir y probar en este bloque; no mezclarlos con piloto.
- Mejora: métricas totales/pendientes/en progreso/completadas/canceladas y avance oficial, filtros y búsqueda, cards y detalle; CTA Nueva acción solo en plan y para roles autorizados. Recomendaciones IA con estados y revisión humana. BUG-MOB-011/012: comprobar indicador y procedencia en contrato; preservar identificadores en edición; no inventar endpoint.
- Cuenta/autenticación: login nuevo no copia literal web antigua; registro por categorías; perfil personal/contacto/seguridad separados; foto y contraseña con contratos vigentes; correo editable solo si autorizado. Notificaciones con lectura y estados reales. Mantener lifecycle seguro de modales y sesión.

## Límites
No CSV/Excel ni administración global. No eliminar funcionalidades M10. No modificar backend, frontend o worktree original. Resolver discrepancias externas mediante registro, no cambios cruzados. No usar datos reales sensibles en fixtures/capturas versionadas.
