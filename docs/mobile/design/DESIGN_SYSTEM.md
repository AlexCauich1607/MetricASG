# MetricASG Mobile — sistema de diseño M12
Estado: especificación propuesta, pendiente de aprobación física. Referencia Angular main 5ab80bd; Flutter M10 sobre 1dc6b6a (cambios sin commit en el inventario). Fuente: M12_02_02_DesignSources.zip. Consultar el código local antes de implementar; si cambió, informar diferencias.

## Principios
Angular es referencia de identidad y copy, no de navegación nativa. Mantener arquitectura Riverpod, GoRouter, Dio y contratos; no rediseñar lógica. Reutilizar `lib/app/theme/asg_tokens.dart`, `asg_theme.dart`, `lib/core/widgets/asg_design_system.dart`, `app_dialog.dart`, `asg_app_bar.dart` y `asg_ui_state.dart`. No crear sistemas paralelos. Usar recursos originales ya incluidos, no dibujar logos ni añadir fuentes sin licencia.

## Orden y autorización
Primero revalidar físicamente M10 y guardar un checkpoint Git autorizado. Este paquete solo instala documentación. Después auditar en solo lectura, definir piloto Dashboard y navegación; solicitar autorización específica para editar. No extender a otros módulos sin aprobación visual del piloto. Cambios globales pueden afectar todas las pantallas: identificar consumidores, conservar compatibilidad y probarlos. Los criterios de seguridad prevalecen sobre la estética. Ninguna skill concede permiso para escribir, hacer commits, instalar APK o ejecutar operaciones reales.

## Referencias
DESIGN_TOKENS.md, UI_COMPONENTS.md, UI_COPY_CATALOG.md, RESPONSIVE_LAYOUTS.md, SCREEN_SPECIFICATIONS.md, VISUAL_ACCEPTANCE_CRITERIA.md. Las medidas son objetivos iniciales adaptables por restricciones y accesibilidad. Los textos de backend permanecen dinámicos. Los ejemplos numéricos de diseño nunca se incorporan como datos reales.
