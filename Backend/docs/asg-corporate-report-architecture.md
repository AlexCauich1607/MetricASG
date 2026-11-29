# HU-060A - Arquitectura del reporte corporativo ASG
## 1. Objetivo

Centralizar la generación del reporte PDF ASG en el backend
para permitir su consumo desde aplicaciones web, móviles
y futuros clientes autorizados.

## 2. Arquitectura

La generación documental se implementará como un módulo
integrado en FastAPI.

Componentes propuestos:

- ReportController: autenticación, autorización y entrega HTTP.
- AsgReportService: consolidación de información autorizada.
- AsgReportData: contrato interno de datos mediante Pydantic.
- AsgReportChartsService: generación de gráficas SVG.
- AsgPdfService: renderización del documento.
- Jinja2: motor de plantillas.
- WeasyPrint: motor PDF y paginación.

La prueba de concepto con WeasyPrint 70.0 ha demostrado
la generación de documentos A4, texto seleccionable,
gráficas vectoriales y paginación automática.

La adopción definitiva requiere validar dependencias,
reconstrucción de Docker, seguridad y rendimiento.

## 3. Contrato de datos

El contrato interno AsgReportData estará compuesto por:

- metadata
- company
- evaluation
- global_result
- ambits
- historical_comparison
- benchmark
- findings
- recommendations
- improvement_plan
- conclusions (modelo derivado de presentación)
- methodology_notes (configuración de la metodología seleccionada)

### 3.1. Metadata

- schema_version
- template_version
- generated_at
- locale

La fecha de generación se almacenará con zona horaria.
No deberá confundirse con la fecha de evaluación.

### 3.2. Company

- id
- name
- sector_id
- sector_name
- size_id
- size_name

Los datos empresariales no registrados serán opcionales.
La empresa se resolverá desde la evaluación autorizada.

### 3.3. Evaluation

- evaluation_id
- date
- methodology_id
- methodology_name
- methodology_version

Solo se utilizarán evaluaciones finalizadas.

### 3.4. Global result

- score
- maturity_level
- maturity_color

Las puntuaciones procederán de los resultados oficiales
persistidos. No se recalcularán durante la exportación.

### 3.5. Ambits

- ambit_id
- ambit_name
- letter
- score
- color
- maturity_level
- maturity_color
- feedback
- indicators (identificador, título, pregunta, puntuación y madurez registrados; opcionales cuando falte el desglose)

Se utilizarán los ámbitos correspondientes a la metodología
de la evaluación seleccionada.

### 3.6. Historical comparison

- reference_evaluation_id
- comparable
- warning
- evaluations
- differences
- history

La referencia automática será una evaluación anterior
de la misma empresa y metodología.

El orden cronológico utilizará fecha e identificador.
La serie histórica se limitará a la evaluación seleccionada.

Las diferencias procederán del servicio de comparación.
No se presentarán deltas incompatibles o inexistentes
como resultados válidos.

La ausencia de referencia comparable será informativa.

### 3.7. Benchmark

- available
- methodology_id
- global_average
- ambits
- retrieved_at
- unavailable_reason

El benchmarking aplicará las restricciones vigentes
de sector, tamaño, metodología y privacidad.

No incluirá nombres, identificadores ni resultados
individuales de otras empresas.

Se respetará el umbral mínimo vigente de cinco empresas
para cada agregado publicado.

La fecha de consulta identificará la vigencia del agregado.
No se presentará como una estadística histórica congelada.

### 3.8. Findings

Los hallazgos se construirán exclusivamente a partir de
resultados oficiales, feedback metodológico y brechas
registradas. Los indicadores de nivel básico se presentan como
oportunidades analíticas, no como brechas formales ni incumplimientos.
Los porcentajes de madurez se calculan sobre indicadores con
puntuación y nivel válidos; se informa la ausencia de desglose.

No se inferirán fortalezas o deficiencias específicas
sin información suficiente.

### 3.9. Recommendations

