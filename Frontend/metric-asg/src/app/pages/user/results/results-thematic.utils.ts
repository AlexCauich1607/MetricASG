import {
  ResultAmbit
} from '../../../models/evaluation_result';

export function hasThematicDetail(
  ambit: ResultAmbit
): boolean {
  return (ambit.components?.length ?? 0) > 0 ||
    (ambit.unassigned_indicators ?? []).some(
      indicator => Boolean(indicator.title?.trim())
    );
}
