export const PASSWORD_MIN_LENGTH = 8;
export const PASSWORD_MAX_LENGTH = 72;

export function countUnicodeCodePoints(value: string): number {
  return Array.from(value).length;
}

export function isValidNewPasswordLength(
  value: string | null | undefined,
  minLength: number = PASSWORD_MIN_LENGTH,
  maxLength: number = PASSWORD_MAX_LENGTH
): boolean {
  if (typeof value !== 'string') {
    return false;
  }
  const codePoints = countUnicodeCodePoints(value);
  return codePoints >= minLength && codePoints <= maxLength;
}

/** Unicode categories are shared with the Backend; whitespace is not a symbol. */
export function newPasswordRequirements(value: string | null | undefined) {
  const text = typeof value === 'string' ? value : '';
  return [
    { label: 'Entre 8 y 72 caracteres', met: isValidNewPasswordLength(text) },
    { label: 'Al menos una letra mayúscula', met: /\p{Lu}/u.test(text) },
    { label: 'Al menos una letra minúscula', met: /\p{Ll}/u.test(text) },
    { label: 'Al menos un número', met: /\p{Nd}/u.test(text) },
    { label: 'Al menos un carácter especial', met: /[\p{P}\p{S}]/u.test(text) }
  ];
}

export function isValidNewPassword(value: string | null | undefined): boolean {
  return newPasswordRequirements(value).every(rule => rule.met);
}