Las recomendaciones metodológicas y las propuestas de IA
se mantendrán diferenciadas.

Las recomendaciones IA respetarán los permisos vigentes.

Las propuestas pendientes no se presentarán como
acciones aprobadas.

Las recomendaciones rechazadas no formarán parte de
las recomendaciones activas del reporte.

Las explicaciones IA estarán sujetas a disponibilidad.
La descarga no realizará automáticamente llamadas a LLM.

### 3.10. Improvement plan

- actions
- progress

Se reutilizarán ImprovementActionResponse e
ImprovementProgressResponse.

Se conservarán los títulos, descripciones, brechas,
indicadores opcionales, responsables, prioridades,
fechas objetivo y estados.

El porcentaje de progreso procederá del servicio existente.
Se define una fecha de corte común con la zona horaria configurada.
Progreso = 100 × completadas / (total − canceladas), redondeado a dos
decimales; si no hay acciones computables, 0%. Se distingue plan vacío
de plan totalmente cancelado. Solo PENDING e IN_PROGRESS son abiertas;
fecha anterior al corte: vencida; 0 a 7 días inclusive: próxima; más de
7 días: en plazo. Las prioridades se resumen sobre acciones abiertas.
Las acciones sin indicador se agrupan separadamente. El detalle conserva
los cuatro estados y se ordena por identificador ascendente en el prototipo.

### 3.11. Conclusions y methodology_notes

Las conclusiones son derivaciones deterministas del contexto autorizado,
con tratamiento de empates, referencias ausentes y datos parciales. No
requieren llamadas a IA ni nuevas tablas. Las notas documentan la escala,
los intervalos, la ponderación uniforme, comparabilidad, privacidad,
seguimiento y limitaciones. En producción, los intervalos y las etiquetas
procederán de la metodología asociada a la evaluación, no de constantes
experimentales. La configuración deberá validarse antes del renderizado.

## 4. Autorización

La identidad se obtendrá mediante get_current_user.

El backend verificará:

- Usuario activo.
- Empresa activa.
- Membresía empresarial activa.
- Rol autorizado.
- Evaluación finalizada.
- Acceso a cada sección incluida.

Los cuatro roles empresariales podrán descargar las
secciones para las que tengan permisos de consulta.

Las propuestas IA restringidas no se incluirán para
COLLABORATOR ni AUDITOR.

No se concederá acceso a otras empresas mediante
identificadores proporcionados por el cliente.

La ausencia de permisos para una sección opcional
no deberá revelar su contenido.

## 5. Integridad y consistencia

El reporte no modificará evaluaciones ni acciones de mejora.

Se conservarán las puntuaciones y niveles de madurez
originales.

El redondeo será exclusivamente de presentación.

Los valores ausentes no se sustituirán por cero.

La consolidación deberá obtener un conjunto coherente
de datos antes de iniciar la renderización.

El proceso de renderización no mantendrá innecesariamente
transacciones o conexiones de base de datos abiertas.

## 6. Estructura editorial aprobada (prototipo)

| Nº | Composición | Versión aprobada |
|---|---|---|
| 1 | Portada corporativa | V1.3 |
| 2 | Índice navegable | V1 |
| 3 | Resumen ejecutivo | V1 |
| 4 | Desempeño ASG general | V1 |
| 5 | Desempeño ambiental y detalle | V1.2 |
| 6 | Desempeño social y detalle | V1.2 |
| 7 | Desempeño de gobernanza y detalle | V1.2 |
| 8 | Evolución histórica y comparativa | V1.2 |
| 9 | Benchmarking empresarial | V1 |
| 10 | Hallazgos y recomendaciones | V1.1 |
| 11 | Resumen del plan de mejora | V1 |
| 12 | Detalle de acciones de mejora | V1 |
| 13 | Conclusiones | V1.2 |
| 14 | Notas metodológicas | V1 |

El índice tiene ocho destinos principales, numerados del 01 al 08;
portada e índice no constituyen entradas adicionales. El número de páginas
es dinámico. Las composiciones pueden abarcar varias páginas.

