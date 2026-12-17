/// New passwords only; never use this policy for login/current passwords.
final _upper = RegExp(r'\p{Lu}', unicode: true);
final _lower = RegExp(r'\p{Ll}', unicode: true);
final _digit = RegExp(r'\p{Nd}', unicode: true);
final _special = RegExp(r'[\p{P}\p{S}]', unicode: true);

const passwordRequirementLabels = [
  'Entre 8 y 72 caracteres',
  'Al menos una letra mayúscula',
  'Al menos una letra minúscula',
  'Al menos un número',
  'Al menos un carácter especial',
];

List<bool> newPasswordRequirements(String text) => [
  text.runes.length >= 8 && text.runes.length <= 72,
  _upper.hasMatch(text),
  _lower.hasMatch(text),
  _digit.hasMatch(text),
  _special.hasMatch(text),
];

bool isValidNewPassword(String text) =>
    newPasswordRequirements(text).every((met) => met);
