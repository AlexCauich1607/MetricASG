# HU-060B - Componentes metodologicos

## 1. Objetivo

Enriquecer la estructura metodologica mediante componentes
tematicos y titulos descriptivos de indicadores, preservando
las puntuaciones oficiales y la compatibilidad historica.

## 2. Arquitectura

Methodology -> Ambit -> AmbitComponent -> Indicator

Se conserva la relacion directa Ambit -> Indicator.

El componente constituye una clasificacion analitica opcional.
No sustituye la pertenencia del indicador a su ambito.

## 3. Modelo AmbitComponent

Tabla: ambit_components

- id: Integer, primary key.
- ambit_id: Integer, foreign key, not null.
- name: String(150), not null.
- description: Text, nullable.
- display_order: Integer, not null, default 0.

Restricciones:

- Nombre unico dentro de cada ambito.
- Nombre no vacio.
- Orden mayor o igual a cero.
- Identidad compuesta unica (id, ambit_id).
- Indice para consultas por ambit_id.
- Orden determinista por display_order e id.

## 4. Ampliacion de Indicator

Tabla existente: indicators

Nuevos campos:

- title: String(255), nullable.
- component_id: Integer, nullable.

Se conservan:

- id.
- ambit_id.
- question.
- Relaciones y respuestas existentes.
- Eventos de creacion de respuestas.

La referencia compuesta (component_id, ambit_id)
debe apuntar a (id, ambit_id) de ambit_components.

Esto impide asociar indicadores con componentes
de otros ambitos o metodologias.

## 5. Integridad y ciclo de vida

- Solo se modifican catalogos de metodologias DRAFT.
- PUBLISHED y ARCHIVED permanecen inmutables
  mediante las operaciones del catalogo.
- Reutilizar MethodologyCatalogService.
- Reutilizar AuditService.
- No permitir traslados entre metodologias.
- No permitir mover componentes entre ambitos.
- No eliminar componentes con indicadores asociados.
- Desasociar indicadores explicitamente antes de eliminar
  su componente, solamente en metodologias DRAFT.
- Eliminar un componente nunca elimina indicadores.
- Preservar las reglas existentes de eliminacion de ambitos.

Las validaciones deben existir en la API y,
cuando corresponda, en las restricciones SQL.

## 6. Migracion y compatibilidad

La migracion c60b8a2f419e es aditiva.

- Crear ambit_components.
- Incorporar title y component_id como campos nullable.
- No crear componentes ficticios.
- No modificar preguntas existentes.
- No reclasificar indicadores historicos.
- No modificar respuestas persistidas.
- No recalcular puntuaciones existentes.
- No modificar IDs existentes.

Los indicadores historicos continuaran funcionando
sin componentes y sin titulos descriptivos.

El downgrade elimina exclusivamente la estructura nueva,
previa consideracion de la perdida de datos incorporados.

## 7. Calculos

Puntuacion oficial de ambito:

    sum(indicator_scores) / count(indicator_scores)

Puntuacion oficial global:

    sum(ambit_scores) / count(ambit_scores)

Puntuacion analitica de componente:

    sum(component_indicator_scores) /
    count(component_indicator_scores)

La puntuacion del componente se deriva de las respuestas
persistidas de la evaluacion correspondiente.

No participa en el calculo oficial del ambito ni global.

Un componente sin respuestas tiene puntuacion no disponible,
no cero.

No introducir ponderaciones adicionales.

## 8. Versionado historico

Cada evaluacion conserva su methodology_id.

Los componentes y titulos se consultan dentro del catalogo
de esa metodologia, no de la metodologia activa actual.

Las metodologias antiguas no requieren reclasificacion.

La comparabilidad historica existente se mantiene.

No se identifico clonacion automatica en los servicios
inspeccionados. Si existe otro flujo de copia metodologica,
debera preservar los componentes mediante remapeo de IDs.

## 9. Contratos funcionales

- Administracion: CRUD de componentes en metodologias DRAFT.
- Indicadores: titulo descriptivo y componente opcionales.
- Cuestionario: agrupacion tematica sin alterar respuestas.
- Resultados: desglose analitico por componentes.
- PDF: mostrar componentes cuando existan.
- IA: enriquecer el contexto sin cambiar puntuaciones.
- Plan de mejora: preservar referencias a indicadores.

