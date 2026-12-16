import math
import re
from copy import deepcopy
from datetime import date, datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
from zoneinfo import ZoneInfo

from app.core.config import settings

from app.reports.thematic_presentation import (
    build_thematic_context,
)

PLAN_STATUS = [('COMPLETED','Completadas','#487C25'),('IN_PROGRESS','En progreso','#315D91'),('PENDING','Pendientes','#94A3B8'),('CANCELLED','Canceladas','#64748B')]
PLAN_PRIORITY = [('HIGH','Alta','#B91C1C'),('MEDIUM','Media','#9A6700'),('LOW','Baja','#64748B')]

REPORT_LAYOUT = [{'id': 'executive-summary', 'title': 'Resumen ejecutivo', 'description': 'Visión general y principales resultados', 'eyebrow': 'Visión general', 'pages': ['Resumen ejecutivo']}, {'id': 'asg-performance', 'title': 'Desempeño ASG', 'description': 'Resultados ambientales, sociales y de gobernanza', 'eyebrow': 'Análisis de resultados', 'pages': ['Desempeño ASG', 'Desempeño ambiental', 'Desempeño social', 'Desempeño de gobernanza']}, {'id': 'historical-analysis', 'title': 'Evolución histórica', 'description': 'Tendencias y comparaciones metodológicas', 'eyebrow': 'Evolución empresarial', 'pages': ['Evolución histórica', 'Comparativa de evaluaciones']}, {'id': 'benchmark', 'title': 'Benchmarking empresarial', 'description': 'Posicionamiento frente al grupo de referencia', 'eyebrow': 'Referencia empresarial', 'pages': ['Benchmarking empresarial']}, {'id': 'findings', 'title': 'Hallazgos y recomendaciones', 'description': 'Observaciones y oportunidades de mejora', 'eyebrow': 'Diagnóstico estratégico', 'pages': ['Hallazgos y recomendaciones', 'Recomendaciones']}, {'id': 'improvement-plan', 'title': 'Plan de mejora', 'description': 'Acciones estratégicas y seguimiento', 'eyebrow': 'Gestión y seguimiento', 'pages': ['Plan de mejora', 'Detalle de acciones de mejora']}, {'id': 'conclusions', 'title': 'Conclusiones', 'description': 'Síntesis del diagnóstico empresarial', 'eyebrow': 'Síntesis del diagnóstico', 'pages': ['Conclusiones']}, {'id': 'methodology', 'title': 'Notas metodológicas', 'description': 'Alcance, criterios y limitaciones', 'eyebrow': 'Información metodológica', 'pages': ['Notas metodológicas']}]

