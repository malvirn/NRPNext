import 'package:flutter_test/flutter_test.dart';
import 'package:zimbrain_erp/features/organisation/domain/member_access_rules.dart';

void main() {
  test('admins can grant only permissions they already possess', () {
    const actor = {'members.manage', 'sales.read', 'sales.write'};

    expect(
      canGrantPermissions(
        actorPermissions: actor,
        requestedPermissions: {'sales.read', 'sales.write'},
      ),
      isTrue,
    );
    expect(
      canGrantPermissions(
        actorPermissions: actor,
        requestedPermissions: {'sales.read', 'organization.delete'},
      ),
      isFalse,
    );
  });

  test('the final active owner cannot be deactivated', () {
    expect(canDeactivateOwner(activeOwnerCount: 1), isFalse);
    expect(canDeactivateOwner(activeOwnerCount: 2), isTrue);
  });
}