Los contratos existentes se amplian de forma compatible.

## 10. Pruebas requeridas

- Migracion upgrade y downgrade en base de pruebas.
- Conservacion de registros historicos.
- Indicadores sin componentes.
- Indicadores sin titulo.
- Asociaciones validas dentro del mismo ambito.
- Rechazo de asociaciones entre ambitos.
- Rechazo de asociaciones entre metodologias.
- Eliminacion restringida de componentes utilizados.
- Proteccion de metodologias publicadas y archivadas.
- Auditoria de operaciones.
- Conservacion exacta de puntuaciones ASG.
- Componentes vacios sin puntuacion artificial.
- Regresion de cuestionario, resultados, PDF, IA y plan.

## 11. Limites del alcance

No modificar las formulas oficiales de evaluacion.
No introducir nuevas ponderaciones.
No alterar permisos empresariales.
No sustituir el versionado metodologico existente.
No introducir dependencias externas innecesarias.

## 12. Implementacion definitiva

### 12.1. Persistencia

- Migracion: c60b8a2f419e.
- Componentes almacenados en ambit_components.
- Titulos descriptivos almacenados en indicators.title.
- Asociacion opcional mediante indicators.component_id.
- Restricciones de integridad entre componente y ambito.
- Conservacion de las relaciones historicas existentes.

### 12.2. Administracion metodologica

La administracion permite:

- Crear, consultar, editar y eliminar componentes.
- Configurar nombre, descripcion y orden.
- Asociar y desasociar indicadores.
- Configurar titulos descriptivos opcionales.
- Filtrar indicadores por componente.
- Consultar componentes e indicadores no asociados.
- Restringir modificaciones a metodologias DRAFT.
- Conservar las protecciones de PUBLISHED y ARCHIVED.
- Registrar las operaciones mediante auditoria.

### 12.3. Cuestionario

El cuestionario conserva las preguntas originales,
las opciones de respuesta y las reglas de evaluacion.

Cuando existen componentes o titulos descriptivos,
se incorpora contexto metodologico adicional.

El contexto incluye, cuando corresponde:

- Ambito.
- Componente tematico.
- Descripcion del componente.
- Titulo descriptivo del indicador.
- Progreso dentro del componente.

Las metodologias tradicionales conservan su
comportamiento sin requerir reclasificacion.

### 12.4. Resultados y analisis

El analisis por componentes utiliza las respuestas
persistidas de la evaluacion y su metodologia asociada.

Se presentan:

- Componentes ordenados.
- Puntuaciones analiticas.
- Cobertura de indicadores respondidos.
- Titulos y preguntas originales.
- Respuestas y niveles de madurez.
- Indicadores no asociados a componentes.

Los componentes vacios o sin respuestas muestran
una puntuacion no disponible.

Las puntuaciones oficiales de ambito y global
no se recalculan a partir de los componentes.

Los indicadores con titulo y sin componente tambien
pueden visualizarse sin crear agrupaciones artificiales.

### 12.5. Reporte corporativo PDF

El reporte incorpora analisis tematico cuando
la metodologia contiene componentes.

Incluye:

- Graficas de componentes.
- Puntuaciones y cobertura.
- Descripciones metodologicas.
- Detalle de indicadores.
- Titulos, preguntas y respuestas.
- Indicadores sin componente.

Se conserva el diseno corporativo existente.

Los indicadores con titulo y sin componente se
presentan sin generar graficas artificiales.

La paginacion admite contenido extenso y conserva
la navegacion interna del documento.

### 12.6. Interpretacion y recomendaciones IA

Los contextos enviados a los proveedores IA incorporan
informacion metodologica cuando esta disponible.

El contexto puede incluir:

- Ambito.
- Componente.
- Titulo del indicador.
- Pregunta original.
- Puntuacion persistida.
- Nivel de madurez.
- Cobertura del componente.

Las recomendaciones preservan las referencias a
indicadores y las brechas previamente identificadas.

