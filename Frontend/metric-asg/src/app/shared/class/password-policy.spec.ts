import { FormControl } from '@angular/forms';
import {
  countUnicodeCodePoints,
  isValidNewPassword,
  isValidNewPasswordLength
} from './password-policy';
import { newPasswordCompositionValidator, unicodePasswordLengthValidator } from './password-validators';

describe('password-policy (HU-069-T01 Unicode)', () => {
  it('enforces 8 to 72 Unicode code points without truncation, trim, or normalization', () => {
    expect(isValidNewPasswordLength('1234567')).toBeFalse();
    expect(isValidNewPasswordLength('12345678')).toBeTrue();
    expect(isValidNewPasswordLength('A'.repeat(72))).toBeTrue();
    expect(isValidNewPasswordLength('A'.repeat(73))).toBeFalse();

    const emoji72 = '🔐'.repeat(72);
    expect(emoji72.length).toBe(144); // UTF-16 code units
    expect(countUnicodeCodePoints(emoji72)).toBe(72);
    expect(isValidNewPasswordLength(emoji72)).toBeTrue();
    expect(isValidNewPasswordLength('🔐'.repeat(73))).toBeFalse();

    expect(isValidNewPasswordLength('áéíóúñüÁ'.repeat(9))).toBeTrue(); // 72 accented code points
    expect(isValidNewPasswordLength('  Pass12  ')).toBeTrue(); // preserves spaces
  });

  it('validates FormControl using Unicode code points', () => {
    const validator = unicodePasswordLengthValidator();
    const emoji72 = '🔐'.repeat(72);
    expect(validator(new FormControl(emoji72))).toBeNull();
    expect(validator(new FormControl('1234567'))).not.toBeNull();
    expect(validator(new FormControl('🔐'.repeat(73)))).not.toBeNull();
  });
});

describe('DEC-R05-F03 composition', () => {
  it('uses Unicode categories and rejects whitespace-only symbols', () => {
    const validator = newPasswordCompositionValidator();
    for (const value of ['Ab1!áéíó', 'Áé١🔐abcd', 'Á1!' + 'ñ'.repeat(69)]) {
      expect(isValidNewPassword(value)).toBeTrue();
      expect(validator(new FormControl(value))).toBeNull();
    }
    for (const value of ['Ab1!abc', 'Ab1!' + 'a'.repeat(69), 'lower123!', 'UPPER123!', 'NoNumber!', 'NoSymbol123 ', '12345678', 'NoSymbol123\u0301']) {
      expect(isValidNewPassword(value)).toBeFalse();
      expect(validator(new FormControl(value))).not.toBeNull();
    }
  });
});
