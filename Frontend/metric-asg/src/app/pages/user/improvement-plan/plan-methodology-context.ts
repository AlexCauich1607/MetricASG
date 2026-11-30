import {
  ResultEvaluation,
  ResultIndicator
} from '../../../models/evaluation_result';

export interface PlanMethodologyContext {
  indicatorId: number;
  indicatorTitle: string | null;
  question: string | null;
  answer: string | null;
  score: number | null;
  maturity: string | null;
  ambitName: string;
  ambitColor?: string;
  componentId: number | null;
  componentName: string | null;
  componentDescription: string | null;
}

export function readableAmbitColor(
  color: string | null | undefined
): string {

  const fallback = '#475569';

  if (!color || !/^#[0-9a-f]{6}$/i.test(color)) {
    return fallback;
  }

  const channels = [1, 3, 5].map(
    position => parseInt(
      color.slice(position, position + 2), 16
    )
  );

  const contrast = (rgb: number[]): number => {

    const linear = rgb.map(channel => {

      const value = channel / 255;

      return value <= 0.04045
        ? value / 12.92
        : Math.pow((value + 0.055) / 1.055, 2.4);

    });

    const luminance =
      0.2126 * linear[0] +
      0.7152 * linear[1] +
      0.0722 * linear[2];

    return 1.05 / (luminance + 0.05);

  };

  if (contrast(channels) >= 4.5) {
    return color;
  }

  // Preserve the hue while improving contrast on white.
  for (let factor = 0.95; factor >= 0; factor -= 0.05) {

    const adjusted = channels.map(
      channel => Math.floor(channel * factor)
    );

    if (contrast(adjusted) >= 4.5) {
      return '#' + adjusted.map(
        channel => channel.toString(16).padStart(2, '0')
      ).join('');
    }

  }

  return fallback;

}


export function buildPlanMethodologyContext(
  result: ResultEvaluation
): Map<number, PlanMethodologyContext> {

  const contexts = new Map<number, PlanMethodologyContext>();

  for (const ambit of result.ambits) {

    for (const component of ambit.components ?? []) {

      for (const indicator of component.indicators) {

        contexts.set(indicator.indicator_id, {
          indicatorId: indicator.indicator_id,
          indicatorTitle: indicator.title?.trim() || null,
          question: indicator.question,
          answer: indicator.answer_text,
          score: indicator.score,
          maturity: indicator.maturity_level,
          ambitName: ambit.ambit_name,
          ambitColor: readableAmbitColor(ambit.color),
          componentId: component.component_id,
          componentName: component.name,
          componentDescription: component.description
        });

      }

    }

    for (const indicator of ambit.unassigned_indicators ?? []) {

      const title = indicator.title?.trim();

      // Traditional indicators retain their original presentation.
      if (!title) {
        continue;
      }

      contexts.set(indicator.indicator_id, {
        indicatorId: indicator.indicator_id,
        indicatorTitle: title,
        question: indicator.question,
        answer: indicator.answer_text,
        score: indicator.score,
        maturity: indicator.maturity_level,
        ambitName: ambit.ambit_name,
          ambitColor: readableAmbitColor(ambit.color),
        componentId: null,
        componentName: null,
        componentDescription: null
      });

    }

  }

  return contexts;
}


export interface PlanIndicatorOption {
  id: number;
  label: string;
}

export interface PlanIndicatorGroup {
  ambitId: number;
  ambitName: string;
  indicators: PlanIndicatorOption[];
}

export function buildPlanIndicatorOptions(
  result: ResultEvaluation
): PlanIndicatorGroup[] {

  const groups: PlanIndicatorGroup[] = [];
  const registered = new Set<number>();

  for (const ambit of result.ambits) {

    const indicators: PlanIndicatorOption[] = [];

    const register = (
      indicator: ResultIndicator,
      componentName?: string
    ): void => {

      // Only indicators with a registered answer are selectable.
      if (
        indicator.indicator_answer_id == null ||
        registered.has(indicator.indicator_id)
      ) {
        return;
      }

      const label =
        indicator.title?.trim() ||
        indicator.question?.trim() ||
        `Indicador #${indicator.indicator_id}`;

      indicators.push({
        id: indicator.indicator_id,
        label: componentName
          ? `${componentName} - ${label}`
          : label
      });

      registered.add(indicator.indicator_id);

    };

    for (const component of ambit.components ?? []) {

      for (const indicator of component.indicators) {
        register(indicator, component.name);
      }

    }

    for (const indicator of ambit.unassigned_indicators ?? []) {
      register(indicator);
    }

    if (indicators.length > 0) {

      groups.push({
        ambitId: ambit.ambit_id,
        ambitName: ambit.ambit_name,
        indicators
      });

    }

  }

  return groups;
}