### 6.1. Identidad visual y navegación

Formato A4; portada sin márgenes; páginas interiores con márgenes superior
23 mm, laterales 18 mm e inferior 22 mm. Identidad MetricASG: azul
#00245D, verde #5D9732, azul complementario #315D91, púrpura #8261B2;
texto #334155 y gris #64748B. Ambiental verde, social azul, gobernanza
púrpura; madurez básica #9A6700, intermedia #315D91, avanzada #487C25.
Los colores de madurez de producción se validarán contra la configuración.
DejaVu Sans en el prototipo; fuentes locales controladas en producción.
Únicamente el logo vigente autorizado, sin marcas del antiguo colaborador.

Índice con numeración dinámica, anclajes únicos y enlaces internos;
encabezados y pies corporativos, número de página y total. Tablas con
cabeceras repetibles; evitar encabezados aislados, páginas vacías y cortes
innecesarios de tarjetas. Si una tarjeta excede la altura de página, se
requiere comprobar la continuidad sin pérdida de texto. Las recomendaciones
aceptadas enlazan a la acción individual cuando está disponible y autorizada.
Las conclusiones y notas metodológicas ocupan una página cada una en los
escenarios validados, sin sacrificar legibilidad ante futuros datos extensos.

## 7. Contrato HTTP propuesto

GET /api/evaluations/{evaluation_id}/report/pdf

Respuesta exitosa:

- HTTP 200.
- Content-Type: application/pdf.
- Content-Disposition: attachment.
- Cache-Control: private, no-store.

La autorización se realizará antes de generar el documento.

Los errores conservarán las convenciones de FastAPI
y del sistema de autorización vigente.

Se aplicarán límites de recursos y concurrencia adecuados.

## 8. Seguridad del renderizador

- Plantillas controladas por el backend.
- Escape automático de textos mediante Jinja2.
- Validación de colores y valores utilizados en SVG.
- Prohibición de HTML arbitrario proporcionado por clientes.
- Restricción de recursos externos.
- Acceso exclusivo a recursos locales autorizados.
- Protección frente a accesos a archivos y servicios internos.
- Control de memoria, duración y concurrencia.

## 9. Persistencia

La generación inicial será bajo demanda.

No se requieren nuevas tablas ni migraciones Alembic
para el motor documental básico.

La persistencia de versiones históricas del PDF y
explicaciones IA queda fuera de esta decisión inicial.

## 10. Migración progresiva

El generador Angular se conservará mientras se desarrolla
y valida el motor centralizado.

Una vez superadas las pruebas funcionales, de seguridad
y rendimiento, la descarga web utilizará la API.

Las exportaciones CSV y XLSX conservarán su
comportamiento actual.

La implementación de clientes móviles queda fuera
del alcance de HU-060A.

## 11. Validación

- Compatibilidad con Docker y CI.
- Autorización empresarial y aislamiento de datos.
- Conservación de puntuaciones oficiales.
- Comparabilidad histórica.
- Privacidad de benchmarking.
- Conservación de acciones de mejora.
- Paginación y formato A4.
- Texto extraíble y caracteres especiales.
- Gráficas vectoriales.
- Manejo de información ausente.
- Descarga HTTP autenticada.
- Rendimiento y concurrencia.
- Regresión completa de frontend y backend.

## 12. Evidencia experimental y versión base

Fecha de validación: 2026-11-29. Base: Metodología V1, generador
`generate_methodology_v1.py` (copiado como `generate_report.py` en la carpeta
experimental). SHA-256 del archivo entregado:
`ad135529132f94614983118446e15d722adc9f4b93846d09663a833f010f5244`.

Carpeta de trabajo local: `Downloads/MetricASG_HU060A_Metodologia_V1/`.
Conservar generador, logo, registro completo `validation.log` y diez PDF.
Esta ruta local es evidencia de desarrollo, no una dependencia de producción.
No se incorporarán datos experimentales, PDF ni un generador monolítico al
motor productivo por defecto; la conservación de fixtures reproducibles
se resolverá en T02–T07.

