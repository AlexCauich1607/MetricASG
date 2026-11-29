from datetime import datetime
from pathlib import Path
from jinja2 import Environment, FileSystemLoader, StrictUndefined
from app.reports.presentation import build_context
from app.reports.sections import REPORT_SECTIONS
from app.reports.navigation import validate_report_navigation
from app.reports.paths import TEMPLATES_DIR

def sample():
    ambits=[dict(ambit_id=i,letter=l,ambit_name=n,score=8.0,color=c,maturity_level='Intermedio',feedback='Retroalimentación de prueba') for i,l,n,c in [(101,'A','Ambiental','#5D9732'),(202,'S','Social','#315D91'),(303,'G','Gobernanza','#8261B2')]]
    catalog={i:dict(ambit_id=a['ambit_id'],code=a['letter']+'01',title='Indicador',question='Pregunta',score=8,maturity='Intermedio',maturity_color='#315D91',ambit_name=a['ambit_name'],ambit_color=a['color']) for i,a in enumerate(ambits,1)}
    return dict(evaluation_id=81,evaluation_date=datetime(2026,11,28),company_id=7,methodology_id=9,methodology_version='1.0',global_score=8.,global_maturity='Intermedio',ambits=ambits,history=[],benchmark=dict(available=False,methodology_id=9,global_average=None,ambits=[]),recommendations=[],role='COMPANY_ADMIN',indicator_catalog=catalog,actions=[],maturity_levels=[dict(name=n,minimum=lo,maximum=hi,color=c) for n,lo,hi,c in [('Básico',6,7.5,'#9A6700'),('Intermedio',7.5,9.5,'#315D91'),('Avanzado',9.5,10,'#487C25')]])

def test_render():
    d=sample(); context=build_context(d)
    context.update(title='Reporte corporativo ASG',company='Empresa de prueba',evaluation_id='081',evaluation_date='28/11/2026',methodology='MetricASG V1',generated_date='29/11/2026',year='2026',sector=None,size=None,sections=REPORT_SECTIONS,company_class='')
    env=Environment(loader=FileSystemLoader(str(TEMPLATES_DIR)),undefined=StrictUndefined,autoescape=True)
    html=env.get_template('full_report.html').render(context)
    validate_report_navigation(html)
    assert 'Datos experimentales' not in html
    assert 'Composición editorial provisional' not in html

if __name__=='__main__':
    test_render()
    print('APPROVED COMPOSITION: HTML AND NAVIGATION OK')


def test_populated():
    d=sample()
    d['history']=[dict(evaluation_id=55,date=datetime(2026,10,1),company_id=7,status='COMPLETED',methodology_id=9,version='1.0',global_score=7.,global_maturity='Básico',ambits={a['ambit_id']:dict(score=7.,maturity='Básico') for a in d['ambits']})]
    d['benchmark']=dict(available=True,methodology_id=9,global_average=7.5,ambits=[dict(ambit_id=101,name='Ambiental',letter='A',average=7.5)])
    d['actions']=[dict(id=90,indicator_id=1,title='Acción registrada',gap_description='Brecha',description='Descripción',priority='HIGH',responsible='Equipo',target_date='2026-11-30',status='PENDING')]
    d['recommendations']=[dict(id=91,evaluation_id=81,indicator_id=1,title='Propuesta',description='Descripción',gap_description='Brecha',justification='Justificación',priority='HIGH',status='ACCEPTED',improvement_action_id=90)]
    c=build_context(d)
    assert c['history']['delta']==1
    assert c['benchmark']['rows'][0]['average']==7.5
    assert c['plan']['action_ids']==[90]
    assert len(c['findings']['recommendations'])==1
    c.update(title='Reporte corporativo ASG',company='Empresa de prueba',evaluation_id='081',evaluation_date='28/11/2026',methodology='MetricASG V1',generated_date='29/11/2026',year='2026',sector=None,size=None,sections=REPORT_SECTIONS,company_class='')
    env=Environment(loader=FileSystemLoader(str(TEMPLATES_DIR)),undefined=StrictUndefined,autoescape=True)
    html=env.get_template('full_report.html').render(c)
    validate_report_navigation(html)
    assert 'Acción registrada' in html
    d['role']='COLLABORATOR'
    assert not build_context(d)['findings']['recommendations']