def build_performance(ambits, maximum):

    assert maximum > 0
    assert math.isfinite(maximum)
    assert len(ambits) == 3

    ambits = deepcopy(ambits)

    for ambit in ambits:

        assert re.fullmatch(
            r"#[0-9A-Fa-f]{6}",
            ambit["color"],
        )

        score = ambit["score"]

        if score is not None:

            assert math.isfinite(score)
            assert 0 <= score <= maximum

            ambit["bar_width"] = (
                score / maximum * 200
            )

        else:

            ambit["bar_width"] = None

    valid = [
        ambit for ambit in ambits
        if ambit["score"] is not None
    ]

    radar_available = len(valid) == len(ambits)

    # Usar la misma precision de presentacion para
    # identificar empates visualmente coherentes.

    def displayed_score(value):

        return Decimal(str(value)).quantize(
            Decimal("0.01"),
            rounding=ROUND_HALF_UP,
        )

    maximum_score = (
        max(displayed_score(a["score"]) for a in valid)
        if valid else None
    )

    minimum_score = (
        min(displayed_score(a["score"]) for a in valid)
        if valid else None
    )

    highest = [
        a["name"] for a in valid
        if displayed_score(a["score"]) == maximum_score
    ]

    lowest = [
        a["name"] for a in valid
        if displayed_score(a["score"]) == minimum_score
    ]

    uniform = (
        radar_available
        and maximum_score == minimum_score
    )

    center_x = 220
    center_y = 115
    radius = 80

    angles = [
        -math.pi / 2,
        math.pi / 6,
        5 * math.pi / 6,
    ]

    def point(angle, ratio=1):

        return (
            center_x + math.cos(angle) * radius * ratio,
            center_y + math.sin(angle) * radius * ratio,
        )

    def serialize(points):

        return " ".join(
            f"{x:.3f},{y:.3f}"
            for x, y in points
        )

    rings = [
        serialize([
            point(angle, ratio)
            for angle in angles
        ])
        for ratio in [.2, .4, .6, .8, 1]
    ]

    axes = [
        {"x": x, "y": y}
        for x, y in [
            point(angle)
            for angle in angles
        ]
    ]

    points = []
    labels = []
    polygon = ""

    if radar_available:

        for ambit, angle in zip(ambits, angles):

            x, y = point(
                angle,
                ambit["score"] / maximum,
            )

            points.append({
                "x": x,
                "y": y,
                "color": ambit["color"],
            })

        polygon = serialize([
            (p["x"], p["y"])
            for p in points
        ])

        label_positions = [
            (220, 15, "middle"),
            (307, 162, "start"),
            (133, 162, "end"),
        ]

        for ambit, position in zip(
            ambits,
            label_positions,
        ):

            x, y, anchor = position

            labels.append({
                "x": x,
                "y": y,
                "anchor": anchor,
                "name": ambit["name"],
                "score": f"{ambit['score']:.2f}",
                "color": ambit["color"],
            })

    radar_ticks = [
        {
            "label": f"{maximum * i / 5:g}",
            "y": center_y - radius * i / 5 + 3,
        }
        for i in range(1, 6)
    ]

    axis_ticks = [
        f"{maximum * i / 5:g}"
        for i in range(6)
    ]

    return {
        "ambits": ambits,
        "radar_available": radar_available,
        "uniform": uniform,
        "highest": highest,
        "lowest": lowest,
        "maximum_score": maximum_score,
        "minimum_score": minimum_score,
        "rings": rings,
        "axes": axes,
        "points": points,
        "polygon": polygon,
        "labels": labels,
        "radar_ticks": radar_ticks,
        "axis_ticks": axis_ticks,
    }

def historical_number(value):
    if value is None:
        return "N/D"
    return str(Decimal(str(value)).quantize(Decimal(".01"), rounding=ROUND_HALF_UP))

def historical_delta(current, previous):
    if current is None or previous is None:
        return None
    return float((Decimal(str(current))-Decimal(str(previous))).quantize(Decimal(".01"), rounding=ROUND_HALF_UP))

def historical_delta_label(delta):
    return "N/D" if delta is None else (f"{delta:+.2f}" if delta else "0.00")

