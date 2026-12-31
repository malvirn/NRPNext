bool canGrantPermissions({
  required Set<String> actorPermissions,
  required Iterable<String> requestedPermissions,
}) =>
    requestedPermissions.every(actorPermissions.contains);

bool canDeactivateOwner({required int activeOwnerCount}) =>
    activeOwnerCount > 1;
