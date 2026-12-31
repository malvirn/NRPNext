import 'package:flutter_test/flutter_test.dart';
import 'package:zimbrain_erp/core/friendly_error.dart';

void main() {
  test('friendly errors preserve safe application messages', () {
    expect(
      friendlyErrorMessage(StateError('Sign in before continuing.')),
      'Sign in before continuing.',
    );
  });

  test('disabled offline sync explains that queued changes remain local', () {
    expect(
      friendlyErrorMessage(UnsupportedError('Offline sync is not available yet. Your pending changes remain saved on this device.')),
      'Offline sync is not available yet. Your pending changes remain saved on this device.',
    );
  });

  test('unknown exceptions are not exposed to users', () {
    expect(
      friendlyErrorMessage(Exception('postgres host, query and internals')),
      'Something went wrong. Please try again.',
    );
  });
}