def historical_data(current, candidates, current_ambits, minimum, maximum):
    key = lambda e: (e["date"],e["evaluation_id"])
    eligible = sorted([e for e in candidates if e["company_id"]==current["company_id"] and e["status"]=="COMPLETED" and key(e)<key(current)], key=key)
    same = [e for e in eligible if e["methodology_id"]==current["methodology_id"]]
    previous = same[-1] if same else None
    valid = bool(previous and previous["ambits"].keys()==current["ambits"].keys() and all(e["global_score"] is not None and all(a["score"] is not None for a in e["ambits"].values()) for e in (previous,current)))
    delta = historical_delta(current["global_score"],previous["global_score"]) if valid else None
    message = "" if valid else ("Información histórica incompleta: no existe una diferencia válida." if previous else "Existen antecedentes de otra metodología, sin referencia comparable." if eligible else "Primera evaluación disponible: referencia inicial.")
    rows=[]
    for e in reversed(eligible+[current]):
        rows.append(dict(id_label=f"#{e['evaluation_id']:03d}",date_label=e["date"].strftime("%d/%m/%Y"),version=e["version"],score_label=historical_number(e["global_score"]),maturity_label=e["global_maturity"] or "N/D",reference="Actual" if e is current else "Misma versión" if e["methodology_id"]==current["methodology_id"] else "Otra versión",current=e is current))
    series=same+[current]
    # Bound the plotted window, never the history table.
    window=series[-12:]
    span=max(1,(window[-1]["date"]-window[0]["date"]).days)
    points=[]; segments=[]; missing=[]; last=None
    for i,e in enumerate(window):
        v=e["global_score"]
        x = 48+376*(e["date"]-window[0]["date"]).days/span if len(window)>1 else 236
        label = len(window)<=5 or i in (0,len(window)-1)
        if v is None:
            missing.append(dict(x=x,date=e["date"].strftime("%m/%y"),label=label))
            last=None
            continue
        point=dict(x=x,y=130-(v-minimum)*108/(maximum-minimum),score=historical_number(v),date=e["date"].strftime("%m/%y"),label=label)
        points.append(point)
        if last is not None: segments.append((last,point))
        last=point
    comparison=[]
    for i,a in enumerate(current_ambits,1):
        c=current["ambits"][a["id"]]
        row=dict(name=a["name"],color=a["color"],current=c["score"],current_maturity=c["maturity"])
        if valid:
            p=previous["ambits"][a["id"]]
            d=historical_delta(c["score"],p["score"])
            row.update(previous=p["score"],previous_maturity=p["maturity"],delta=historical_delta_label(d),delta_color="#487C25" if d>0 else "#B91C1C" if d<0 else "#64748B",change="Sin cambio" if p["maturity"]==c["maturity"] else "Aumentó" if c["score"]>p["score"] else "Disminuyó")
        comparison.append(row)
    insight = ""
    if valid:
        parts = []
        for label, predicate in [("Mejora",lambda d:d>0),("Reducción",lambda d:d<0),("Sin variación",lambda d:d==0)]:
            names = [r["name"] for r in comparison if predicate(float(r["delta"]))]
            if names: parts.append(label + ": " + ", ".join(names) + ".")
        changes = [r for r in comparison if r["change"] != "Sin cambio"]
        parts.extend(f"{r['name']}: madurez de {r['previous_maturity']} a {r['current_maturity']}." for r in changes)
        if not changes: parts.append("Los niveles de madurez se mantienen.")
        insight = " ".join(parts)
    delta_state = "unavailable" if delta is None else "positive" if delta>0 else "negative" if delta<0 else "neutral"
    return dict(rows=rows,points=points,segments=segments,missing=missing,delta_state=delta_state,valid=valid,delta=delta,message=message,comparison=comparison,insight=insight,kpis=[("Resultado actual",historical_number(current["global_score"]),current["date"].strftime("%d/%m/%Y")),("Anterior comparable",historical_number(previous["global_score"]) if valid else "N/D",previous["date"].strftime("%d/%m/%Y") if valid else "Sin referencia válida"),("Variación global",historical_delta_label(delta),{"positive":"Incremento · puntos ASG","negative":"Reducción · puntos ASG","neutral":"Sin cambios · puntos ASG","unavailable":"No disponible"}[delta_state])],previous=previous,window_count=len(window),series_count=len(series))

