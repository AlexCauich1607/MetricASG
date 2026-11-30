import {
  EvaluationAmbit,
  EvaluationIndicator
} from '../../../models/evaluation_structure';

export interface ComponentProgress {
  id: number | null;
  name: string;
  description: string | null;
  total: number;
  answered: number;
  percentage: number;
  position: number;
}

export function getComponentProgress(
  ambit: EvaluationAmbit | null,
  indicator: EvaluationIndicator | null,
  responses: ReadonlyMap<number, number>
): ComponentProgress | null {

  if (!ambit || !indicator) {
    return null;
  }

  const components = ambit.components ?? [];

  if (components.length === 0) {
    return null;
  }

  const validIds = new Set(
    components
      .filter(item => item.ambit_id === ambit.id)
      .map(item => item.id)
  );

  const componentId = (
    item: EvaluationIndicator
  ): number | null => {

    return item.component_id != null &&
      validIds.has(item.component_id)
        ? item.component_id
        : null;

  };

  const id = componentId(indicator);

  const component = components.find(
    item => item.id === id &&
      item.ambit_id === ambit.id
  );

  const questions = ambit.indicators.filter(
    item => componentId(item) === id
  );

  const answered = questions.filter(
    item => responses.has(item.id)
  ).length;

  const total = questions.length;

  return {
    id,
    name: component?.name ?? 'Sin componente',
    description: component?.description ?? null,
    total,
    answered,
    percentage: total > 0
      ? Math.floor(answered * 100 / total)
      : 0,
    position: questions.findIndex(
      item => item.id === indicator.id
    ) + 1
  };
}

export function adjacentQuestion(
  ambits: EvaluationAmbit[],
  ambitIndex: number,
  questionIndex: number,
  direction: 1 | -1
): { ambit: number; question: number } | null {

  const current = ambits[ambitIndex];

  if (!current?.indicators[questionIndex]) {
    return null;
  }

  const nextIndex = questionIndex + direction;

  if (
    nextIndex >= 0 &&
    nextIndex < current.indicators.length
  ) {
    return {
      ambit: ambitIndex,
      question: nextIndex
    };
  }

  for (
    let index = ambitIndex + direction;
    index >= 0 && index < ambits.length;
    index += direction
  ) {

    const count = ambits[index].indicators.length;

    if (count > 0) {
      return {
        ambit: index,
        question: direction === 1 ? 0 : count - 1
      };
    }

  }

  return null;
}
