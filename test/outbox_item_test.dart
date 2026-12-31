import 'package:flutter_test/flutter_test.dart';
import 'package:zimbrain_erp/core/sync/outbox_item.dart';

void main() {
  test('outbox item retains the owning user ID', () {
    const item = OutboxItem(
      id: 'outbox-1',
      userId: 'user-123',
      organisationId: 'org-1',
      entityType: 'invoice',
      entityId: 'invoice-1',
      operation: 'create',
      payload: '{}',
      createdAt: '2026-12-31T00:00:00.000Z',
    );

    expect(item.userId, 'user-123');
  });
}