def benchmark_data(summary, response, methodology_id, minimum, maximum):
    assert set(response)=={"available","methodology_id","global_average","ambits"}
    assert response["methodology_id"]==methodology_id
    available=response["available"]
    average=response["global_average"]
    assert (average is not None)==available
    assert available or not response["ambits"]
    def score_valid(value):
        return isinstance(value,(int,float)) and not isinstance(value,bool) and minimum <= value <= maximum
    assert score_valid(summary["score"])
    assert average is None or score_valid(average)
    peers={}
    for item in response["ambits"]:
        assert set(item)=={"ambit_id","name","letter","average"}
        assert item["ambit_id"] not in peers and score_valid(item["average"])
        peers[item["ambit_id"]]=item["average"]
    rows=[]
    for i,ambit in enumerate(summary["ambits"],1):
        # Synthetic IDs match historical_fixture; production uses persisted IDs.
        external=peers.get(ambit["id"])
        own=ambit["score"]
        delta=historical_delta(own,external)
        rows.append(dict(name=ambit["name"],color=ambit["color"],own=own,average=external,
            delta=historical_delta_label(delta),delta_color="#487C25" if delta is not None and delta>0 else "#B91C1C" if delta is not None and delta<0 else "#64748B"))
    delta=historical_delta(summary["score"],average)
    state="unavailable" if delta is None else "positive" if delta>0 else "negative" if delta<0 else "neutral"
    if available:
        parts=[{"positive":"La puntuación global supera el promedio del grupo.","negative":"La puntuación global es inferior al promedio del grupo.","neutral":"La diferencia global es de 0.00 puntos a la precisión mostrada."}[state]]
        for label,predicate in [("Por encima",lambda x:x>0),("Por debajo",lambda x:x<0),("Sin diferencia",lambda x:x==0)]:
            names=[r["name"] for r in rows if r["average"] is not None and r["own"] is not None and predicate(float(r["delta"]))]
            if names: parts.append(label+": "+", ".join(names)+".")
        missing=[r["name"] for r in rows if r["average"] is None]
        if missing: parts.append("Sin referencia por ámbito: "+", ".join(missing)+".")
        insight=" ".join(parts)
    else:
        insight="Se conservan los resultados propios; no se calculan diferencias frente al grupo."
    return dict(available=available,availability="Disponible" if available else "No disponible",state=state,rows=rows,insight=insight,kpis=[("Empresa evaluada",historical_number(summary["score"]),"Resultado global"),("Grupo de referencia",historical_number(average),"Promedio global agregado"),("Diferencia global",historical_delta_label(delta),"Puntos ASG" if available else "No disponible")])

def findings_data(details, recommendations, role, evaluation_id, levels):
    rows=[dict(ind, ambit=d['letter']) for d in details for ind in d['indicators']]
    valid=[r for r in rows if r.get('score') is not None and r.get('maturity') in dict(levels)]
    counts=[dict(name=n,color=c,count=sum(r['maturity']==n for r in valid)) for n,c in levels]
    offset=0
    for l in counts:
        l['percent']=l['count']*100/len(valid) if valid else 0
        l['x']=offset; offset+=l['percent']*4
    ambits=[]
    for d in details:
        subset=[r for r in valid if r['ambit']==d['letter']]
        ambits.append(dict(name=d['name'],letter=d['letter'],score=historical_number(d['score']),color=d['color'],maturity=d['maturity'],total=len(subset),basic=sum(r['maturity']=='Básico' for r in subset),advanced=sum(r['maturity']=='Avanzado' for r in subset),feedback=any(p.strip() for p in d['feedback'])))
    allowed=role in ('COMPANY_ADMIN','ASG_MANAGER','ADMIN')
    public=[]
    if allowed:
        for r in sorted(recommendations,key=lambda r:r['id']):
            if r['evaluation_id']!=evaluation_id or r['status'] not in ('PENDING','ACCEPTED'): continue
            assert r['priority'] in ('LOW','MEDIUM','HIGH')
            public.append({k:r[k] for k in ('id','indicator_code','title','description','gap_description','justification','priority','status','improvement_action_id')})
    return dict(levels=counts,total=len(valid),unknown=len(rows)-len(valid),missing=[d['name'] for d in details if not d['indicators']],ambits=ambits,opportunities=[r for r in valid if r['maturity']=='Básico'],authorized=allowed,recommendations=public)

