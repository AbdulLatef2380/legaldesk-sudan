/// كيان العميل (فرد أو جهة) وفق القسم 1.4 و9.2.
class ClientRecord {
  const ClientRecord({
    required this.clientId,
    required this.clientKind,
    required this.fullName,
    this.legalName,
    this.identityRef,
    this.phone,
    this.address,
    this.notes,
    this.status = 'active',
    required this.createdAt,
    required this.updatedAt,
  });

  final String clientId;
  final String clientKind; // individual | organization
  final String fullName;
  final String? legalName;
  final String? identityRef;
  final String? phone;
  final String? address;
  final String? notes;
  final String status;
  final String createdAt;
  final String updatedAt;

  static ClientRecord fromRow(Map<String, Object?> r) => ClientRecord(
        clientId: r['client_id']! as String,
        clientKind: r['client_kind']! as String,
        fullName: r['full_name']! as String,
        legalName: r['legal_name'] as String?,
        identityRef: r['identity_ref'] as String?,
        phone: r['phone'] as String?,
        address: r['address'] as String?,
        notes: r['notes'] as String?,
        status: (r['status'] as String?) ?? 'active',
        createdAt: r['created_at']! as String,
        updatedAt: r['updated_at']! as String,
      );
}
