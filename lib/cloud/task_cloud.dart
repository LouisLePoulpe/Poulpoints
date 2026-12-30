/// Where the tasks are kept online: the person's PoulApp account, or a
/// Supabase server.
abstract interface class TaskCloud {
  bool get signedIn;

  /// Whose data this is, and where.
  String get identity;
  Future<void> checkAccess();
  Future<List<Map<String, dynamic>>> readRows(String table);
  Future<List<Map<String, dynamic>>> readVersions(String table);

  /// Refused when the record is no longer at [expectedRevision].
  Future<void> writeRecord({
    required String table,
    required String idColumn,
    required String id,
    required Map<String, dynamic> values,
    int? expectedRevision,
  });
  void dispose();
}
