# Aceptación M12
Estado inicial: todos los criterios pendientes de implementación y verificación. No confundir análisis estático con aceptación visual.

## Gates por bloque
1. Alcance: rama feat/mobile-mvp, checkpoint M10 autorizado, lista de archivos permitidos, diff y ausencia de cambios ajenos. Documentar decisiones y bloqueos.
2. Técnica: dart format --output=none --set-exit-if-changed lib test; flutter analyze; flutter test --reporter expanded; conservar las 43 pruebas M10 o justificar cambios sin reducir cobertura; agregar regresiones. git diff --check. No instalar ni compilar salvo autorización de bloque.
3. Visual: capturas comparables con fixture determinista, misma escala y viewport; logo original, copy exacto, composición, contraste, ausencia de overflow y cortes; diferencias justificadas con Angular. Golden tests solo tras aprobación humana de referencia; no actualizar goldens para ocultar regresión. Registrar tamaño, plataforma, fuente y escala.
4. Humana: usuario aprueba el piloto antes de tocar otros módulos. No marcar PASS físico sin evidencia real.

## Matriz
320/360/390/430/600/753/840/1205 dp a 1.0 y 1.3x; 2.0x en flujos críticos (login, evaluación, diálogos, navegación, resultados). Límites 599/600, 839/840, 1199/1200. Teclado abierto, rotación, cadenas largas, loading/error/empty, datos nulos, permiso denegado. TalkBack físico pendiente; Semantics y contraste WCAG AA (4.5:1 texto normal, 3:1 texto grande y controles relevantes), target 48 dp. No recorte irreversible. Verificar estado al rotar.

## Regresiones analíticas
Radar: escala fija 0–10; fixtures [9.8,9.6,9.0], [0,0,0], [10,10,10], iguales, ausentes; no inventar serie visible para fijar escala. Si biblioteca no permite límites fiables, elegir implementación compatible y justificar. Histórico: fechas reales, ordenar, intervalos 291 y 9 días, mismo día, un punto, vacío, metodologías incompatibles; delta de backend, no redondeos previos. No convertir null a cero. Alternativa textual de datos y leyendas completas.

## Seguridad y revalidación física
Antes de nuevo código, comprobar en tablet M10 cámara (primera captura/retorno), empresas (inicio/restauración/cambio), autosave (desconexión y retry sin editar), perfil (sin assertion), madurez, accesos crear/invitar y edición acción. Usar cuenta/empresa de prueba autorizada; no modificar datos existentes sin permiso. Benchmark con datos suficientes, componentes metodológicos, TalkBack y teléfonos físicos siguen pendientes si no disponibles. A01–A16 actualizar con evidencia, no declarar producción.
