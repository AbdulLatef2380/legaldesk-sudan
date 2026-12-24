/// نوع العميل الموسع ليدعم الأفراد والشركات والجهات الاعتبارية.
enum ClientEntityKind {
  individual('individual', 'فرد'),
  company('company', 'شركة'),
  legalEntity('legal_entity', 'جهة اعتبارية');

  const ClientEntityKind(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static ClientEntityKind fromCode(String? code) {
    if (code == 'company') return ClientEntityKind.company;
    if (code == 'legal_entity' || code == 'organization') {
      return ClientEntityKind.legalEntity;
    }
    return ClientEntityKind.individual;
  }
}

/// بيانات الاتصال والتعاملات الموسعة للعميل (تُحفَظ منظمةً داخل `clients.notes` بصيغة JSON).
class ClientExtendedProfile {
  const ClientExtendedProfile({
    required this.clientId,
    required this.kind,
    required this.fullName,
    this.nationalId,
    this.phone,
    this.address,
    this.email,
    this.altContact,
    this.generalNotes,
    this.interactions = const [],
    this.personalDocCount = 0,
    this.powerOfAttorneyCount = 0,
    required this.status,
  });

  final String clientId;
  final ClientEntityKind kind;
  final String fullName;
  final String? nationalId;
  final String? phone;
  final String? address;
  final String? email;
  final String? altContact;
  final String? generalNotes;
  final List<ClientInteractionEntry> interactions;
  final int personalDocCount;
  final int powerOfAttorneyCount;
  final String status;
}

class ClientInteractionEntry {
  const ClientInteractionEntry({
    required this.timestampIso,
    required this.summary,
    required this.actorId,
  });

  final String timestampIso;
  final String summary;
  final String actorId;

  Map<String, dynamic> toJson() => {
        'timestamp': timestampIso,
        'summary': summary,
        'actor_id': actorId,
      };

  factory ClientInteractionEntry.fromJson(Map<String, dynamic> json) =>
      ClientInteractionEntry(
        timestampIso: (json['timestamp'] as String?) ?? '',
        summary: (json['summary'] as String?) ?? '',
        actorId: (json['actor_id'] as String?) ?? 'local',
      );
}

/// نتيجة مطابقة واحدة أثناء فحص تعارض المصالح (Conflict Check).
class ConflictMatch {
  const ConflictMatch({
    required this.sourceType,
    required this.entityId,
    required this.displayName,
    required this.roleOrContext,
    this.relatedCaseSubject,
  });

  final String sourceType; // client | case_party
  final String entityId;
  final String displayName;
  final String roleOrContext;
  final String? relatedCaseSubject;
}

class ConflictCheckReport {
  const ConflictCheckReport({
    required this.query,
    required this.matches,
    required this.checkedAtIso,
    this.decisionNote,
  });

  final String query;
  final List<ConflictMatch> matches;
  final String checkedAtIso;
  final String? decisionNote;

  bool get hasPotentialConflict => matches.isNotEmpty;
}
