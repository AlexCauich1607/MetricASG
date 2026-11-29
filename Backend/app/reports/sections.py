"""Canonical corporate report section catalogue."""

from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class ReportSection:
    """Immutable editorial section metadata."""

    id: str
    title: str
    description: str


REPORT_SECTIONS: tuple[ReportSection, ...] = (
    ReportSection(
        id='executive-summary',
        title='Resumen ejecutivo',
        description='Visión general y principales resultados',
    ),
    ReportSection(
        id='asg-performance',
        title='Desempeño ASG',
        description='Resultados ambientales, sociales y de gobernanza',
    ),
    ReportSection(
        id='historical-analysis',
        title='Evolución histórica',
        description='Tendencias y comparaciones metodológicas',
    ),
    ReportSection(
        id='benchmark',
        title='Benchmarking empresarial',
        description='Posicionamiento frente al grupo de referencia',
    ),
    ReportSection(
        id='findings',
        title='Hallazgos y recomendaciones',
        description='Observaciones y oportunidades de mejora',
    ),
    ReportSection(
        id='improvement-plan',
        title='Plan de mejora',
        description='Acciones estratégicas y seguimiento',
    ),
    ReportSection(
        id='conclusions',
        title='Conclusiones',
        description='Síntesis del diagnóstico empresarial',
    ),
    ReportSection(
        id='methodology',
        title='Notas metodológicas',
        description='Alcance, criterios y limitaciones',
    ),
)
