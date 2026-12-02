# Layout adaptativo
Medidas propuestas en dp lógicos. Usar LayoutBuilder sobre ancho efectivo del contenido, descontando navegación, SafeArea y padding. Breakpoints de shell: compacto <600; medio 600–839; expandido 840–1199; grande >=1200. Probar límites 599/600, 839/840, 1199/1200. Altura y escala de texto también condicionan layout; no basarse en orientación solamente.

| Shell | Compacto | Medio | Expandido | Grande |
|---|---|---|---|---|
| Padding | 16 | 24 | 24 | 32 |
| Gap | 12 | 16 | 16 | 24 |
| Navbar | inferior | inferior | rail 80 | rail 80 o sidebar 200 |
| Topbar | 64 objetivo | 64 | 64 | 64 |

Alturas son mínimos/objetivos, no clipping. Selector empresa máximo 280 dp; en compacto usar icono accesible y nombre en tarjeta contextual; marca original, notificación y avatar. Navegación inferior objetivo 64 + SafeArea; targets 48. Preservar estado al rotar y al cambiar tabs.

## Dashboard piloto
Orden: encabezado; contexto empresa/periodo; Desempeño ASG; hero global; tres ámbitos; gráfica y próximo autodiagnóstico. Compacto: todo apilado. Medio: hero ancho completo; trío en una fila si caben (ancho interno mínimo inicial 180 por tarjeta, gap 12–16), si no, una columna; gráfica y ciclo en dos columnas si caben. Expandido/grande: cuatro tarjetas en fila solo si hero >=300 y cada ámbito >=180 más gaps; de lo contrario hero arriba y trío debajo. No dejar Gobernanza sola en mitad de fila. Gráfica y ciclo en paralelo con proporción aproximada 60/40; apilar si etiquetas no caben. No exigir que todo quepa sin scroll. Ancho máximo analítico 1280.

## Otros módulos
Empresa 1120: datos e integrantes en paralelo cuando posible. Autodiagnóstico 960: pregunta, opciones y evidencias integradas; índice lateral solo si caben, si no modal. Resultados 1280: mismas métricas; barras/radar en paralelo si legibles. Evolución/Comparación/Benchmarking 1280: gráficas y métricas adaptativas, nunca estirar innecesariamente. Plan: 1/2/3 columnas por ancho efectivo; recomendaciones IA 1–2 según lectura. Interpretación IA 800; perfil/notificaciones 760; registro 720; login formulario 440; login amplio dos paneles. Formularios simples 560 y complejos 760; usar pantalla completa en compacto si necesario. Conservar jerarquía de lectura, acciones y navegación.
