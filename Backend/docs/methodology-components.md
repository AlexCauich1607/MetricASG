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

La migracion sera aditiva.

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
