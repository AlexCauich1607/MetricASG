
import { EvaluationDashboard } from './evaluation_dashboard';
import { HistoricalTrendDataset } from '../shared/historical-trend-chart/historical-trend-chart.component';

function getTimestamp(date: string | null): number | null {
    if (!date) {
        return null;
    }

    const timestamp = new Date(date).getTime();

    return Number.isFinite(timestamp) ? timestamp : null;
}

/* HU-060-T02.1.1 - Methodology series presentation */

function getSeriesColor(
    baseColor: string,
    index: number
): string {
    const color = baseColor.trim();

    if (!/^#[0-9a-f]{6}$/i.test(color)) {
        return '#00245D';
    }

    const variations = [0, -0.25, 0.15, -0.40, 0.25];
    const variation = variations[index % variations.length];

    if (variation === 0) {
        return color;
    }

    const hex = color.slice(1);

    const channels = [
        parseInt(hex.slice(0, 2), 16),
        parseInt(hex.slice(2, 4), 16),
        parseInt(hex.slice(4, 6), 16)
    ];

    const adjusted = channels.map(channel => {
        const target = variation > 0 ? 255 : 0;

        return Math.round(
            channel +
            (target - channel) * Math.abs(variation)
        );
    });

    return '#' + adjusted.map(
        channel => channel.toString(16).padStart(2, '0')
    ).join('').toUpperCase();
}

function getSeriesDash(index: number): number[] {
    const patterns: number[][] = [
        [],
        [8, 5],
        [3, 4],
        [10, 4, 3, 4],
        [2, 3]
    ];

    const cycle = Math.floor(index / patterns.length);
    const pattern = patterns[index % patterns.length];

    if (cycle === 0) {
        return [...pattern];
    }

    return [
        ...(pattern.length ? pattern : [12, 4]),
        2 + cycle * 2,
        4
    ];
}

export interface HistoricalDashboardChart {
    labels: string[];
    datasets: HistoricalTrendDataset[];
}

export function buildHistoricalChart(
    dashboard: EvaluationDashboard,
    ambitId?: number,
    baseColor?: string
): HistoricalDashboardChart {
    const evaluations = dashboard.history;

    const labels = evaluations.map(evaluation => {
        if (!evaluation.date) {
            return 'Sin fecha';
        }

        const date = new Date(evaluation.date);

        return Number.isNaN(date.getTime())
            ? 'Fecha inválida'
            : date.toLocaleDateString('es-MX');
    });

    const methodologyIds = [
        ...new Set(evaluations.map(evaluation => evaluation.methodology_id))
    ];

    const colors = [
        '#00245D',
        '#008C95',
        '#9B59B6',
        '#E67E22',
        '#C0392B'
    ];

    const datasets: HistoricalTrendDataset[] = methodologyIds.map(
        (methodologyId, index) => {
            const methodology = evaluations.find(
                evaluation => evaluation.methodology_id === methodologyId
            );

            return {
                label: `Metodología ${methodology?.methodology_version ?? methodologyId}`,
                color: baseColor && /^#[0-9a-f]{6}$/i.test(baseColor.trim())
                    ? getSeriesColor(baseColor, index)
                    : colors[index % colors.length],
                borderDash: getSeriesDash(index),
                data: evaluations
                    .filter(evaluation => evaluation.methodology_id === methodologyId)
                    .map(evaluation => {
                        const timestamp = getTimestamp(evaluation.date);

                        if (timestamp === null) {
                            return null;
                        }

                        const score = ambitId === undefined
                            ? evaluation.global_score
                            : evaluation.ambits.find(
                                ambit => ambit.ambit_id === ambitId
                            )?.score ?? null;

                        return {
                            x: timestamp,
                            y: score
                        };
                    })
                    .filter(point => point !== null)
            };
        }
    );

    return { labels, datasets };
}
