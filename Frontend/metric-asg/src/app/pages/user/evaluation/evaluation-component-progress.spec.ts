import {
  EvaluationAmbit,
  EvaluationIndicator
} from '../../../models/evaluation_structure';

import {
  getComponentProgress,
  adjacentQuestion
} from './evaluation-component-progress';

describe('HU-060B - Evaluation component progress', () => {

  function indicator(
    id: number,
    component_id: number | null = null
  ): EvaluationIndicator {
    return {
      id,
      component_id,
      question: 'Question ' + id,
      answers: []
    };
  }

  function ambit(
    id: number,
    indicators: EvaluationIndicator[]
  ): EvaluationAmbit {
    return {
      id,
      name: 'Ambit ' + id,
      letter: 'A',
      color: '#5D9732',
      indicators
    };
  }

  let grouped: EvaluationAmbit;

  beforeEach(() => {
    grouped = ambit(10, [
      indicator(1, 100),
      indicator(2, 100),
      indicator(3, 200),
      indicator(4)
    ]);

    grouped.components = [
      {
        id: 100,
        ambit_id: 10,
        name: 'Water',
        description: null,
        display_order: 1
      },
      {
        id: 200,
        ambit_id: 10,
        name: 'Energy',
        description: null,
        display_order: 2
      }
    ];
  });

  it('preserves the legacy presentation', () => {

    const legacy = ambit(1, [indicator(1)]);

    expect(getComponentProgress(
      legacy, legacy.indicators[0], new Map()
    )).toBeNull();

  });

  it('identifies the current component', () => {

    const result = getComponentProgress(
      grouped, grouped.indicators[0], new Map()
    );

    expect(result?.name).toBe('Water');
    expect(result?.total).toBe(2);
    expect(result?.position).toBe(1);

  });

  it('calculates component progress independently', () => {

    const result = getComponentProgress(
      grouped,
      grouped.indicators[1],
      new Map([[1, 50], [3, 60]])
    );

    expect(result?.answered).toBe(1);
    expect(result?.percentage).toBe(50);
    expect(result?.position).toBe(2);

  });

  it('reports complete component progress', () => {

    const result = getComponentProgress(
      grouped,
      grouped.indicators[0],
      new Map([[1, 50], [2, 60]])
    );

    expect(result?.percentage).toBe(100);

  });

  it('keeps unassigned indicators accessible', () => {

    const result = getComponentProgress(
      grouped, grouped.indicators[3], new Map()
    );

    expect(result?.id).toBeNull();
    expect(result?.name).toBe('Sin componente');
    expect(result?.total).toBe(1);

  });

  it('does not resolve components outside the ambit', () => {

    grouped.indicators[3].component_id = 999;

    const result = getComponentProgress(
      grouped, grouped.indicators[3], new Map()
    );

    expect(result?.id).toBeNull();

  });

  it('moves within the current ambit', () => {

    expect(adjacentQuestion(
      [grouped], 0, 0, 1
    )).toEqual({
      ambit: 0,
      question: 1
    });

  });

  it('skips empty ambits when moving forward', () => {

    const ambits = [
      ambit(1, [indicator(1)]),
      ambit(2, []),
      ambit(3, [indicator(2)])
    ];

    expect(adjacentQuestion(
      ambits, 0, 0, 1
    )).toEqual({
      ambit: 2,
      question: 0
    });

  });

  it('skips empty ambits when moving backwards', () => {

    const ambits = [
      ambit(1, [indicator(1), indicator(2)]),
      ambit(2, []),
      ambit(3, [indicator(3)])
    ];

    expect(adjacentQuestion(
      ambits, 2, 0, -1
    )).toEqual({
      ambit: 0,
      question: 1
    });

  });

  it('recognizes the final question with trailing empty ambits', () => {

    expect(adjacentQuestion(
      [grouped, ambit(20, [])], 0, 3, 1
    )).toBeNull();

  });

  it('recognizes the first question after empty ambits', () => {

    expect(adjacentQuestion(
      [ambit(20, []), grouped], 1, 0, -1
    )).toBeNull();

  });

  it('handles an empty questionnaire safely', () => {

    expect(adjacentQuestion([], 0, 0, 1))
      .toBeNull();

    expect(getComponentProgress(
      null, null, new Map()
    )).toBeNull();

  });

});
