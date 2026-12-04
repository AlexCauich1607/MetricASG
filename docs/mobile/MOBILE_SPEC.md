# MetricASG Mobile v0.1 — especificación funcional

## Propósito
Cliente móvil operativo para responsables ASG y miembros de empresas: consultar desempeño, realizar autodiagnóstico, capturar evidencias y seguir acciones. Web sigue siendo plataforma completa. Android primero; iOS fuera de validación inicial en Windows. Misma API FastAPI y PostgreSQL; sin backend alternativo.

## Alcance y prioridades
| Módulo | P0: objetivo obligatorio | P1: si P0 está estable |
|---|---|---|
| Autenticación | login real, sesión segura, logout, errores/expiración | registro personal, recuperación solo si API real |
| Empresas | seleccionar contexto autorizado, estados 0/1/N, rol visible, aislamiento | crear empresa, aceptar invitación, lectura de miembros |
| Inicio | empresa, periodo, score global y A/S/G, madurez, próxima evaluación y CTA según disponibilidad | resumen de acciones si datos disponibles |
| Evaluación | iniciar/continuar según permiso y calendario, preguntas y opciones reales, autosave, progreso, salida segura, finalizar explícitamente | captura cámara/galería si base estable |
| Evidencias | listar/adjuntar archivo según tipos y límites reales, URL/comentario si soportado, estado de carga/error | compresión o captura adicional sin alterar contrato |
| Análisis | resultados última evaluación, recomendaciones existentes, acceso a detalle por ámbito | historial, comparación temporal, benchmarking agregado, explicaciones IA existentes, PDF |
| Mejora | consultar plan de evaluación explícita, acciones, estado y actualización autorizada | CRUD completo, filtros avanzados |
| Perfil | consulta básica, cierre sesión | edición y preferencias |
| Notificaciones | — | centro interno, lectura/no leída y navegación autorizada |

P2 (fuera de plazo): push, biometría, offline completo, administración global, auditoría avanzada, exportaciones CSV/XLSX, gestión avanzada empresarial, tiendas, iOS certificado. PDF solo si mecanismo existente es reutilizable sin reconstrucción costosa; inspeccionar si la web genera en cliente antes de decidir. No añadir chat IA libre ni percentiles no devueltos por API.

## Navegación propuesta
Barra inferior: Inicio | Empresa | Análisis | Mejora. Cabecera: selector de empresa (visible o accesible en un toque), notificaciones cuando implementadas, perfil. Evaluación se inicia desde Inicio y presenta navegación propia sin barra inferior distractora. Análisis contiene Resultados, Historial, Comparación, Benchmarking y Recomendaciones (solo mostrar destinos implementados). No confundir comparación temporal con benchmarking. Usuario sin empresa: estado explícito con onboarding si implementado o instrucción para resolver en web. No inventar funcionalidades para completar una pestaña.

## Diseño
Usar logotipo y tokens oficiales obtenidos del frontend; valores de capturas son aproximados, no especificación final. Azul institucional dominante, fondo claro, superficies blancas, verde ambiental, azul social, violeta gobernanza. Material 3 personalizado, tipografía consistente, iconografía lineal, radios moderados, estados semánticos con texto además de color. No copiar navbar/footer web. Validar 320 y 390 dp, escalado de texto, teclado y áreas seguras.
- Login: logo, correo, contraseña visible/oculta, botón primario, feedback integrado; sin fotografía institucional ni footer. No añadir recuperación si no existe contrato.
- Inicio: selector compacto, periodo, tarjeta global azul con puntuación /10 y madurez, tres filas compactas con score y barra, próximo autodiagnóstico y CTA. Gráfica repetida puede quedar en Análisis. Capturas de referencia: Plenumsoft, Junio–Noviembre 2026, global 9.5 Intermedio, Ambiental 9.8 Avanzado, Social 9.6 Avanzado, Gobernanza 9.0 Intermedio, próximo 02/05/2027 no disponible; son ejemplos visuales, no datos de producción ni umbrales.
- Evaluación: progreso, pregunta, opciones reales, evidencias, anterior/siguiente, estado de guardado y finalizar. No asumir opciones binarias. Si guardado falla, no afirmar guardado ni permitir perder cambios sin advertencia.
- Resultados: score, madurez, ámbitos y recomendaciones existentes; no reinterpretar puntuación ni cambiar metodología. Estados sin evaluación, carga, error, sin permisos y datos parciales.
- Mejora: acciones agrupadas por estado/fecha cuando disponible; prioridad, responsable y vencimiento según API; actualización confirmada por servidor.
- Empresa: identidad y rol; selector y acciones autorizadas. Gestión administrativa global no forma parte de app.

## Criterio de alcance
P0 es objetivo, no garantía. Si evaluación real o plan de mejora no se completan, entregar una demo parcial honesta con módulos verificados y no presentar el resultado como MVP completo. Mantener navegación utilizable sin placeholders engañosos. No usar datos simulados en modo real.
