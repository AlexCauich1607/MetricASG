import 'package:flutter_test/flutter_test.dart';
import 'package:metric_asg/features/auth/models/password_policy.dart';

void main() {
  test('new-password composition is consistent with Web and Backend', () {
    for (final value in ['Ab1!áéíó', 'Áé١🔐abcd', 'Á1!${List.filled(69, 'ñ').join()}']) {
      expect(isValidNewPassword(value), isTrue);
    }
    for (final value in ['Ab1!abc', 'Ab1!${List.filled(69, 'a').join()}', 'lower123!', 'UPPER123!', 'NoNumber!', 'NoSymbol123 ', '12345678', 'NoSymbol123\u0301']) {
      expect(isValidNewPassword(value), isFalse);
    }
  });
}