La IA no modifica las puntuaciones oficiales,
no introduce nuevas ponderaciones y no sustituye
los resultados persistidos de una evaluacion.

### 12.7. Plan de mejora

Las tarjetas y los detalles de las acciones muestran
el contexto metodologico del indicador asociado.

La informacion se obtiene de la evaluacion seleccionada,
respetando su metodologia y contexto empresarial.

Los formularios permiten:

- Crear acciones con un indicador asociado.
- Reasignar indicadores.
- Eliminar la asociacion sin eliminar la accion.
- Conservar acciones sin indicador asociado.

El selector agrupa los indicadores respondidos por ambito.

El color del ambito se obtiene de la metodologia.
Se aplica un ajuste de contraste cuando corresponde,
con una relacion objetivo de 4.5:1 sobre fondo blanco.

El diseno original de los modales se conserva.

## 13. Validacion definitiva

Fecha de validacion: 2026-11-29.
Commit funcional validado: 72922a3.

| Suite | Aprobadas | Fallidas |
| --- | ---: | ---: |
| Backend - pytest | 1596 | 0 |
| Frontend - Jasmine/Karma | 1319 | 0 |
| E2E - Playwright | 42 | 0 |
| Total | 2957 | 0 |

Las cifras corresponden a las ejecuciones finales
de cada suite, sin sumar ejecuciones repetidas.

La compilacion de produccion finalizo correctamente.

Metricas de compilacion:

- Bundle inicial: 864.45 kB.
- Transferencia inicial estimada: 185.93 kB.
- Resultados: 742.08 kB.
- Cuestionario: 75.10 kB.
- Plan de mejora: 129.33 kB.

La regresion E2E se ejecuto con un servidor Angular
independiente y la API de desarrollo aislada.

Los 42 escenarios finalizaron sin reintentos.

Las 18 pruebas responsive no registraron
desbordamiento horizontal.

La validacion visual de indicadores con titulo
y sin componente obtuvo 9 de 9 comprobaciones
satisfactorias mediante simulacion en el navegador.

## 14. Integridad historica

La auditoria final de la base de desarrollo
se realizo mediante una transaccion de solo lectura.

Estado observado:

- Una metodologia publicada y activa.
- Tres ambitos.
- Treinta indicadores tradicionales.
- Noventa opciones de respuesta.
- Ocho evaluaciones.
- Ciento treinta respuestas de evaluaciones.
- Quince puntuaciones de ambito.
- Nueve acciones de mejora.
- Cero componentes registrados.
- Cero indicadores reclasificados.
- Cero asociaciones invalidas.

No se detectaron componentes temporales residuales.

Las pruebas de integracion verifican la conservacion
de puntuaciones oficiales durante las operaciones
de asociacion y analisis metodologico.

Las huellas de integridad de la auditoria final
constituyen una referencia del estado observado.
No se declara una comparacion criptografica completa
con el estado anterior a la historia.

## 15. Limitaciones y observaciones

- Persisten advertencias de dependencias de Backend.
- Persisten advertencias de presupuestos Angular.
- Persisten advertencias de dependencias CommonJS.
- Se observo NG0956 durante las pruebas Angular.
- Algunos escenarios unitarios registran errores HTTP
  y mensajes de iconos sin producir pruebas fallidas.
- El contraste de colores se calcula sobre fondo blanco.
- La calidad linguistica de proveedores IA reales
  no fue evaluada mediante estas pruebas.
- La regresion Playwright no sustituye una prueba
  integral contra una API y base de datos reales.
- Las validaciones visuales enriquecidas utilizaron
  simulaciones y no reclasificaron datos oficiales.
- El downgrade de la migracion elimina los campos
  y componentes incorporados; requiere respaldo
  si existen datos enriquecidos.

## 16. Historial de implementacion

| Commit | Alcance |
| --- | --- |
| d369541 | Modelos y migracion |
| f20378c | CRUD y validaciones |
| a83fa7d | Administracion metodologica |
| 20dfc69 | Cuestionario enriquecido |
| f782cba | Resultados por componentes |
| 7718aac | Indicadores con titulo sin componente |
| ddbce0f | Reporte corporativo PDF |
| 72922a3 | Contexto IA y plan de mejora |
