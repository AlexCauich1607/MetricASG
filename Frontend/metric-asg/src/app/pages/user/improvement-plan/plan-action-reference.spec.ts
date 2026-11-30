import { convertToParamMap } from '@angular/router';

import {
  parsePlanActionReference
} from './plan-action-reference';

describe('parsePlanActionReference', () => {
  it('Q01 should distinguish an absent action reference', () => {
    expect(
      parsePlanActionReference(convertToParamMap({}))
    ).toEqual({
      kind: 'absent'
    });
  });

  it('Q02 should ignore unrelated query parameters', () => {
    expect(
      parsePlanActionReference(
        convertToParamMap({
          tab: 'overview',
          filter: 'pending'
        })
      )
    ).toEqual({
      kind: 'absent'
    });
  });

  it('Q03 should accept a positive decimal identifier', () => {
    expect(
      parsePlanActionReference(
        convertToParamMap({ actionId: '17' })
      )
    ).toEqual({
      kind: 'valid',
      actionId: 17
    });
  });

  it('Q04 should accept the minimum positive identifier', () => {
    expect(
      parsePlanActionReference(
        convertToParamMap({ actionId: '1' })
      )
    ).toEqual({
      kind: 'valid',
      actionId: 1
    });
  });

  it('Q05 should accept the maximum safe integer', () => {
    expect(
      parsePlanActionReference(
        convertToParamMap({
          actionId: String(Number.MAX_SAFE_INTEGER)
        })
      )
    ).toEqual({
      kind: 'valid',
      actionId: Number.MAX_SAFE_INTEGER
    });
  });

  it('Q06 should reject an empty action reference', () => {
    expect(
      parsePlanActionReference(
        convertToParamMap({ actionId: '' })
      )
    ).toEqual({
      kind: 'invalid'
    });
  });

  it('Q07 should reject whitespace and surrounding spaces', () => {
    for (const value of [
      ' ',
      ' 17',
      '17 ',
      '\t17',
      '17\n',
      '17\r',
      '17\r\n',
      '17\t'
    ]) {
      expect(
        parsePlanActionReference(
          convertToParamMap({ actionId: value })
        )
      ).withContext(JSON.stringify(value))
        .toEqual({ kind: 'invalid' });
    }
  });

  it('Q08 should reject zero', () => {
    expect(
      parsePlanActionReference(
        convertToParamMap({ actionId: '0' })
      )
    ).toEqual({
      kind: 'invalid'
    });
  });

  it('Q09 should reject negative identifiers', () => {
    expect(
      parsePlanActionReference(
        convertToParamMap({ actionId: '-17' })
      )
    ).toEqual({
      kind: 'invalid'
    });
  });

  it('Q10 should reject explicit positive signs', () => {
    expect(
      parsePlanActionReference(
        convertToParamMap({ actionId: '+17' })
      )
    ).toEqual({
      kind: 'invalid'
    });
  });

  it('Q11 should reject fractional and decimal notation', () => {
    for (const value of ['17.5', '17.0', '.17']) {
      expect(
        parsePlanActionReference(
          convertToParamMap({ actionId: value })
        )
      ).withContext(value)
        .toEqual({ kind: 'invalid' });
    }
  });

  it('Q12 should reject scientific notation', () => {
    for (const value of ['1e3', '1E3', '17e0']) {
      expect(
        parsePlanActionReference(
          convertToParamMap({ actionId: value })
        )
      ).withContext(value)
        .toEqual({ kind: 'invalid' });
    }
  });

  it('Q13 should reject alternative numeric bases', () => {
    for (const value of ['0x11', '0b10001', '0o21']) {
      expect(
        parsePlanActionReference(
          convertToParamMap({ actionId: value })
        )
      ).withContext(value)
        .toEqual({ kind: 'invalid' });
    }
  });

  it('Q14 should reject leading zeros', () => {
    for (const value of ['017', '00017', '00']) {
      expect(
        parsePlanActionReference(
          convertToParamMap({ actionId: value })
        )
      ).withContext(value)
        .toEqual({ kind: 'invalid' });
    }
  });

  it('Q15 should reject nonnumeric identifiers', () => {
    for (const value of [
      'abc',
      '17abc',
      'NaN',
      'Infinity',
      'null',
      'undefined',
      '17/18',
      '17,18'
    ]) {
      expect(
        parsePlanActionReference(
          convertToParamMap({ actionId: value })
        )
      ).withContext(value)
        .toEqual({ kind: 'invalid' });
    }
  });

  it('Q16 should reject integers exceeding safe precision', () => {
    for (const value of [
      '9007199254740992',
      '9007199254740993',
      '999999999999999999999999999999'
    ]) {
      expect(
        parsePlanActionReference(
          convertToParamMap({ actionId: value })
        )
      ).withContext(value)
        .toEqual({ kind: 'invalid' });
    }
  });

  it('Q17 should reject repeated action parameters', () => {
    expect(
      parsePlanActionReference(
        convertToParamMap({
          actionId: ['17', '18']
        })
      )
    ).toEqual({
      kind: 'invalid'
    });
  });

  it('Q18 should reject repeated identical action parameters', () => {
    expect(
      parsePlanActionReference(
        convertToParamMap({
          actionId: ['17', '17']
        })
      )
    ).toEqual({
      kind: 'invalid'
    });
  });

  it('Q19 should reject a valid identifier mixed with an empty value', () => {
    expect(
      parsePlanActionReference(
        convertToParamMap({
          actionId: ['17', '']
        })
      )
    ).toEqual({
      kind: 'invalid'
    });
  });

  it('Q20 should reject an explicitly empty parameter collection', () => {
    expect(
      parsePlanActionReference(
        convertToParamMap({
          actionId: []
        })
      )
    ).toEqual({
      kind: 'invalid'
    });
  });

  it('Q21 should preserve valid action references with unrelated parameters', () => {
    expect(
      parsePlanActionReference(
        convertToParamMap({
          actionId: '17',
          tab: 'overview',
          filter: 'completed'
        })
      )
    ).toEqual({
      kind: 'valid',
      actionId: 17
    });
  });
});
