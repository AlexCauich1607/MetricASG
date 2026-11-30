import type { ParamMap } from '@angular/router';

export type PlanActionReference =
  | { kind: 'absent' }
  | { kind: 'invalid' }
  | { kind: 'valid'; actionId: number };

/**
 * Interprets an optional action reference from the Plan URL.
 *
 * This function only validates the identifier format.
 * Authorization and evaluation membership must be checked
 * by the destination component before opening any action.
 */
export function parsePlanActionReference(
  params: ParamMap
): PlanActionReference {
  if (!params.has('actionId')) {
    return { kind: 'absent' };
  }

  const values = params.getAll('actionId');

  if (values.length !== 1) {
    return { kind: 'invalid' };
  }

  const raw = values[0];

  if (
    typeof raw !== 'string' ||
    !/^[1-9][0-9]*$/.test(raw) ||
    /[\r\n]/.test(raw)
  ) {
    return { kind: 'invalid' };
  }

  const actionId = Number(raw);

  if (
    !Number.isSafeInteger(actionId) ||
    actionId <= 0
  ) {
    return { kind: 'invalid' };
  }

  return {
    kind: 'valid',
    actionId
  };
}
