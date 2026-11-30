import {
  ResultEvaluation,
  ResultIndicator,
  ResultComponent
} from '../../../models/evaluation_result';

import {
  buildPlanMethodologyContext,
  readableAmbitColor,
  buildPlanIndicatorOptions
} from './plan-methodology-context';

describe('Plan methodology context', () => {

  it('preserves readable methodological colors', () => {
    expect(readableAmbitColor('#315D91')).toBe('#315D91');
  });

  it('darkens light methodological colors', () => {
    const color = readableAmbitColor('#FFFF00');

    expect(color).not.toBe('#FFFF00');
    expect(color).toMatch(/^#[0-9a-f]{6}$/i);
  });

  it('uses a fallback for invalid or missing colors', () => {
    expect(readableAmbitColor(null)).toBe('#475569');
    expect(readableAmbitColor(undefined)).toBe('#475569');
    expect(readableAmbitColor('invalid')).toBe('#475569');
  });


  const indicator: ResultIndicator = {
    indicator_id: 101,
    title: 'Energy efficiency',
    question: 'Energy management question',
    score: 8,
    maturity_level_id: 2,
    maturity_level: 'Intermediate',
    maturity_color: '#315D91',
    indicator_answer_id: 201,
    answer_text: 'Registered answer'
  };

  const group: ResultComponent = {
    component_id: 51,
    name: 'Energy management',
    description: 'Component description',
    display_order: 1,
    score: 8,
    indicator_count: 1,
    answered_count: 1,
    indicators: [indicator]
  };

  function result(
    components: ResultComponent[] = [],
    unassigned: ResultIndicator[] = []
  ): ResultEvaluation {

    return {
      evaluation_id: 10,
      methodology_id: 2,
      methodology_version: '1.0',
      date: '2026-11-20',
      global_score: 8,
      global_maturity_level: 'Intermediate',
      ambits: [{
        ambit_id: 1,
        ambit_name: 'Ambiental',
        letter: 'A',
        color: '#5D9732',
        score: 8,
        maturity_level: 'Intermediate',
        maturity_color: '#315D91',
        feedback: '',
        components,
        unassigned_indicators: unassigned
      }]
    };

  }

  it('maps grouped indicators and recorded answers', () => {

    const contexts = buildPlanMethodologyContext(
      result([group])
    );

    expect(contexts.get(101)).toEqual({
      indicatorId: 101,
      indicatorTitle: 'Energy efficiency',
      question: 'Energy management question',
      answer: 'Registered answer',
      score: 8,
      maturity: 'Intermediate',
      ambitName: 'Ambiental',
      ambitColor: readableAmbitColor('#5D9732'),
      componentId: 51,
      componentName: 'Energy management',
      componentDescription: 'Component description'
    });

  });

  it('supports titles without components', () => {

    const contexts = buildPlanMethodologyContext(
      result([], [indicator])
    );

    expect(contexts.get(101)?.indicatorTitle)
      .toBe('Energy efficiency');

    expect(contexts.get(101)?.componentId).toBeNull();

  });

  it('supports components without indicator titles', () => {

    const contexts = buildPlanMethodologyContext(
      result([{
        ...group,
        indicators: [{
          ...indicator,
          title: null
        }]
      }])
    );

    expect(contexts.get(101)?.componentName)
      .toBe('Energy management');

    expect(contexts.get(101)?.indicatorTitle).toBeNull();

  });

  it('does not enrich traditional indicators', () => {

    const contexts = buildPlanMethodologyContext(
      result([], [{ ...indicator, title: null }])
    );

    expect(contexts.size).toBe(0);

  });

  it('ignores empty and whitespace-only titles', () => {

    for (const title of ['', '   ']) {

      const contexts = buildPlanMethodologyContext(
        result([], [{ ...indicator, title }])
      );

      expect(contexts.size).toBe(0);

    }

  });

  it('handles legacy results without optional arrays', () => {

    const data = result();

    delete data.ambits[0].components;
    delete data.ambits[0].unassigned_indicators;

    expect(buildPlanMethodologyContext(data).size).toBe(0);

  });

  it('preserves zero scores', () => {

    const contexts = buildPlanMethodologyContext(
      result([], [{ ...indicator, score: 0 }])
    );

    expect(contexts.get(101)?.score).toBe(0);

  });

  it('preserves missing scores without converting to zero', () => {

    const contexts = buildPlanMethodologyContext(
      result([], [{ ...indicator, score: null }])
    );

    expect(contexts.get(101)?.score).toBeNull();

  });

  it('does not mutate evaluation results', () => {

    const data = result([group]);

    const original = JSON.stringify(data);

    buildPlanMethodologyContext(data);

    expect(JSON.stringify(data)).toBe(original);

  });

  it('does not resolve unknown indicator identifiers', () => {

    const contexts = buildPlanMethodologyContext(
      result([group])
    );

    expect(contexts.get(999)).toBeUndefined();

  });



  it('groups selectable indicators by ambit', () => {

    const groups = buildPlanIndicatorOptions(
      result([group])
    );

    expect(groups.length).toBe(1);
    expect(groups[0].ambitName).toBe('Ambiental');

    expect(groups[0].indicators).toEqual([{
      id: 101,
      label: 'Energy management - Energy efficiency'
    }]);

  });

  it('includes traditional answered indicators', () => {

    const groups = buildPlanIndicatorOptions(
      result([], [{ ...indicator, title: null }])
    );

    expect(groups[0].indicators[0].label)
      .toBe('Energy management question');

  });

  it('includes titled indicators without components', () => {

    const groups = buildPlanIndicatorOptions(
      result([], [indicator])
    );

    expect(groups[0].indicators[0].label)
      .toBe('Energy efficiency');

  });

  it('excludes indicators without registered answers', () => {

    const groups = buildPlanIndicatorOptions(
      result([], [{
        ...indicator,
        indicator_answer_id: null,
        score: null
      }])
    );

    expect(groups).toEqual([]);

  });

  it('includes answered indicators with zero scores', () => {

    const groups = buildPlanIndicatorOptions(
      result([], [{ ...indicator, score: 0 }])
    );

    expect(groups[0].indicators[0].id).toBe(101);

  });

  it('does not duplicate indicator options', () => {

    const groups = buildPlanIndicatorOptions(
      result([group], [indicator])
    );

    expect(groups[0].indicators.length).toBe(1);

  });

  it('supports results without indicator collections', () => {

    const data = result();

    delete data.ambits[0].components;
    delete data.ambits[0].unassigned_indicators;

    expect(buildPlanIndicatorOptions(data)).toEqual([]);

  });

  it('does not modify the source evaluation', () => {

    const data = result([group]);

    const original = JSON.stringify(data);

    buildPlanIndicatorOptions(data);

    expect(JSON.stringify(data)).toBe(original);

  });

});