def plan_data(raw, evaluation_id, catalog, cutoff, names):
    actions=[a for a in raw if a['evaluation_id']==evaluation_id]
    assert len({a['id'] for a in actions})==len(actions)
    assert all(a['status'] in {x[0] for x in PLAN_STATUS} and a['priority'] in {x[0] for x in PLAN_PRIORITY} and (a['indicator_id'] is None or a['indicator_id'] in catalog) for a in actions)
    total=len(actions)
    counts={k:sum(a['status']==k for a in actions) for k,_,_ in PLAN_STATUS}
    active_total=total-counts['CANCELLED']; completed=counts['COMPLETED']
    progress=round(completed/active_total*100,2) if active_total else 0.0
    open_actions=[a for a in actions if a['status'] in ('PENDING','IN_PROGRESS')]
    days=[(a['target_date']-cutoff).days for a in open_actions]
    groups=[]
    for name in (*names,'Sin indicador asociado'):
        subset=[a for a in actions if catalog.get(a['indicator_id'],'Sin indicador asociado')==name]
        c=sum(a['status']=='COMPLETED' for a in subset); x=sum(a['status']=='CANCELLED' for a in subset); n=len(subset)
        groups.append(dict(name=name,total=n,cancelled=x,completed=c,progress=round(c/(n-x)*100,2) if n>x else 0.0))
    insight='No hay acciones registradas.' if not total else 'Todas las acciones están canceladas; no hay acciones computables.' if not active_total else 'Todas las acciones computables están completadas.' if completed==active_total else f'Quedan {len(open_actions)} acciones por completar.'
    result=dict(actions=actions,total=total,active_total=active_total,completed=completed,cancelled=counts['CANCELLED'],pending=counts['PENDING'],in_progress=counts['IN_PROGRESS'],progress=progress,insight=insight,states=[dict(name=n,count=counts[k],color=c,width=200*counts[k]/total if total else 0) for k,n,c in PLAN_STATUS],priorities=[dict(name=n,color=c,count=sum(a['priority']==k for a in open_actions)) for k,n,c in PLAN_PRIORITY],groups=groups,overdue=sum(d<0 for d in days),due=sum(0<=d<=7 for d in days),later=sum(d>7 for d in days))
    assert sum(r['total'] for r in groups)==total
    assert sum(r['count'] for r in result['priorities'])==len(open_actions)==result['overdue']+result['due']+result['later']
    return result

def conclusion_data(case):
    summary, perf, history, bench, findings, plan = (case[k] for k in ('summary','performance','history','benchmark','findings','plan'))
    score = summary['score']; maturity = summary['maturity'] or 'N/D'
    valid = [a for a in perf['ambits'] if a['score'] is not None]
    if len(valid)<2:
        relative = 'No hay suficientes puntuaciones para comparar ámbitos.'
    elif perf['maximum_score']==perf['minimum_score']:
        relative = 'Los ámbitos con puntuación disponible presentan resultados equivalentes a la precisión mostrada.'
    else:
        relative = f"Mayor puntuación: {', '.join(perf['highest'])} ({perf['maximum_score']:.2f}). Menor puntuación: {', '.join(perf['lowest'])} ({perf['minimum_score']:.2f})."
    if len(valid)<len(perf['ambits']): relative += ' Comparación limitada a los ámbitos con puntuación disponible.'
    counts = {r['name']:r['count'] for r in findings['levels']}
    if findings['total']:
        indicators = f"Entre {findings['total']} indicadores con datos disponibles, {counts.get('Avanzado',0)} están en nivel avanzado y {counts.get('Básico',0)} en nivel básico."
        basic = [f"{a['name']}: {a['basic']}" for a in findings['ambits'] if a['basic']]
        indicators += (' Indicadores básicos por ámbito: '+', '.join(basic)+'.') if basic else ' No se identifican indicadores básicos entre los datos disponibles.'
    else: indicators = 'No hay indicadores con puntuación y madurez disponibles.'
    if findings['missing']: indicators += ' Desglose no disponible: '+', '.join(findings['missing'])+'.'
    if findings['unknown']: indicators += f" {findings['unknown']} registros sin datos suficientes."
    colors={'positive':'#487C25','negative':'#B91C1C','neutral':'#64748B','unavailable':'#64748B'}
    hs=history['delta_state']; bs=bench['state']
    htext=history['message'] if not history['valid'] else {'positive':'Incremento respecto a la evaluación anterior comparable.','negative':'Reducción respecto a la evaluación anterior comparable.','neutral':'Sin variación a la precisión mostrada respecto a la evaluación anterior comparable.'}[hs]
    if not plan['total']:
        pt='No hay acciones de mejora registradas.'; step='Revisar las oportunidades identificadas y valorar su incorporación al plan.'
    elif not plan['active_total']:
        pt='Todas las acciones están canceladas; no hay acciones computables.'; step='Revisar la pertinencia de definir nuevas acciones de mejora.'
    else:
        pt=f"{plan['completed']} de {plan['active_total']} acciones computables completadas."
        if plan['cancelled']: pt+=' '+('1 cancelada excluida.' if plan['cancelled']==1 else f"{plan['cancelled']} canceladas excluidas.")
        if plan['pending']+plan['in_progress']:
            pt+=f" Acciones próximas a vencer (0–7 días): {plan['due']}."
            step='Revisar las acciones abiertas y sus fechas objetivo.' if not plan['overdue'] else 'Revisar las acciones vencidas y sus fechas objetivo.'
        else: step='Verificar los resultados en evaluaciones posteriores; completar acciones no acredita por sí mismo una mejora ASG.'
    return dict(score=f"{score:.2f} / {summary['maximum']:g}" if score is not None else 'N/D',maturity=maturity,global_text=f"La evaluación registra {score:.2f} puntos y un nivel de madurez {maturity.lower()}." if score is not None and maturity!='N/D' else 'Resultado global o madurez no disponible en su totalidad.',balance=[('Desempeño relativo',relative,'#315D91'),('Madurez de los indicadores',indicators,'#9A6700' if counts.get('Básico',0) else '#64748B')],references=[('Comparación histórica',history['kpis'][2][1]+(' puntos' if history['valid'] else ''),htext,colors[hs]),('Referencia empresarial',bench['kpis'][2][1]+(' puntos' if bench['available'] else ''),bench['insight'],colors[bs])],kpis=[('Avance del plan',f"{plan['progress']:.2f}%" if plan['total'] else 'Sin acciones'),('Por completar',plan['pending']+plan['in_progress']),('Vencidas',plan['overdue'])],plan_text=pt,next_step=step)

