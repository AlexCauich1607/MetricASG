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
