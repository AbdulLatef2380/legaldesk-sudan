import 'dart:convert';

/// مدخلات إنشاء نسخة محضر جلسة منظم (12 حقلاً أساسياً).
class StructuredMinuteDraftInput {
  const StructuredMinuteDraftInput({
    required this.registryNo,
    required this.hearingDateUtc,
    required this.judgeName,
    required this.attendees,
    required this.absentees,
    required this.partyRepresentatives,
    required this.partyRequests,
    required this.proceedings,
    required this.submittedDocuments,
    required this.courtDecision,
    this.postponementReason,
    this.nextHearingDateUtc,
  });

  final String registryNo;
  final String hearingDateUtc;
  final String judgeName;
  final String attendees;
  final String absentees;
  final String partyRepresentatives;
  final String partyRequests;
  final String proceedings;
  final String submittedDocuments;
  final String courtDecision;
  final String? postponementReason;
  final String? nextHearingDateUtc;

  /// تمثيل نصي/JSON معياري ثابت لحساب البصمة الرقمية SHA-256 للنسخة.
  String toCanonicalJson() => jsonEncode({
        'registry_no': registryNo.trim(),
        'hearing_date_utc': hearingDateUtc.trim(),
        'judge_name': judgeName.trim(),
        'attendees': attendees.trim(),
        'absentees': absentees.trim(),
        'party_representatives': partyRepresentatives.trim(),
        'party_requests': partyRequests.trim(),
        'proceedings': proceedings.trim(),
        'submitted_documents': submittedDocuments.trim(),
        'court_decision': courtDecision.trim(),
        'postponement_reason': postponementReason?.trim(),
        'next_hearing_date_utc': nextHearingDateUtc?.trim(),
      });
}

/// نسخة مؤرخة وغير قابلة للكتابة فوقها من محضر جلسة مستقل.
class StructuredHearingMinute {
  const StructuredHearingMinute({
    required this.minuteId,
    required this.hearingId,
    required this.caseId,
    required this.versionNo,
    required this.registryNo,
    required this.hearingDateUtc,
    required this.judgeName,
    required this.attendees,
    required this.absentees,
    required this.partyRepresentatives,
    required this.partyRequests,
    required this.proceedings,
    required this.submittedDocuments,
    required this.courtDecision,
    required this.status,
    required this.contentSha256,
    required this.draftedBy,
    required this.createdAt,
    this.postponementReason,
    this.nextHearingDateUtc,
    this.approvedBy,
    this.approvedAt,
    this.supersedesId,
    this.correctionReason,
  });

  final String minuteId;
  final String hearingId;
  final String caseId;
  final int versionNo;
  final String registryNo;
  final String hearingDateUtc;
  final String judgeName;
  final String attendees;
  final String absentees;
  final String partyRepresentatives;
  final String partyRequests;
  final String proceedings;
  final String submittedDocuments;
  final String courtDecision;
  final String? postponementReason;
  final String? nextHearingDateUtc;
  final String status; // draft | approved | superseded
  final String contentSha256;
  final String draftedBy;
  final String? approvedBy;
  final String? approvedAt;
  final String? supersedesId;
  final String? correctionReason;
  final String createdAt;

  factory StructuredHearingMinute.fromRow(Map<String, Object?> r) =>
      StructuredHearingMinute(
        minuteId: r['minute_id']! as String,
        hearingId: r['hearing_id']! as String,
        caseId: r['case_id']! as String,
        versionNo: r['version_no']! as int,
        registryNo: r['registry_no']! as String,
        hearingDateUtc: r['hearing_date_utc']! as String,
        judgeName: r['judge_name']! as String,
        attendees: r['attendees']! as String,
        absentees: r['absentees']! as String,
        partyRepresentatives: r['party_representatives']! as String,
        partyRequests: r['party_requests']! as String,
        proceedings: r['proceedings']! as String,
        submittedDocuments: r['submitted_documents']! as String,
        courtDecision: r['court_decision']! as String,
        postponementReason: r['postponement_reason'] as String?,
        nextHearingDateUtc: r['next_hearing_date_utc'] as String?,
        status: r['status']! as String,
        contentSha256: r['content_sha256']! as String,
        draftedBy: r['drafted_by']! as String,
        approvedBy: r['approved_by'] as String?,
        approvedAt: r['approved_at'] as String?,
        supersedesId: r['supersedes_id'] as String?,
        correctionReason: r['correction_reason'] as String?,
        createdAt: r['created_at']! as String,
      );

  /// توليد نص عربي جاهز للطباعة والأرشفة يتضمن الحقول الـ 12 والبصمة الرقمية وبيانات الإصدار.
  String renderPrintableArabic() {
    final buf = StringBuffer()
      ..writeln('محضر جلسة (سجل محكمة محلي/تجريبي — نسخة رقم $versionNo)')
      ..writeln('الحالة: $status | تاريخ الحفظ: $createdAt')
      ..writeln('رقم القضية: $registryNo')
      ..writeln('تاريخ الجلسة: $hearingDateUtc')
      ..writeln('اسم القاضي: $judgeName')
      ..writeln('الحاضرون: $attendees')
      ..writeln('الغائبون: $absentees')
      ..writeln('ممثلو الأطراف: $partyRepresentatives')
      ..writeln('طلبات الأطراف: $partyRequests')
      ..writeln('ما جرى في الجلسة: $proceedings')
      ..writeln('المستندات المقدمة: $submittedDocuments')
      ..writeln('قرار المحكمة: $courtDecision');
    if (postponementReason != null && postponementReason!.isNotEmpty) {
      buf.writeln('سبب التأجيل: $postponementReason');
    }
    if (nextHearingDateUtc != null && nextHearingDateUtc!.isNotEmpty) {
      buf.writeln('تاريخ الجلسة القادمة: $nextHearingDateUtc');
    }
    if (correctionReason != null && correctionReason!.isNotEmpty) {
      buf.writeln('سبب التصحيح (استبدل نسخة سابقة): $correctionReason');
    }
    if (approvedBy != null) {
      buf.writeln('اعتماد: $approvedBy بتأريخ ${approvedAt ?? ''}');
    }
    buf.writeln('البصمة الرقمية (SHA-256): $contentSha256');
    return buf.toString().trimRight();
  }
}
