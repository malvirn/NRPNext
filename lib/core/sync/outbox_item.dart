class OutboxItem {
  const OutboxItem({
    required this.id,
    required this.userId,
    required this.organisationId,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.payload,
    required this.createdAt,
    this.baseVersion,
  });

  final String id;
  final String userId;
  final String organisationId;
  final String entityType;
  final String entityId;
  final String operation;
  final String payload;
  final String createdAt;
  final int? baseVersion;
}
