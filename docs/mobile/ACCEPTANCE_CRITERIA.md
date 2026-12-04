# Criterios de aceptación — MetricASG Mobile

Cada criterio se marca PASS, FAIL, BLOCKED o NOT RUN; indicar evidencia y si usa API real o fixtures. No considerar mock como prueba de integración. No afirmar paridad ni producción.

| ID | Criterio P0 | Evidencia |
|---|---|---|
| A01 | Flutter compila Android; sin errores de análisis introducidos; tests pertinentes pasan | comandos y salida |
| A02 | Login válido real; inválido y expirado muestran error sin filtrar secretos; logout elimina sesión | integración y tests |
| A03 | Token almacenado de forma segura según plataforma; no guardar contraseña ni registrar secretos | revisión código |
| A04 | Empresas 0/1/N manejadas; cambio empresa invalida datos previos y peticiones tardías; permisos del servidor intactos | tests y API con cuentas autorizadas |
| A05 | Dashboard refleja scores /10, madurez y periodo devueltos por backend; CTA respeta disponibilidad | comparación con web/API |
| A06 | Sin evaluación, carga, error, sin permiso y reintento tienen estados claros | widget tests |
| A07 | Evaluación elegible inicia/continúa; preguntas/opciones reales; autosave confirmado y reanudación conserva respuestas | integración |
| A08 | Fallo de red/guardado visible, no perder respuestas silenciosamente, proteger salida y contexto; no sobrescribir cambios concurrentes si contrato detecta conflicto | tests y revisión |
| A09 | Finalización explícita, evita doble envío, solo backend fija resultado | integración |
| A10 | Evidencia válida se asocia a evaluación/indicador correcto; inválida se rechaza, carga/error visible; sin fuga entre empresas | integración/test |
| A11 | Resultados última evaluación y recomendaciones reales, sin recálculo local ni generación ficticia | comparación API |
| A12 | Plan vinculado a evaluationId explícito; consultar y actualizar estado cuando autorizado; rechazo no altera UI definitivamente | integración |
| A13 | Perfil básico y logout accesibles; navegación no lleva a pantallas simuladas sin aviso | prueba manual |
| A14 | Diseño legible a 320/390 dp, texto ampliado, teclado, contraste, controles táctiles y lectores de pantalla básicos | widget/manual |
| A15 | Sin cambios no autorizados en web/backend ni secretos versionados | git diff/status y revisión |
| A16 | APK debug generado e instalado en Android de prueba o bloqueo explícito | ruta y ejecución |

## Comandos de cierre desde Mobile/metric_asg
```powershell
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug --dart-define=API_BASE_URL=<URL_DE_PRUEBAS>
```
Sustituir marcador por URL real de desarrollo no secreta. Ejecutar integración adicional si existe dispositivo y API. No utilizar producción. Verificar que el APK usa el entorno esperado; informar limitaciones de debug.

## Entrega final
- Commit local solo si autorizado; no push/merge automático.
- README con prerequisitos, configuración, comandos, arquitectura y ruta APK.
- Matriz contratos API con referencias de código, matriz de aceptación, pruebas y capturas sin datos sensibles.
- Lista P0/P1 implementada, verificada, bloqueada o diferida; problemas conocidos y recomendaciones.
- Si hay P0 bloqueado, rotular entrega prototipo/versión parcial; MVP completo solo si criterios P0 relevantes verificados.
