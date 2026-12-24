class LawyerProfileRecord {
  const LawyerProfileRecord({
    required this.userId,
    required this.displayName,
    required this.roleCode,
    required this.isActive,
    required this.activeCasesCount,
  });

  final String userId;
  final String displayName;
  final String roleCode;
  final bool isActive;
  final int activeCasesCount;
}
