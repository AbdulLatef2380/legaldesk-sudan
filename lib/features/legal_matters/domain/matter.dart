/// الملف القانوني (Matter) — مستقل عن رقم الدعوى/المحكمة (FR-005).
class MatterRecord {
  const MatterRecord({
    required this.id,
    required this.title,
    this.matterUuid,
    this.clientId,
    this.domainCode = 'other',
    this.subject,
    this.confidentialityLevel = 'normal',
    this.status = 'open',
    this.openedAt,
    this.closedAt,
  });

  final int id;
  final String title;
  final String? matterUuid;
  final String? clientId;
  final String domainCode;
  final String? subject;
  final String confidentialityLevel;
  final String status;
  final String? openedAt;
  final String? closedAt;

  static MatterRecord fromRow(Map<String, Object?> r) => MatterRecord(
        id: r['id']! as int,
        title: r['title']! as String,
        matterUuid: r['matter_uuid'] as String?,
        clientId: r['client_id'] as String?,
        domainCode: (r['domain_code'] as String?) ?? 'other',
        subject: r['subject'] as String?,
        confidentialityLevel:
            (r['confidentiality_level'] as String?) ?? 'normal',
        status: (r['status'] as String?) ?? 'open',
        openedAt: r['opened_at'] as String?,
        closedAt: r['closed_at'] as String?,
      );
}
