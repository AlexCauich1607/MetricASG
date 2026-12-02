# Catálogo institucional de textos — base verificada
Fuente: Angular `src/app/pages/user/` en 5ab80bd, ZIP M12. Los espacios HTML se normalizan. Copiar acentos y puntuación. No cambiar el copy por sinónimos. Este catálogo es inicial, no exhaustivo; extraer los mensajes restantes del template y TS correspondiente antes de cada bloque. Mantener textos de API tal como llegan; traducir enums de estado en presentación sin alterar valores enviados.

| Módulo / template relativo a pages/user | Etiqueta | Título | Descripción |
|---|---|---|---|
| user-home/user-home.component.html | Resumen de sostenibilidad | ¡Bienvenido, {nombre}! / ¡Bienvenido a MetricASG! | Consulta y da seguimiento al desempeño ASG de tus organizaciones. |
| company-settings/company-settings-page/company-settings-page.component.html | Gestión empresarial | Empresa | Consulta la información y los integrantes de la empresa seleccionada. |
| results/results.component.html | Última evaluación ASG | Resultados de tu evaluación ASG | Conoce el desempeño de tu empresa y descubre oportunidades para seguir mejorando. |
| history/history.component.html | Seguimiento histórico | Evolución ASG | Consulta el desempeño de tu empresa a través del tiempo e identifica sus avances. |
| compare/compare.component.html | Análisis comparativo | Comparación temporal ASG | Identifica los cambios en el desempeño de tu empresa entre dos evaluaciones. |
| benchmark/benchmark.component.html | Referencia interempresarial | Benchmarking ASG | Conoce el desempeño de tu empresa frente a otras organizaciones comparables. |
| improvement-plan/improvement-plan.component.html | Mejora continua | Plan de mejora ASG | Gestiona las acciones de mejora de tu empresa y da seguimiento a su cumplimiento. |
| feedback/feedback.component.html | Mejora continua | Recomendaciones ASG | Identifica las oportunidades de mejora de tu última evaluación y fortalece el desempeño de tu empresa. |

## Terminología objetivo acordada (cotejar contexto exacto antes de editar)
Nivel ASG global; Nivel de madurez; Consultar resultados; Introducir invitación; Descargar reporte ASG; Perfil ASG; Perfil de desempeño ASG; Evolución del nivel ASG; Evaluación inicial; Evaluación final; Progreso del plan de mejora; Fecha objetivo; Ver detalles; Acción propuesta; Puesto; Configuración de cuenta; Benchmarking.

Centralizar copy estático compartido en `lib/core/content/asg_copy.dart` si encaja en arquitectura. No usar interpolaciones ficticias; saludo sin nombre debe tener fallback exacto. Etiquetas nativas de cámara, galería, permisos, conexión y recuperación pueden diferir. Login web se modernizará aparte; no congelar su composición actual. No cambiar validaciones, mensajes de errores del servidor ni límites para aparentar paridad. Documentar excepciones.