| Escenario | Páginas | Acciones | Bytes |
|---|---:|---:|---:|
| P01_Mixto | 21 | 10 | 112914 |
| P02_Vacio | 19 | 0 | 101376 |
| P03_Pendientes | 20 | 5 | 106247 |
| P04_Completadas | 20 | 5 | 104820 |
| P05_En_Progreso | 20 | 5 | 104269 |
| P06_Vencimientos | 20 | 6 | 106384 |
| P07_Canceladas | 18 | 3 | 101422 |
| P08_Extenso_H07 | 46 | 100 | 195925 |
| P09_Sin_Indicador | 19 | 3 | 103339 |
| P10_Accion_IA | 19 | 3 | 104033 |
| Total | 222 | 140 | 1140729 |

Ejecución Docker: WeasyPrint 70.0 y Jinja2 3.1.6; salida registrada:
10/10 PDF, 10/10 SUCCESS, 10/10 notas metodológicas, 0 diagnósticos,
código de salida 0. El registro compartido contiene las últimas 80 líneas,
no los tiempos individuales de todos los escenarios. P10: 6.292 segundos.
Estos resultados no son un SLA de producción. Los 222 folios incluyen
el escenario P08 de 46 páginas, 100 acciones y 37 evaluaciones históricas.
Los rangos 6–7.5, 7.5–9.5 y 9.5–10 son experimentales; los límites
inferiores son inclusivos, los superiores exclusivos salvo el último.

## 13. Estrategia de integración y pendientes

- T02: dependencias reproducibles, plantillas separadas, recursos locales,
  renderizador, portada, índice, paginación y pruebas del motor.
- T03: DTO tipado y resultados persistidos, desglose por indicador y ámbito.
- T04: gráficas SVG, histórico y comparación; referencias agregadas conforme
  al servicio existente, sin reimplementar autorización ni cálculos oficiales.
- T05: hallazgos y recomendaciones autorizadas; no generar IA al descargar.
- T06: plan y detalle, con la misma fuente de datos para resumen y tarjetas.
- T07: endpoint autenticado, consumo Angular, aislamiento, seguridad,
  pruebas de integración y regresión completa.

La comparación histórica usa fecha e identificador, sin saltar una referencia
inmediatamente anterior incompleta de la misma metodología para fabricar
un delta. El benchmarking usa empresas activas del mismo sector, tamaño y
metodología; excluye la propia empresa; selecciona la evaluación finalizada
con mayor ID por empresa antes de filtrar puntuaciones globales nulas;
respeta el mínimo de cinco observaciones válidas por agregado. No garantiza
anonimato absoluto. Los resultados y planes se leen con membresía activa;
las propuestas de IA se reservan a COMPANY_ADMIN y ASG_MANAGER, excluyendo
rechazadas. Los demás roles no reciben contenido ni conteos restringidos.

Pendientes explícitos: conexión real a PostgreSQL, configuración dinámica de
madurez, autorización efectiva por sección, manejo de tarjetas mayores que
una página, validación de fuentes y recursos, escape de contenido, pruebas
contra SSRF y lectura local no autorizada, límites de tamaño/tiempo/memoria,
concurrencia, errores HTTP y regresión del flujo Angular. La prueba de
extracción de conclusiones usa modo convencional y layout, con normalización
limitada a espacios dentro de intervalos numéricos; no debe ocultar cambios
en cifras. No se han validado cargas concurrentes de producción.

## 14. Estado y cierre

Diseño editorial experimental aprobado: 14/14 composiciones. Arquitectura
consolidada para revisión y commit de T01. La integración productiva todavía
no está implementada. Los nombres definitivos de modelos, dependencias y
servicios se verificarán durante las tareas de implementación. El endpoint
HTTP continúa siendo propuesto. No se requieren migraciones para el motor
básico. El cierre formal de T01 requiere revisión del diff y commit local.