def methodology_data(levels, cutoff):
    if not levels or levels[-1][2] <= levels[0][1]:
        raise ValueError('Invalid methodology scale')
    span = levels[-1][2] - levels[0][1]
    rows = []
    for i, (name, lower, upper, color) in enumerate(levels):
        if upper <= lower or (i and lower != levels[i-1][2]):
            raise ValueError('Non-contiguous methodology levels')
        rows.append(dict(name=name, color=color, width=(upper-lower)/span*100,
            interval=f'{lower:.2f} a {"" if i == len(levels)-1 else "menos de "}{upper:.2f}'))
    return dict(levels=rows, cutoff=cutoff.strftime('%d/%m/%Y'))


def build_context(data):
    """Convert a persisted snapshot to the approved editorial context."""
    d = deepcopy(data)
    eid = int(d['evaluation_id'])
    operational_tz = ZoneInfo(settings.reminder_timezone)
    raw_generated_at = d.get('generated_at')
    if isinstance(raw_generated_at, datetime):
        ref_dt = (
            raw_generated_at.astimezone(operational_tz)
            if raw_generated_at.tzinfo is not None
            else raw_generated_at.replace(tzinfo=timezone.utc).astimezone(operational_tz)
        )
    else:
        ref_dt = datetime.now(timezone.utc).astimezone(operational_tz)
    cutoff = ref_dt.date()
    levels = [(l['name'], l['minimum'], l['maximum'], l['color'] or '#64748B') for l in d['maturity_levels']]
    notes = methodology_data(levels, cutoff)
    minimum, maximum = levels[0][1], levels[-1][2]
    notes['minimum'] = minimum
    def color(value):
        return value if isinstance(value,str) and re.fullmatch(r'#[0-9a-fA-F]{6}',value) else '#64748B'
    def as_date(value):
        return value if isinstance(value,date) else datetime.fromisoformat(value)
    ambits=[]; details=[]
    for a in sorted(d['ambits'], key=lambda a: 'ASG'.index(a['letter'])):
        letter=a['letter']; score=a['score']
        if score is None:
            raise ValueError('Completed report requires persisted ambit scores')
        base=dict(id=a['ambit_id'],letter=letter,name=a['ambit_name'],score=score,color=color(a['color']),tint={'A':'#E8F1DF','S':'#E5EDF7','G':'#F0EAF7'}[letter],maturity=a['maturity_level'] or 'N/D')
        ambits.append(base)
        indicators=[dict(i,bar_width=i['score']/maximum*200,maturity_color=color(i['maturity_color'])) for i in d['indicator_catalog'].values() if i['ambit_id']==base['id'] and i['score'] is not None]
        details.append(dict(base, maximum=maximum, percentage=round(score/maximum*100),gauge_length=213.6283*score/maximum,indicators=indicators,groups=[],distribution=[dict(name=n,color=color(c),count=sum(i['maturity']==n for i in indicators)) for n,_,_,c in levels],feedback=[a['feedback']] if a['feedback'] else []))
        details[-1].update(
            build_thematic_context(
                a,
                d['indicator_catalog'],
                maximum,
            )
        )
    if [a['letter'] for a in ambits]!=list('ASG') or d['global_score'] is None:
        raise ValueError('Report requires complete persisted ASG scores')
    summary=dict(score=d['global_score'],maximum=maximum,maturity=d['global_maturity'] or 'N/D',ambits=ambits)
    perf=build_performance(ambits,maximum)
    current=dict(evaluation_id=eid,date=as_date(d['evaluation_date']),company_id=d['company_id'],status='COMPLETED',methodology_id=d['methodology_id'],version=str(d['methodology_version']),global_score=d['global_score'],global_maturity=d['global_maturity'],ambits={a['id']:dict(score=a['score'],maturity=a['maturity']) for a in ambits})
    history=historical_data(current,d['history'],ambits,minimum,maximum)
    history['ticks']=[minimum+(maximum-minimum)*i/4 for i in range(5)]
    bench=benchmark_data(summary,d['benchmark'],d['methodology_id'],minimum,maximum)
    recs=[dict(r,indicator_code=d['indicator_catalog'][r['indicator_id']]['code']) for r in d['recommendations']]
    findings=findings_data(details,recs,d['role'],eid,[(n,color(c)) for n,_,_,c in reversed(levels)])
    catalog={k:i['ambit_name'] for k,i in d['indicator_catalog'].items()}
    actions=[dict(a,evaluation_id=eid,target_date=date.fromisoformat(a['target_date'])) for a in d['actions']]
    plan=plan_data(actions,eid,catalog,cutoff,[a['name'] for a in ambits])
    plan['actions'].sort(key=lambda a:a['id']);plan['action_ids']=[a['id'] for a in plan['actions']]
    for a in plan['actions']:
        i=d['indicator_catalog'].get(a['indicator_id'],{})
        a.update(ambit_name=i.get('ambit_name','Sin indicador asociado'),ambit_color=color(i.get('ambit_color')),indicator_code=i.get('code'),date_label=a['target_date'].strftime('%d/%m/%Y'))
        a['priority_label'],a['priority_color']=next((n,c) for k,n,c in PLAN_PRIORITY if k==a['priority'])
        a['status_label']={'PENDING':'Pendiente','IN_PROGRESS':'En progreso','COMPLETED':'Completada','CANCELLED':'Cancelada'}[a['status']]
        a['status_color']=next(c for k,n,c in PLAN_STATUS if k==a['status'])
        days=(a['target_date']-cutoff).days
        a['temporal_label'],a['temporal_color']=('No aplicable','#64748B') if a['status'] in ('COMPLETED','CANCELLED') else ('Vencida','#B91C1C') if days<0 else ('Próxima a vencer','#9A6700') if days<=7 else ('En plazo','#487C25')
    summary.update(delta=history['delta'],progress=plan["progress"],completed_actions=plan['completed'],total_actions=plan['active_total'],observations=[f"Mayor puntuación: {', '.join(perf['highest'])}.",plan['insight']])
    result=dict(summary=summary,performance=perf,ambit_details=details,history=history,benchmark=bench,findings=findings,plan=plan,method_notes=notes,report_layout=deepcopy(REPORT_LAYOUT))
    result['conclusion']=conclusion_data(result)
    return result
