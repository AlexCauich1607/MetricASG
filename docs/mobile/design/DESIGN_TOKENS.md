# Tokens de diseño
Fuente Angular: `src/styles/_tokens.scss`; estilos específicos en `src/app/shared/styles/` y SCSS del módulo. Fuente Flutter: `lib/app/theme/asg_tokens.dart`. Colores base verificados en el ZIP.

| Token | Valor |
|---|---|
| brandPrimary | #00245D |
| brandAccent | #5D9732 |
| actionSuccess | #467326 |
| textPrimary | #13243D |
| textMuted | #595959 |
| textInverse/surfaceDefault | #FFFFFF |
| surfaceMuted | #F4F7F3 |
| surfaceBlue | #E0ECF7 |
| ambitEnvironmental (fallback) | #37AB48 |
| ambitSocial (fallback) | #1565C0 |
| ambitGovernance (fallback) | #4527A0 |
| error/errorSurface (Flutter) | #B42318 / #FCEAE8 |
| success/successSurface (Flutter) | #26723E / #EAF3E3 |
| warning/warningSurface (Flutter) | #805B18 / #FFF3DC |
| focus | #1565C0 |

Conservar `parseAsgColor`, colores de madurez del backend y fallback neutral; no deducir niveles por puntuación. Color de ámbito no equivale a madurez. Puntuaciones sobre blanco en azul institucional; color de ámbito en icono y barra. Verificar contraste efectivo de badges dinámicos, incluidas variantes sobre azul.

## Geometría
Espaciados 4/8/12/16/24/32/48/64 dp. Radio campo/botón 8, tarjeta 12, diálogo 16, pill según contenido. Sombras equivalentes a CSS: negro 6%, offset (0,2), blur 6; diálogo negro 8%, offset (0,4), blur 16. No acumular elevación y sombra duplicadas. Área táctil mínima 48×48 dp; borde enfoque 2 dp. Bordes claros decorativos no sustituyen contraste de controles. Valores propuestos para modal: header #F5F8FC, footer #F8FAFC, divider #E2E8F0, formBorder #D8E1EA, icon #526E8E, placeholder #64748B; cotejar SCSS y contraste antes de uso.

## Tipografía
Angular declara Aptos, Segoe UI, system-ui, -apple-system, sans-serif. No incluir fuentes comerciales sin licencia de redistribución. Mantener fuente nativa hasta decisión explícita. Escala Flutter propuesta: 12/14/16/18/24/32 sp; pesos 400/500/600/700; puntuación global 40–48 sp. No reducir texto para forzar columnas; respetar TextScaler. Número tabular si fuente compatible.

## Fondo
Reproducir dos radiales sobre #F4F7F3: verde #5D9732 al 12% en esquina superior izquierda, transparente hacia 50%; violeta #150675 al 14% en esquina inferior derecha, transparente hacia 75%. Composición Flutter equivalente, no copia literal CSS. Mantener gradiente hero azul #00245D–#123D73 hasta comparación piloto. Usar tema claro existente; no prometer modo oscuro nuevo.
