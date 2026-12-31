import 'package:flutter_test/flutter_test.dart';
import 'package:zimbrain_erp/features/organisation/data/organisation_repository.dart';

void main() {
  test('organisation names may repeat without producing duplicate slugs', () {
    final first = createOrganisationSlug('Same Company');
    final second = createOrganisationSlug('Same Company');

    expect(first, startsWith('same-company-'));
    expect(second, startsWith('same-company-'));
    expect(first, isNot(second));
  });

  test('invalid organisation names are rejected', () {
    expect(() => createOrganisationSlug('---'), throwsArgumentError);
  });
}
