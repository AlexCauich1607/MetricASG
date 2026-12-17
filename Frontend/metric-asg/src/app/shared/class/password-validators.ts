import { AbstractControl, ValidationErrors, ValidatorFn } from '@angular/forms';
import {
  countUnicodeCodePoints,
  isValidNewPassword,
  PASSWORD_MAX_LENGTH,
  PASSWORD_MIN_LENGTH
} from './password-policy';

export function unicodePasswordLengthValidator(
  minLength: number = PASSWORD_MIN_LENGTH,
  maxLength: number = PASSWORD_MAX_LENGTH
): ValidatorFn {
  return (control: AbstractControl): ValidationErrors | null => {
    const value = control.value;
    if (value === null || value === undefined || value === '') {
      return null;
    }
    if (typeof value !== 'string') {
      return { unicodePasswordLength: true };
    }
    const codePoints = countUnicodeCodePoints(value);
    if (codePoints < minLength || codePoints > maxLength) {
      return {
        unicodePasswordLength: {
          requiredMin: minLength,
          requiredMax: maxLength,
          actual: codePoints
        }
      };
    }
    return null;
  };
}

export function newPasswordCompositionValidator(): ValidatorFn {
  return (control: AbstractControl): ValidationErrors | null => {
    const value = control.value;
    if (value === null || value === undefined || value === '') return null;
    return isValidNewPassword(value) ? null : { newPasswordComposition: true };
  };
}
