/// Both the local bridge and the macOS reader use this revisioned contract.
abstract interface class StudyVault {
  Future<Map<String, dynamic>> load();
  Future<Map<String, dynamic>> save(Map<String, dynamic> study, String revision);
  Future<Map<String, dynamic>> migrate(Map<String, dynamic> legacy, String source);
}
