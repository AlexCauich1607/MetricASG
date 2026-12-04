# Contratos visuales de componentes
Reutilizar clases existentes en `lib/core/widgets/asg_design_system.dart` y `app_dialog.dart`; nombres nuevos son orientativos. Separar presentación de providers/repositorios. Mantener callbacks, keys y Semantics.

| Componente | Especificación |
|---|---|
| AsgPageCanvas | Fondo radial institucional; contenido centrado según módulo; no scroll anidado innecesario. |
| AsgPageHeader | Etiqueta opcional con icono 12 sp; título 24–32/700; descripción 14–16/400; gap 12 y 4–8. Acciones debajo en compacto, al lado si caben. |
| AsgSectionHeader | Título 18/600–700, descripción opcional, acciones adaptativas. |
| AsgGlobalHeroCard / AsgScoreGauge | Azul; etiqueta Nivel ASG global; número 40–48 y /10 fuera del círculo; madurez dinámica; logo_white original centrado dentro del gauge; CTA de consulta en pie si corresponde. No duplicar número. |
| AsgAmbitMetricCard | Blanco, icono real equivalente a Angular en superficie suave, nombre completo, número azul 24–32, barra de ámbito 6 dp, etiqueta y badge de madurez. Tarjetas iguales cuando caben; 1 o 3 columnas para el trío, no 2+1 aislada. |
| AsgCompanyContextCard (nuevo) | Empresa y periodo separados del hero; icono, etiquetas y valores; dos columnas si caben; no inventar periodo ni estado. |
| AsgMaturityBadge | Nombre y color del servidor, contraste y fallback neutral; no hardcodear Básico/Intermedio/Avanzado. |
| AsgChartCard | Título, descripción, leyenda legible, gráfica con espacio para ejes, alternativa textual/tabular. |
| AppFormDialog | Header #F5F8FC con icono, título, descripción y cierre; cuerpo blanco desplazable; footer #F8FAFC con acciones. Anchos 480 confirmación/560 simple/760 complejo; inset 16–24; teclado y SafeArea. |
| AsgTextField/SelectField (propuestos) | Etiqueta externa persistente, borde 8 dp, fondo blanco, ayuda/error debajo, foco visible, teclado/autofill/semantics adecuados; preservar validadores. |
| AsgSegmentedTabs (propuesto) | Superficie blanca y selección azul suave; iconos y textos completos; scroll horizontal si no caben. |
| AsgStatusBadge/IconTile | Estados y prioridades con texto e icono, no color solo; iconos 20–24 en contenedor 36–44, hit area 48 si interactivo. |
| AsgEmptyState/ErrorState/SkeletonList | Distinguir carga, error y vacío real; retry funcional; skeleton según layout, sin animación obligatoria. |
| AsgActionCard/ProgressSummary | Acento lateral de estado, título/descripcion resumidos y detalle completo, metadatos agrupados, acciones por permiso, contadores reales. |

Formularios complejos en compacto pueden ser pantalla completa. No crear/disponer controladores en build ni tras cerrar modal; conservar corrección M10. No truncar datos de forma irreversible. No añadir CTA sin operación respaldada.
