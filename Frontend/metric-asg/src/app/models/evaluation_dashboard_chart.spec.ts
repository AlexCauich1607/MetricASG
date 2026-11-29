
import { buildHistoricalChart } from './evaluation_dashboard_chart';
import { EvaluationDashboard } from './evaluation_dashboard';

describe('buildHistoricalChart', () => {
    const dashboard: EvaluationDashboard = {
        history: [
            {
                evaluation_id: 1,
                date: '2026-01-15',
                methodology_id: 1,
                methodology_version: '1.0',
                global_score: 7,
                global_delta: null,
                ambits: [
                    {
                        ambit_id: 1,
                        ambit_name: 'Ambiental',
                        score: 6,
                        delta: null
                    }
                ]
            },
            {
                evaluation_id: 2,
                date: '2026-02-15',
                methodology_id: 1,
                methodology_version: '1.0',
                global_score: 8,
                global_delta: 1,
                ambits: [
                    {
                        ambit_id: 1,
                        ambit_name: 'Ambiental',
                        score: 7,
                        delta: 1
                    }
                ]
            },
            {
                evaluation_id: 3,
                date: '2026-03-15',
                methodology_id: 2,
                methodology_version: '2.0',
                global_score: 9,
                global_delta: null,
                ambits: [
                    {
                        ambit_id: 1,
                        ambit_name: 'Ambiental',
                        score: 8,
                        delta: null
                    }
                ]
            }
        ]
    };

    it('separa las puntuaciones globales por metodología', () => {
        const result = buildHistoricalChart(dashboard);

        expect(result.labels.length).toBe(3);
        expect(result.datasets.length).toBe(2);
        expect(result.datasets[0].data).toEqual([
            { x: new Date('2026-01-15').getTime(), y: 7 },
            { x: new Date('2026-02-15').getTime(), y: 8 }
        ]);

        expect(result.datasets[1].data).toEqual([
            { x: new Date('2026-03-15').getTime(), y: 9 }
        ]);
    });

    it('obtiene las puntuaciones de un ámbito específico', () => {
        const result = buildHistoricalChart(dashboard, 1);

        expect(result.datasets[0].data.map(point => point.y)).toEqual([6, 7]);
        expect(result.datasets[1].data.map(point => point.y)).toEqual([8]);
    });

    it('conserva las puntuaciones nulas', () => {
        const data: EvaluationDashboard = {
            history: [
                {
                    ...dashboard.history[0],
                    global_score: null
                }
            ]
        };

        const result = buildHistoricalChart(data);

        expect(result.datasets[0].data).toEqual([
            { x: new Date('2026-01-15').getTime(), y: null }
        ]);
    });

    it('devuelve datasets vacíos cuando no hay evaluaciones', () => {
        const result = buildHistoricalChart({ history: [] });

        expect(result.labels).toEqual([]);
        expect(result.datasets).toEqual([]);
    });
    it('formatea correctamente fechas ISO con hora', () => {
        const data: EvaluationDashboard = {
            history: [
                {
                    ...dashboard.history[0],
                    date: '2026-11-02T17:30:00'
                }
            ]
        };

        const result = buildHistoricalChart(data);

        expect(result.labels).toEqual(['2/11/2026']);
    });

    /* HU-060-T02.1.1 - Historical series colors */

    it('conserva el azul institucional en la primera serie global', () => {
        const result = buildHistoricalChart(dashboard);

        expect(result.datasets[0].color).toBe('#00245D');
        expect(result.datasets[0].borderDash).toEqual([]);
    });

    it('utiliza el color base del ambito ambiental', () => {
        const result = buildHistoricalChart(
            dashboard,
            1,
            '#32A344'
        );

        expect(result.datasets[0].color).toBe('#32A344');
    });

    it('admite diferentes colores base de ambitos', () => {
        const social = buildHistoricalChart(
            dashboard,
            1,
            '#1464BC'
        );

        const governance = buildHistoricalChart(
            dashboard,
            1,
            '#442398'
        );

        expect(social.datasets[0].color).toBe('#1464BC');
        expect(governance.datasets[0].color).toBe('#442398');
    });

    it('diferencia metodologias mediante tonalidades', () => {
        const result = buildHistoricalChart(
            dashboard,
            1,
            '#32A344'
        );

        expect(result.datasets[0].color)
            .not.toBe(result.datasets[1].color);

        expect(result.datasets[1].color)
            .toMatch(/^#[0-9a-f]{6}$/i);
    });

    it('diferencia metodologias mediante patrones de linea', () => {
        const result = buildHistoricalChart(
            dashboard,
            1,
            '#32A344'
        );

        expect(result.datasets[0].borderDash).toEqual([]);
        expect(result.datasets[1].borderDash).toEqual([8, 5]);
    });

    it('conserva la paleta original si no existe color de ambito', () => {
        const result = buildHistoricalChart(dashboard, 1, '');

        expect(result.datasets[0].color).toBe('#00245D');
        expect(result.datasets[1].color).toBe('#008C95');
    });

    it('utiliza la paleta original si el color es invalido', () => {
        const result = buildHistoricalChart(
            dashboard,
            1,
            'invalid-color'
        );

        expect(result.datasets[0].color).toBe('#00245D');
        expect(result.datasets[1].color).toBe('#008C95');
    });

    it('acepta colores hexadecimales con espacios externos', () => {
        const result = buildHistoricalChart(
            dashboard,
            1,
            '  #32A344  '
        );

        expect(result.datasets[0].color).toBe('#32A344');
    });

    it('no modifica puntuaciones ni fechas al cambiar los colores', () => {
        const original = buildHistoricalChart(dashboard, 1);

        const colored = buildHistoricalChart(
            dashboard,
            1,
            '#32A344'
        );

        expect(colored.labels).toEqual(original.labels);

        expect(
            colored.datasets.map(dataset => dataset.data)
        ).toEqual(
            original.datasets.map(dataset => dataset.data)
        );

        expect(
            colored.datasets.map(dataset => dataset.label)
        ).toEqual(
            original.datasets.map(dataset => dataset.label)
        );
    });
});
