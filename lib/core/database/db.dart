import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import '../security/ids.dart';
import '../storage/vault.dart';

/// قاعدة البيانات المشفرة لكل خزينة (Drift + SQLite3MultipleCiphers / sqlcipher v4).
/// يجب إغلاق الاتصال عبر close() قبل استدعاء session.lock().
class VaultDb extends GeneratedDatabase {
  VaultDb(super.e, this.schemaVersion);

  static const int currentSchemaVersion = 26;

  @override
  final int schemaVersion;

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  /// قاعدة في الذاكرة (غير مشفرة) للاختبارات فقط.
  static VaultDb memory() =>
      VaultDb(NativeDatabase.memory(), currentSchemaVersion);

  static Future<VaultDb> open(
    VaultSession s, {
    int version = currentSchemaVersion,
    String journalMode = 'WAL',
  }) async {
    if (journalMode != 'WAL' && journalMode != 'DELETE') {
      throw ArgumentError('Unsupported journalMode: $journalMode');
    }
    final key = await s.dbKeyHex();
    return VaultDb(
      NativeDatabase(
        File('${s.dir.path}/vault.db'),
        setup: (raw) {
          if (raw.select('PRAGMA cipher').isEmpty) {
            throw StateError('encryption unavailable');
          }
          raw.execute("PRAGMA cipher = 'sqlcipher'");
          raw.execute('PRAGMA legacy = 4');
          raw.execute('PRAGMA key = "x\'$key\'"');
          raw.select('SELECT count(*) FROM sqlite_master');
          raw.execute('PRAGMA foreign_keys = ON');
          raw.execute('PRAGMA journal_mode = $journalMode');
        },
      ),
      version,
    );
  }

  // ---- v1 & v2 ----
  static const _v1 = '''
CREATE TABLE matters(
  id INTEGER PRIMARY KEY,
  title TEXT NOT NULL
)''';

  static const _v2 = '''
CREATE TABLE audit_events(
  id INTEGER PRIMARY KEY,
  at TEXT NOT NULL,
  action TEXT NOT NULL,
  entity_id TEXT NOT NULL
)''';

  // ---- v3 (المرحلة 1 + 2) ----
  static const _v3Statements = <String>[
    "ALTER TABLE audit_events ADD COLUMN actor_id TEXT NOT NULL DEFAULT 'local'",
    "ALTER TABLE audit_events ADD COLUMN entity_type TEXT NOT NULL DEFAULT 'unknown'",
    'ALTER TABLE audit_events ADD COLUMN before_hash TEXT',
    'ALTER TABLE audit_events ADD COLUMN after_hash TEXT',
    'ALTER TABLE audit_events ADD COLUMN reason TEXT',
    '''
CREATE TRIGGER trg_audit_no_update
BEFORE UPDATE ON audit_events
BEGIN
  SELECT RAISE(ABORT, 'audit_events is append-only');
END''',
    '''
CREATE TRIGGER trg_audit_no_delete
BEFORE DELETE ON audit_events
BEGIN
  SELECT RAISE(ABORT, 'audit_events is append-only');
END''',
    '''
CREATE TABLE local_users(
  user_id TEXT PRIMARY KEY,
  display_name TEXT NOT NULL,
  role_code TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'active',
  created_at TEXT NOT NULL,
  last_login_at TEXT
)''',
    '''
CREATE TABLE clients(
  client_id TEXT PRIMARY KEY,
  client_kind TEXT NOT NULL,
  full_name TEXT NOT NULL,
  legal_name TEXT,
  identity_ref TEXT,
  phone TEXT,
  address TEXT,
  notes TEXT,
  status TEXT NOT NULL DEFAULT 'active',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''',
    '''
CREATE TABLE courts(
  court_id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  level TEXT NOT NULL,
  court_type TEXT NOT NULL,
  state_name TEXT,
  locality_name TEXT,
  active INTEGER NOT NULL DEFAULT 1,
  source_note TEXT,
  created_at TEXT NOT NULL
)''',
    '''
CREATE TABLE legal_categories(
  category_id TEXT PRIMARY KEY,
  parent_id TEXT REFERENCES legal_categories(category_id),
  category_type TEXT NOT NULL,
  name TEXT NOT NULL,
  active INTEGER NOT NULL DEFAULT 1,
  sort_order INTEGER NOT NULL DEFAULT 0
)''',
    'ALTER TABLE matters ADD COLUMN matter_uuid TEXT',
    'ALTER TABLE matters ADD COLUMN matter_ref TEXT',
    'ALTER TABLE matters ADD COLUMN client_id TEXT REFERENCES clients(client_id)',
    "ALTER TABLE matters ADD COLUMN domain_code TEXT NOT NULL DEFAULT 'other'",
    'ALTER TABLE matters ADD COLUMN subject TEXT',
    "ALTER TABLE matters ADD COLUMN confidentiality_level TEXT NOT NULL DEFAULT 'normal'",
    "ALTER TABLE matters ADD COLUMN status TEXT NOT NULL DEFAULT 'open'",
    'ALTER TABLE matters ADD COLUMN opened_at TEXT',
    'ALTER TABLE matters ADD COLUMN closed_at TEXT',
    '''
CREATE TABLE court_cases(
  case_id TEXT PRIMARY KEY,
  matter_id INTEGER REFERENCES matters(id),
  court_id TEXT REFERENCES courts(court_id),
  external_case_number TEXT,
  filing_date TEXT,
  domain_code TEXT NOT NULL,
  subject TEXT,
  procedural_track TEXT,
  status_code TEXT NOT NULL DEFAULT 'active',
  notes TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''',
    '''
CREATE TABLE parties(
  party_id TEXT PRIMARY KEY,
  person_or_org TEXT NOT NULL,
  display_name TEXT NOT NULL,
  identity_ref TEXT,
  contact TEXT,
  created_at TEXT NOT NULL
)''',
    '''
CREATE TABLE case_parties(
  case_id TEXT NOT NULL REFERENCES court_cases(case_id) ON DELETE CASCADE,
  party_id TEXT NOT NULL REFERENCES parties(party_id),
  party_role TEXT NOT NULL,
  represented_by TEXT,
  notes TEXT,
  PRIMARY KEY (case_id, party_id, party_role)
)''',
    '''
CREATE TABLE case_events(
  event_id TEXT PRIMARY KEY,
  case_id TEXT NOT NULL REFERENCES court_cases(case_id) ON DELETE CASCADE,
  event_type TEXT NOT NULL,
  event_date TEXT NOT NULL,
  description TEXT NOT NULL,
  entered_by TEXT NOT NULL,
  created_at TEXT NOT NULL
)''',
    '''
CREATE TABLE hearings(
  hearing_id TEXT PRIMARY KEY,
  case_id TEXT NOT NULL REFERENCES court_cases(case_id) ON DELETE CASCADE,
  scheduled_at TEXT NOT NULL,
  court_id TEXT REFERENCES courts(court_id),
  hearing_type TEXT NOT NULL,
  result_code TEXT,
  next_date TEXT,
  status TEXT NOT NULL DEFAULT 'scheduled',
  notes TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''',
    '''
CREATE TABLE tasks(
  task_id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  details TEXT,
  due_at TEXT,
  priority TEXT NOT NULL DEFAULT 'normal',
  status TEXT NOT NULL DEFAULT 'pending',
  linked_entity_type TEXT,
  linked_entity_id TEXT,
  assigned_to TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''',
    '''
CREATE TABLE reminders(
  reminder_id TEXT PRIMARY KEY,
  task_id TEXT NOT NULL REFERENCES tasks(task_id) ON DELETE CASCADE,
  fire_at TEXT NOT NULL,
  channel TEXT NOT NULL DEFAULT 'notification',
  enabled INTEGER NOT NULL DEFAULT 1,
  repeat_rule TEXT,
  created_at TEXT NOT NULL
)''',
    '''
CREATE TABLE documents(
  document_id TEXT PRIMARY KEY,
  original_name TEXT NOT NULL,
  safe_name TEXT NOT NULL,
  mime_type TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  sha256 TEXT NOT NULL,
  encrypted_object_id TEXT NOT NULL UNIQUE,
  classification TEXT NOT NULL DEFAULT 'general',
  source TEXT,
  imported_at TEXT NOT NULL,
  created_by TEXT NOT NULL,
  deleted_at TEXT
)''',
    '''
CREATE TABLE document_links(
  document_id TEXT NOT NULL REFERENCES documents(document_id) ON DELETE CASCADE,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  relationship_type TEXT NOT NULL DEFAULT 'attachment',
  PRIMARY KEY (document_id, entity_type, entity_id, relationship_type)
)''',
    '''
CREATE TABLE document_versions(
  version_id TEXT PRIMARY KEY,
  document_id TEXT NOT NULL REFERENCES documents(document_id) ON DELETE CASCADE,
  parent_version_id TEXT,
  version_kind TEXT NOT NULL,
  sha256 TEXT NOT NULL,
  encrypted_object_id TEXT NOT NULL UNIQUE,
  change_note TEXT,
  created_at TEXT NOT NULL
)''',
    '''
CREATE TABLE backup_manifests(
  backup_id TEXT PRIMARY KEY,
  schema_version INTEGER NOT NULL,
  vault_type TEXT NOT NULL,
  file_count INTEGER NOT NULL,
  record_counts_json TEXT NOT NULL,
  archive_hash TEXT NOT NULL,
  encryption_profile TEXT NOT NULL,
  created_at TEXT NOT NULL
)''',
    'CREATE INDEX idx_matters_client ON matters(client_id)',
    'CREATE INDEX idx_cases_matter ON court_cases(matter_id)',
    'CREATE INDEX idx_hearings_case_date ON hearings(case_id, scheduled_at)',
    'CREATE INDEX idx_tasks_due_status ON tasks(due_at, status)',
    'CREATE INDEX idx_doc_links_entity ON document_links(entity_type, entity_id)',
    'CREATE INDEX idx_audit_at ON audit_events(at)',
  ];

  // ---- v4 (المرحلة 3: بيئة المحكمة التجريبية) ----
  static const _v4Statements = <String>[
    '''
CREATE TABLE hearing_minutes(
  minute_id TEXT PRIMARY KEY,
  hearing_id TEXT NOT NULL REFERENCES hearings(hearing_id) ON DELETE CASCADE,
  version_no INTEGER NOT NULL,
  body TEXT NOT NULL,
  status TEXT NOT NULL,
  content_sha256 TEXT NOT NULL,
  drafted_by TEXT NOT NULL,
  approved_by TEXT,
  approved_at TEXT,
  supersedes_id TEXT REFERENCES hearing_minutes(minute_id),
  correction_reason TEXT,
  created_at TEXT NOT NULL
)''',
    '''
CREATE TRIGGER trg_minutes_no_delete
BEFORE DELETE ON hearing_minutes
BEGIN
  SELECT RAISE(ABORT, 'hearing_minutes cannot be deleted');
END''',
    '''
CREATE TABLE evidence_items(
  evidence_id TEXT PRIMARY KEY,
  case_id TEXT NOT NULL REFERENCES court_cases(case_id) ON DELETE CASCADE,
  description TEXT NOT NULL,
  evidence_type TEXT NOT NULL,
  received_at TEXT NOT NULL,
  received_from TEXT,
  original_document_id TEXT REFERENCES documents(document_id),
  sha256 TEXT,
  custody_status TEXT NOT NULL DEFAULT 'received',
  notes TEXT,
  created_at TEXT NOT NULL
)''',
    '''
CREATE TABLE evidence_custody_events(
  custody_event_id TEXT PRIMARY KEY,
  evidence_id TEXT NOT NULL REFERENCES evidence_items(evidence_id) ON DELETE CASCADE,
  from_holder TEXT,
  to_holder TEXT NOT NULL,
  transferred_at TEXT NOT NULL,
  purpose TEXT NOT NULL,
  notes TEXT,
  entered_by TEXT NOT NULL,
  created_at TEXT NOT NULL
)''',
    'CREATE INDEX idx_minutes_hearing_ver ON hearing_minutes(hearing_id, version_no)',
    'CREATE INDEX idx_evidence_case ON evidence_items(case_id)',
    'CREATE INDEX idx_custody_evidence ON evidence_custody_events(evidence_id)',
  ];

  // ---- v5 (المرحلة 4: المحرر وOCR + المرحلة 5: المكتبة القانونية والحكومية) ----
  static const _v5Statements = <String>[
    '''
CREATE TABLE document_templates(
  template_id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  category TEXT NOT NULL,
  version INTEGER NOT NULL DEFAULT 1,
  disclaimer TEXT NOT NULL,
  last_reviewed_at TEXT,
  review_status TEXT NOT NULL DEFAULT 'not_reviewed',
  ast_json TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''',
    '''
CREATE TABLE document_text(
  text_id TEXT PRIMARY KEY,
  document_id TEXT NOT NULL REFERENCES documents(document_id) ON DELETE CASCADE,
  version_id TEXT REFERENCES document_versions(version_id),
  page_no INTEGER NOT NULL DEFAULT 1,
  language TEXT NOT NULL,
  extracted_text TEXT NOT NULL,
  engine TEXT NOT NULL,
  engine_version TEXT NOT NULL,
  confidence REAL,
  review_status TEXT NOT NULL DEFAULT 'ocr_unreviewed',
  created_at TEXT NOT NULL
)''',
    '''
CREATE TABLE legal_sources(
  source_id TEXT PRIMARY KEY,
  official_title TEXT NOT NULL,
  publisher TEXT NOT NULL,
  source_url TEXT,
  publication_date TEXT,
  retrieved_at TEXT NOT NULL,
  source_file_sha256 TEXT,
  consolidation_status TEXT NOT NULL DEFAULT 'unverified',
  legal_review_status TEXT NOT NULL DEFAULT 'not_reviewed',
  reviewer_name_or_role TEXT,
  reviewed_at TEXT,
  notes_about_amendments TEXT
)''',
    '''
CREATE TABLE legal_instruments(
  instrument_id TEXT PRIMARY KEY,
  source_id TEXT NOT NULL REFERENCES legal_sources(source_id),
  instrument_type TEXT NOT NULL,
  official_title TEXT NOT NULL,
  year TEXT,
  jurisdiction TEXT,
  status_note TEXT,
  created_at TEXT NOT NULL
)''',
    '''
CREATE TABLE legal_articles(
  article_id TEXT PRIMARY KEY,
  instrument_id TEXT NOT NULL REFERENCES legal_instruments(instrument_id) ON DELETE CASCADE,
  article_no TEXT NOT NULL,
  heading TEXT,
  body TEXT NOT NULL,
  amended_flag INTEGER NOT NULL DEFAULT 0,
  effective_note TEXT,
  created_at TEXT NOT NULL
)''',
    '''
CREATE TABLE legal_content_versions(
  content_version_id TEXT PRIMARY KEY,
  article_id TEXT NOT NULL REFERENCES legal_articles(article_id) ON DELETE CASCADE,
  version_no INTEGER NOT NULL,
  valid_from TEXT,
  valid_to TEXT,
  source_id TEXT NOT NULL REFERENCES legal_sources(source_id),
  reviewed_at TEXT,
  body TEXT NOT NULL
)''',
    '''
CREATE TABLE government_guides(
  guide_id TEXT PRIMARY KEY,
  agency TEXT NOT NULL,
  service_name TEXT NOT NULL,
  steps_json TEXT NOT NULL,
  required_docs_json TEXT NOT NULL,
  fees_note TEXT,
  last_verified_at TEXT,
  source_id TEXT REFERENCES legal_sources(source_id),
  verification_status TEXT NOT NULL DEFAULT 'unverified',
  created_at TEXT NOT NULL
)''',
    '''
CREATE TABLE lessons_glossary(
  entry_id TEXT PRIMARY KEY,
  entry_kind TEXT NOT NULL,
  title_or_term TEXT NOT NULL,
  body_or_definition TEXT NOT NULL,
  language TEXT NOT NULL DEFAULT 'ar',
  source_id TEXT REFERENCES legal_sources(source_id),
  review_status TEXT NOT NULL DEFAULT 'not_reviewed',
  created_at TEXT NOT NULL
)''',
    'CREATE INDEX idx_doc_text_doc ON document_text(document_id, page_no)',
    'CREATE INDEX idx_legal_articles_inst ON legal_articles(instrument_id)',
    'CREATE INDEX idx_gov_guides_agency ON government_guides(agency)',
    'CREATE INDEX idx_glossary_term ON lessons_glossary(title_or_term)',
  ];

  // ---- v6 (المرحلة 6: الأرشفة والمجلدات والوسوم وسلة المحذوفات والحقول المخصصة) ----
  static const _v6Statements = <String>[
    '''
CREATE TABLE folders(
  folder_id TEXT PRIMARY KEY,
  parent_id TEXT REFERENCES folders(folder_id),
  name TEXT NOT NULL,
  folder_type TEXT NOT NULL DEFAULT 'general',
  pinned INTEGER NOT NULL DEFAULT 0,
  archived_at TEXT,
  created_at TEXT NOT NULL
)''',
    '''
CREATE TABLE folder_items(
  folder_id TEXT NOT NULL REFERENCES folders(folder_id) ON DELETE CASCADE,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  added_at TEXT NOT NULL,
  PRIMARY KEY (folder_id, entity_type, entity_id)
)''',
    '''
CREATE TABLE tags(
  tag_id TEXT PRIMARY KEY,
  name TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL
)''',
    '''
CREATE TABLE document_tags(
  document_id TEXT NOT NULL REFERENCES documents(document_id) ON DELETE CASCADE,
  tag_id TEXT NOT NULL REFERENCES tags(tag_id) ON DELETE CASCADE,
  PRIMARY KEY (document_id, tag_id)
)''',
    '''
CREATE TABLE custom_field_definitions(
  field_id TEXT PRIMARY KEY,
  entity_type TEXT NOT NULL,
  field_key TEXT NOT NULL,
  label_ar TEXT NOT NULL,
  field_type TEXT NOT NULL DEFAULT 'text',
  active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  UNIQUE(entity_type, field_key)
)''',
    '''
CREATE TABLE custom_field_values(
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  field_id TEXT NOT NULL REFERENCES custom_field_definitions(field_id) ON DELETE CASCADE,
  value_text TEXT,
  updated_at TEXT NOT NULL,
  PRIMARY KEY (entity_type, entity_id, field_id)
)''',
    '''
CREATE TABLE trash_items(
  trash_id TEXT PRIMARY KEY,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  deleted_at TEXT NOT NULL,
  deleted_by TEXT NOT NULL,
  restore_until TEXT,
  deletion_reason TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'in_trash'
)''',
    'CREATE INDEX idx_folders_parent ON folders(parent_id)',
    'CREATE INDEX idx_folder_items_entity ON folder_items(entity_type, entity_id)',
    'CREATE INDEX idx_trash_status ON trash_items(status, entity_type)',
  ];


  // ---- v7 (المرحلة 7 — ختام قسم المحامي: الأتعاب والمصروفات والرسوم والإيصالات) ----
  static const _v7Statements = <String>[
    '''
CREATE TABLE fee_agreements(
  agreement_id TEXT PRIMARY KEY,
  client_id TEXT NOT NULL REFERENCES clients(client_id),
  matter_id INTEGER REFERENCES matters(id),
  case_id TEXT REFERENCES court_cases(case_id),
  agreement_ref TEXT,
  title TEXT NOT NULL,
  billing_model TEXT NOT NULL,
  currency_code TEXT NOT NULL DEFAULT 'SDG',
  agreed_amount_minor INTEGER NOT NULL CHECK(agreed_amount_minor >= 0),
  installment_terms TEXT,
  signed_date TEXT,
  status TEXT NOT NULL DEFAULT 'active',
  source_document_id TEXT REFERENCES documents(document_id),
  notes TEXT,
  created_by TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  void_reason TEXT
)''',
    '''
CREATE TABLE fee_payments(
  payment_id TEXT PRIMARY KEY,
  agreement_id TEXT REFERENCES fee_agreements(agreement_id),
  client_id TEXT NOT NULL REFERENCES clients(client_id),
  matter_id INTEGER REFERENCES matters(id),
  case_id TEXT REFERENCES court_cases(case_id),
  currency_code TEXT NOT NULL DEFAULT 'SDG',
  amount_minor INTEGER NOT NULL CHECK(amount_minor > 0),
  payment_purpose TEXT NOT NULL DEFAULT 'legal_fee',
  payment_method TEXT NOT NULL DEFAULT 'cash',
  reference_no TEXT,
  paid_at TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'active',
  notes TEXT,
  entered_by TEXT NOT NULL,
  created_at TEXT NOT NULL,
  voided_at TEXT,
  voided_by TEXT,
  void_reason TEXT
)''',
    '''
CREATE TABLE payment_receipts(
  receipt_id TEXT PRIMARY KEY,
  receipt_no TEXT NOT NULL UNIQUE,
  payment_id TEXT NOT NULL UNIQUE REFERENCES fee_payments(payment_id),
  client_id TEXT NOT NULL REFERENCES clients(client_id),
  issued_at TEXT NOT NULL,
  amount_minor INTEGER NOT NULL CHECK(amount_minor > 0),
  currency_code TEXT NOT NULL DEFAULT 'SDG',
  received_from TEXT NOT NULL,
  payment_method TEXT NOT NULL,
  description TEXT NOT NULL,
  issued_by TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'issued',
  voided_at TEXT,
  void_reason TEXT
)''',
    '''
CREATE TRIGGER trg_receipts_no_delete
BEFORE DELETE ON payment_receipts
BEGIN
  SELECT RAISE(ABORT, 'payment_receipts cannot be deleted');
END''',
    '''
CREATE TABLE case_expenses(
  expense_id TEXT PRIMARY KEY,
  client_id TEXT NOT NULL REFERENCES clients(client_id),
  matter_id INTEGER REFERENCES matters(id),
  case_id TEXT REFERENCES court_cases(case_id),
  expense_kind TEXT NOT NULL DEFAULT 'case_expense',
  category TEXT NOT NULL,
  description TEXT NOT NULL,
  currency_code TEXT NOT NULL DEFAULT 'SDG',
  amount_minor INTEGER NOT NULL CHECK(amount_minor > 0),
  billable_to_client INTEGER NOT NULL DEFAULT 1,
  incurred_at TEXT NOT NULL,
  paid_by TEXT NOT NULL DEFAULT 'office',
  authority_or_vendor TEXT,
  receipt_ref TEXT,
  source_document_id TEXT REFERENCES documents(document_id),
  verification_status TEXT NOT NULL DEFAULT 'unverified',
  status TEXT NOT NULL DEFAULT 'active',
  notes TEXT,
  entered_by TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  voided_at TEXT,
  voided_by TEXT,
  void_reason TEXT
)''',
    'CREATE INDEX idx_fee_agreements_client ON fee_agreements(client_id, status)',
    'CREATE INDEX idx_fee_agreements_matter ON fee_agreements(matter_id)',
    'CREATE INDEX idx_fee_payments_client_date ON fee_payments(client_id, paid_at)',
    'CREATE INDEX idx_fee_payments_agreement ON fee_payments(agreement_id)',
    'CREATE INDEX idx_payment_receipts_client ON payment_receipts(client_id, issued_at)',
    'CREATE INDEX idx_case_expenses_client_date ON case_expenses(client_id, incurred_at)',
    'CREATE INDEX idx_case_expenses_case_kind ON case_expenses(case_id, expense_kind)',
  ];


  // ---- v8 (قسم القاضي والمحكمة — المرحلة 1: تسجيل وقيد القضايا واستلام المستندات) ----
  static const _v8Statements = <String>[
    '''
CREATE TABLE court_intake_receipts(
  intake_id TEXT PRIMARY KEY,
  intake_no TEXT NOT NULL UNIQUE,
  submitted_by TEXT NOT NULL,
  submission_channel TEXT NOT NULL DEFAULT 'in_person',
  summary TEXT NOT NULL,
  document_count INTEGER NOT NULL DEFAULT 0 CHECK(document_count >= 0),
  received_at TEXT NOT NULL,
  received_by TEXT NOT NULL,
  case_id TEXT REFERENCES court_cases(case_id),
  status TEXT NOT NULL DEFAULT 'received',
  notes TEXT,
  created_at TEXT NOT NULL
)''',
    '''
CREATE TABLE court_registry_entries(
  entry_id TEXT PRIMARY KEY,
  case_id TEXT NOT NULL UNIQUE REFERENCES court_cases(case_id) ON DELETE CASCADE,
  registry_no TEXT NOT NULL UNIQUE,
  is_official_external INTEGER NOT NULL DEFAULT 0,
  intake_id TEXT REFERENCES court_intake_receipts(intake_id),
  court_id TEXT REFERENCES courts(court_id),
  circuit_name TEXT,
  assigned_judge_ref TEXT,
  case_type_label TEXT,
  registered_at TEXT NOT NULL,
  file_status TEXT NOT NULL DEFAULT 'registered_local',
  registered_by TEXT NOT NULL,
  notes TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''',
    '''
CREATE TABLE case_representatives(
  representative_id TEXT PRIMARY KEY,
  case_id TEXT NOT NULL REFERENCES court_cases(case_id) ON DELETE CASCADE,
  party_id TEXT REFERENCES parties(party_id),
  display_name TEXT NOT NULL,
  rep_role TEXT NOT NULL,
  license_or_bar_ref TEXT,
  poa_ref TEXT,
  contact TEXT,
  status TEXT NOT NULL DEFAULT 'active',
  notes TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''',
    'CREATE INDEX idx_court_intake_status ON court_intake_receipts(status, received_at)',
    'CREATE INDEX idx_court_registry_court_circuit ON court_registry_entries(court_id, circuit_name)',
    'CREATE INDEX idx_court_registry_status ON court_registry_entries(file_status, registered_at)',
    'CREATE INDEX idx_case_reps_case ON case_representatives(case_id, status)',
  ];


  // ---- v9 (قسم القاضي والمحكمة — المرحلة 3: محاضر الجلسات المنظمة والمؤرخة غير القابلة للكتابة فوقها) ----
  static const _v9Statements = <String>[
    '''
CREATE TABLE structured_hearing_minutes(
  minute_id TEXT PRIMARY KEY,
  hearing_id TEXT NOT NULL REFERENCES hearings(hearing_id) ON DELETE CASCADE,
  case_id TEXT NOT NULL REFERENCES court_cases(case_id) ON DELETE CASCADE,
  version_no INTEGER NOT NULL,
  registry_no TEXT NOT NULL,
  hearing_date_utc TEXT NOT NULL,
  judge_name TEXT NOT NULL,
  attendees TEXT NOT NULL,
  absentees TEXT NOT NULL,
  party_representatives TEXT NOT NULL,
  party_requests TEXT NOT NULL,
  proceedings TEXT NOT NULL,
  submitted_documents TEXT NOT NULL,
  court_decision TEXT NOT NULL,
  postponement_reason TEXT,
  next_hearing_date_utc TEXT,
  status TEXT NOT NULL DEFAULT 'draft',
  content_sha256 TEXT NOT NULL,
  drafted_by TEXT NOT NULL,
  approved_by TEXT,
  approved_at TEXT,
  supersedes_id TEXT REFERENCES structured_hearing_minutes(minute_id),
  correction_reason TEXT,
  created_at TEXT NOT NULL,
  UNIQUE(hearing_id, version_no)
)''',
    '''
CREATE TRIGGER trg_structured_minutes_no_delete
BEFORE DELETE ON structured_hearing_minutes
BEGIN
  SELECT RAISE(ABORT, 'structured_hearing_minutes cannot be deleted');
END''',
    '''
CREATE TRIGGER trg_structured_minutes_no_overwrite
BEFORE UPDATE OF
  registry_no, hearing_date_utc, judge_name, attendees, absentees,
  party_representatives, party_requests, proceedings, submitted_documents,
  court_decision, postponement_reason, next_hearing_date_utc, content_sha256,
  created_at
ON structured_hearing_minutes
BEGIN
  SELECT RAISE(ABORT, 'structured_hearing_minutes versions are immutable; create a new version instead');
END''',
    'CREATE INDEX idx_sminutes_hearing_ver ON structured_hearing_minutes(hearing_id, version_no)',
    'CREATE INDEX idx_sminutes_case_date ON structured_hearing_minutes(case_id, created_at)',
  ];


  // ---- v10 (قسم القاضي والمحكمة — المرحلة 4: إدارة الأدلة والبينات وسجل المصدر والاعتراضات) ----
  static const _v10Statements = <String>[
    'ALTER TABLE evidence_items ADD COLUMN evidence_code TEXT',
    'ALTER TABLE evidence_items ADD COLUMN submitted_by_entity TEXT',
    "ALTER TABLE evidence_items ADD COLUMN original_or_copy TEXT NOT NULL DEFAULT 'unknown'",
    'ALTER TABLE evidence_items ADD COLUMN page_count INTEGER CHECK(page_count IS NULL OR page_count >= 0)',
    'ALTER TABLE evidence_items ADD COLUMN storage_location TEXT',
    'ALTER TABLE evidence_items ADD COLUMN document_subtype TEXT',
    '''
CREATE TABLE evidence_objections(
  objection_id TEXT PRIMARY KEY,
  evidence_id TEXT NOT NULL REFERENCES evidence_items(evidence_id) ON DELETE CASCADE,
  case_id TEXT NOT NULL REFERENCES court_cases(case_id) ON DELETE CASCADE,
  raised_by TEXT NOT NULL,
  objection_type TEXT NOT NULL,
  summary TEXT NOT NULL,
  raised_at TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'raised',
  court_note TEXT,
  entered_by TEXT NOT NULL,
  created_at TEXT NOT NULL
)''',
    'CREATE UNIQUE INDEX idx_evidence_code ON evidence_items(evidence_code) WHERE evidence_code IS NOT NULL',
    'CREATE INDEX idx_evidence_obj_evd ON evidence_objections(evidence_id, raised_at)',
    'CREATE INDEX idx_evidence_obj_case ON evidence_objections(case_id, status)',
  ];


  // ---- v11 (قسم القاضي والمحكمة — المرحلة 5: الأحكام والقرارات والأوامر والطعون والتنفيذ) ----
  static const _v11Statements = <String>[
    '''
CREATE TABLE court_judgments(
  judgment_id TEXT PRIMARY KEY,
  case_id TEXT NOT NULL REFERENCES court_cases(case_id) ON DELETE CASCADE,
  registry_no TEXT NOT NULL,
  decision_kind TEXT NOT NULL,
  version_no INTEGER NOT NULL,
  title TEXT NOT NULL,
  operative_text TEXT NOT NULL,
  reasoning TEXT NOT NULL,
  case_outcome TEXT NOT NULL,
  pronounced_at_utc TEXT,
  status TEXT NOT NULL DEFAULT 'draft',
  appeal_status TEXT NOT NULL DEFAULT 'none',
  execution_status TEXT NOT NULL DEFAULT 'not_started',
  execution_notes TEXT,
  content_sha256 TEXT NOT NULL,
  drafted_by TEXT NOT NULL,
  issued_by TEXT,
  issued_at TEXT,
  supersedes_id TEXT REFERENCES court_judgments(judgment_id),
  correction_reason TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE(case_id, decision_kind, version_no)
)''',
    '''
CREATE TRIGGER trg_judgments_no_delete
BEFORE DELETE ON court_judgments
BEGIN
  SELECT RAISE(ABORT, 'court_judgments cannot be deleted');
END''',
    '''
CREATE TRIGGER trg_judgments_no_overwrite
BEFORE UPDATE OF
  registry_no, decision_kind, title, operative_text, reasoning,
  case_outcome, pronounced_at_utc, content_sha256, issued_by, issued_at,
  created_at
ON court_judgments
WHEN OLD.status IN ('approved', 'superseded')
BEGIN
  SELECT RAISE(ABORT, 'approved court_judgments are immutable; create a new version instead');
END''',
    '''
CREATE TABLE judgment_appeals(
  appeal_id TEXT PRIMARY KEY,
  judgment_id TEXT NOT NULL REFERENCES court_judgments(judgment_id) ON DELETE CASCADE,
  case_id TEXT NOT NULL REFERENCES court_cases(case_id) ON DELETE CASCADE,
  appeal_ref TEXT,
  appellate_court TEXT,
  appellant TEXT NOT NULL,
  grounds_summary TEXT NOT NULL,
  filed_at_utc TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'filed',
  outcome_note TEXT,
  entered_by TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''',
    'CREATE INDEX idx_judgments_case_status ON court_judgments(case_id, status)',
    'CREATE INDEX idx_judgments_kind_status ON court_judgments(decision_kind, status)',
    'CREATE INDEX idx_judgment_appeals_jdg ON judgment_appeals(judgment_id, filed_at_utc)',
  ];


  // ---- v12 (قسم القاضي والمحكمة — المرحلة 6: التبليغات والإغلاق والأرشفة القضائية) ----
  static const _v12Statements = <String>[
    '''
CREATE TABLE court_notices(
  notice_id TEXT PRIMARY KEY,
  notice_no TEXT NOT NULL UNIQUE,
  case_id TEXT NOT NULL REFERENCES court_cases(case_id) ON DELETE CASCADE,
  recipient_name TEXT NOT NULL,
  recipient_role TEXT,
  notice_type TEXT NOT NULL,
  delivery_method TEXT NOT NULL,
  scheduled_date_utc TEXT,
  issued_at TEXT NOT NULL,
  served_at TEXT,
  status TEXT NOT NULL DEFAULT 'issued',
  proof_ref TEXT,
  failure_reason TEXT,
  notes TEXT,
  entered_by TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''',
    '''
CREATE TABLE court_archive_records(
  archive_id TEXT PRIMARY KEY,
  archive_no TEXT NOT NULL UNIQUE,
  case_id TEXT NOT NULL UNIQUE REFERENCES court_cases(case_id) ON DELETE CASCADE,
  registry_no TEXT NOT NULL,
  closure_reason TEXT NOT NULL,
  archived_at TEXT NOT NULL,
  storage_location TEXT,
  retention_note TEXT,
  snapshot_sha256 TEXT NOT NULL,
  archived_by TEXT NOT NULL,
  reopened_at TEXT,
  reopened_by TEXT,
  reopen_reason TEXT,
  status TEXT NOT NULL DEFAULT 'archived',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''',
    'CREATE INDEX idx_court_notices_case_status ON court_notices(case_id, status)',
    'CREATE INDEX idx_court_notices_served ON court_notices(status, issued_at)',
    'CREATE INDEX idx_court_archive_status ON court_archive_records(status, archived_at)',
  ];


  // ---- v13 (قسم المستندات والأوراق المدنية والحكومية — 5.1 تصنيف المستندات والأرشيف الشامل) ----
  static const _v13Statements = <String>[
    '''
CREATE TABLE document_archive_metadata(
  document_id TEXT PRIMARY KEY REFERENCES documents(document_id) ON DELETE CASCADE,
  primary_category TEXT NOT NULL,
  sub_category TEXT,
  doc_number TEXT,
  issuing_authority TEXT,
  holder_name TEXT,
  issued_date TEXT,
  expiry_date TEXT,
  property_ref TEXT,
  letter_subject TEXT,
  amount_minor INTEGER,
  currency_code TEXT,
  court_ref TEXT,
  case_number_ref TEXT,
  sender_or_recipient TEXT,
  extra_fields_json TEXT,
  is_original INTEGER NOT NULL DEFAULT 1,
  notes TEXT,
  updated_at TEXT NOT NULL
)''',
    'CREATE INDEX idx_doc_arch_category ON document_archive_metadata(primary_category, sub_category)',
    'CREATE INDEX idx_doc_arch_doc_no ON document_archive_metadata(doc_number)',
    'CREATE INDEX idx_doc_arch_expiry ON document_archive_metadata(expiry_date)',
  ];


  // ---- v14 (قسم المستندات — 5.2 بطاقة إدارة الملفات الشاملة بـ 15 حقلاً) ----
  static const _v14Statements = <String>[
    'ALTER TABLE document_archive_metadata ADD COLUMN description TEXT',
    'ALTER TABLE document_archive_metadata ADD COLUMN received_date TEXT',
    "ALTER TABLE document_archive_metadata ADD COLUMN archive_status TEXT NOT NULL DEFAULT 'active'",
    'CREATE INDEX idx_doc_arch_status ON document_archive_metadata(archive_status)',
  ];


  // ---- v15 (قسم المستندات — 5.3 العمليات المطلوبة وسلة المحذوفات وسياسة الاحتفاظ وسجل المشاركة المحلي) ----
  static const _v15Statements = <String>[
    'ALTER TABLE folders ADD COLUMN deleted_at TEXT',
    '''
CREATE TABLE document_share_log(
  share_id TEXT PRIMARY KEY,
  document_id TEXT NOT NULL REFERENCES documents(document_id) ON DELETE CASCADE,
  shared_to TEXT NOT NULL,
  share_channel TEXT NOT NULL,
  purpose TEXT,
  shared_by TEXT NOT NULL,
  shared_at TEXT NOT NULL,
  notes TEXT
)''',
    '''
CREATE TABLE trash_policies(
  policy_key TEXT PRIMARY KEY,
  retention_days INTEGER NOT NULL DEFAULT 30 CHECK(retention_days >= 0),
  require_double_confirm INTEGER NOT NULL DEFAULT 1,
  block_linked_folder_delete INTEGER NOT NULL DEFAULT 1,
  updated_by TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''',
    "INSERT OR IGNORE INTO trash_policies(policy_key, retention_days, require_double_confirm, block_linked_folder_delete, updated_by, updated_at) VALUES ('default', 30, 1, 1, 'system', '2026-12-22T00:00:00Z')",
    'CREATE INDEX idx_doc_share_doc ON document_share_log(document_id, shared_at)',
    'CREATE INDEX idx_folders_deleted ON folders(deleted_at)',
  ];


  // ---- v16 (قسم 6.3 — استخراج النصوص OCR: حفظ النص المصحح منفصلاً عن النص الخام) ----
  static const _v16Statements = <String>[
    'ALTER TABLE document_text ADD COLUMN corrected_text TEXT',
    'ALTER TABLE document_text ADD COLUMN reviewed_by TEXT',
    'ALTER TABLE document_text ADD COLUMN reviewed_at TEXT',
  ];


  // ---- v17 (قسم 7.1 — المكتبة القانونية والحكومية السودانية: الباب والفصل وحالة المراجعة والتعديل وملاحظات الباحث) ----
  static const _v17Statements = <String>[
    'ALTER TABLE legal_articles ADD COLUMN part_title TEXT',
    'ALTER TABLE legal_articles ADD COLUMN chapter_title TEXT',
    "ALTER TABLE legal_articles ADD COLUMN article_review_status TEXT NOT NULL DEFAULT 'not_reviewed'",
    'ALTER TABLE legal_articles ADD COLUMN amendment_details TEXT',
    'ALTER TABLE legal_articles ADD COLUMN researcher_notes TEXT',
    'CREATE INDEX idx_legal_articles_instr_no ON legal_articles(instrument_id, article_no)',
    'CREATE INDEX idx_legal_articles_review ON legal_articles(article_review_status)',
  ];


  // ---- v18 (قسم 7.2 — المعاملات الحكومية: التصنيف الـ 12 والغرض والملاحظات والنموذج ومشروعيته) ----
  static const _v18Statements = <String>[
    "ALTER TABLE government_guides ADD COLUMN category_code TEXT NOT NULL DEFAULT 'administrative'",
    'ALTER TABLE government_guides ADD COLUMN purpose TEXT',
    'ALTER TABLE government_guides ADD COLUMN notes TEXT',
    'ALTER TABLE government_guides ADD COLUMN template_ref TEXT',
    'ALTER TABLE government_guides ADD COLUMN template_legality_note TEXT',
    'CREATE INDEX idx_gov_guides_cat_status ON government_guides(category_code, verification_status)',
  ];


  // ---- v19 (قسم 7.5 — القاموس القانوني: ربط كل مصطلح بالقسم أو القانون أو المادة ذات الصلة) ----
  static const _v19Statements = <String>[
    'ALTER TABLE lessons_glossary ADD COLUMN related_instrument_id TEXT REFERENCES legal_instruments(instrument_id)',
    'ALTER TABLE lessons_glossary ADD COLUMN related_article_id TEXT REFERENCES legal_articles(article_id)',
    'ALTER TABLE lessons_glossary ADD COLUMN related_section_ref TEXT',
    'CREATE INDEX idx_lessons_glossary_kind_term ON lessons_glossary(entry_kind, title_or_term)',
  ];


  // ---- v20 (قسم 8 — نظام التذكيرات والتنبيهات المستقل وإعدادات المستخدم الخاصة) ----
  static const _v20Statements = <String>[
    "ALTER TABLE reminders ADD COLUMN reminder_type TEXT NOT NULL DEFAULT 'task'",
    'ALTER TABLE reminders ADD COLUMN sound_enabled INTEGER NOT NULL DEFAULT 1',
    'ALTER TABLE reminders ADD COLUMN vibration_enabled INTEGER NOT NULL DEFAULT 1',
    'ALTER TABLE reminders ADD COLUMN custom_sound_uri TEXT',
    'ALTER TABLE reminders ADD COLUMN repeat_until_ack INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE reminders ADD COLUMN offset_minutes INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE reminders ADD COLUMN snoozed_until TEXT',
    'ALTER TABLE reminders ADD COLUMN acknowledged_at TEXT',
    'ALTER TABLE reminders ADD COLUMN acknowledged_by TEXT',
    'ALTER TABLE reminders ADD COLUMN external_recipient_phone TEXT',
    '''
CREATE TABLE reminder_presets(
  preset_id TEXT PRIMARY KEY,
  name_ar TEXT NOT NULL,
  channel TEXT NOT NULL DEFAULT 'local_alarm',
  offsets_json TEXT NOT NULL,
  sound_enabled INTEGER NOT NULL DEFAULT 1,
  vibration_enabled INTEGER NOT NULL DEFAULT 1,
  custom_sound_uri TEXT,
  repeat_rule TEXT NOT NULL DEFAULT 'none',
  repeat_until_ack INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''',
    'CREATE INDEX idx_reminders_due_enabled ON reminders(enabled, fire_at)',
    'CREATE INDEX idx_reminders_type_channel ON reminders(reminder_type, channel)',
  ];


  /// v21: الإعدادات والتخصيص والأمان وسجل النسخ الاحتياطي المحلي (القسم 9.2 / الإعدادات).
  static const _v21Statements = <String>[
    '''
CREATE TABLE app_settings(
  id INTEGER PRIMARY KEY CHECK (id = 1),
  language_code TEXT NOT NULL DEFAULT 'ar',
  theme_mode TEXT NOT NULL DEFAULT 'system',
  primary_color_hex TEXT NOT NULL DEFAULT '#14532D',
  font_family TEXT NOT NULL DEFAULT 'Traditional Arabic',
  font_scale REAL NOT NULL DEFAULT 1.0,
  compact_mode INTEGER NOT NULL DEFAULT 0,
  default_home_section TEXT NOT NULL DEFAULT 'dashboard',
  auto_lock_minutes INTEGER NOT NULL DEFAULT 5,
  require_biometric INTEGER NOT NULL DEFAULT 0,
  screenshot_protection INTEGER NOT NULL DEFAULT 1,
  failed_attempts_limit INTEGER NOT NULL DEFAULT 5,
  audit_logging_enabled INTEGER NOT NULL DEFAULT 1,
  auto_backup_enabled INTEGER NOT NULL DEFAULT 0,
  auto_backup_interval_days INTEGER NOT NULL DEFAULT 7,
  backup_retention_count INTEGER NOT NULL DEFAULT 5,
  backup_verify_after_create INTEGER NOT NULL DEFAULT 1,
  updated_at TEXT NOT NULL,
  updated_by TEXT NOT NULL DEFAULT 'local'
)''',
    '''
CREATE TABLE backup_history(
  backup_id TEXT PRIMARY KEY,
  file_name TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  sha256 TEXT,
  schema_version INTEGER NOT NULL,
  encryption_profile TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'created',
  notes TEXT,
  created_by TEXT NOT NULL,
  created_at TEXT NOT NULL
)''',
    'CREATE INDEX idx_backup_history_created ON backup_history(created_at DESC)',
  ];


  /// v22: جدول تفويض الصلاحيات الدقيقة لكل مستخدم محلي داخل الخزينة.
  static const _v22Statements = <String>[
    '''
CREATE TABLE user_delegated_permissions(
  user_id TEXT NOT NULL REFERENCES local_users(user_id) ON DELETE CASCADE,
  permission_code TEXT NOT NULL,
  granted_by TEXT NOT NULL,
  granted_at TEXT NOT NULL,
  PRIMARY KEY (user_id, permission_code)
)''',
  ];

  /// v23: رمز خاص لكل مستخدم محلي (Argon2id) مع عداد المحاولات الفاشلة.
  static const _v26 =
      'CREATE TABLE library_meta(item_id TEXT PRIMARY KEY, title TEXT NOT NULL, '
      "description TEXT NOT NULL DEFAULT '', category TEXT NOT NULL DEFAULT '', "
      'updated_at TEXT NOT NULL)';

  static const _v25 = '''
CREATE TABLE matter_access(
  matter_id INTEGER NOT NULL REFERENCES matters(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES local_users(user_id) ON DELETE CASCADE,
  granted_by TEXT NOT NULL,
  granted_at TEXT NOT NULL,
  PRIMARY KEY (matter_id, user_id)
)''';

  static const _v24 =
      'ALTER TABLE matters ADD COLUMN responsible_user_id TEXT REFERENCES local_users(user_id)';

  static const _v23Statements = <String>[
    '''
CREATE TABLE user_pins(
  user_id TEXT PRIMARY KEY REFERENCES local_users(user_id) ON DELETE CASCADE,
  salt TEXT NOT NULL,
  pin_hash TEXT NOT NULL,
  failed_attempts INTEGER NOT NULL DEFAULT 0,
  locked_until TEXT,
  updated_at TEXT NOT NULL
)''',
  ];

  /// المستخدم الذي سجّل دخوله؛ يُنسب إليه كل حدث تدقيق خلال الجلسة.
  String? sessionUserId;

  /// دور المستخدم الحالي (رمز AppRole). يُضبط عند تسجيل الدخول.
  String? sessionRole;

  /// الأدوار التي ترى ملفات بعينها فقط (عزل ملفات المحامين).
  bool get _scoped =>
      sessionUserId != null &&
      const {'lawyer', 'assistant', 'viewer', 'archivist'}.contains(sessionRole);

  String get _uid => "'${sessionUserId!.replaceAll("'", "''")}'";

  /// شرط SQL للملف المرئي؛ [a] اسم جدول matters أو اختصاره.
  /// الملفات القديمة بلا مسؤول تبقى مرئية للمحامين فقط حتى تُسند.
  String matterScope(String a) => !_scoped
      ? '1'
      : '($a.responsible_user_id = $_uid OR $a.id IN '
          '(SELECT matter_id FROM matter_access WHERE user_id = $_uid)'
          '${sessionRole == 'lawyer' ? ' OR $a.responsible_user_id IS NULL' : ''})';

  String caseScope(String a) => !_scoped
      ? '1'
      : '($a.matter_id IN (SELECT sm.id FROM matters sm WHERE ${matterScope('sm')})'
          '${sessionRole == 'lawyer' ? ' OR $a.matter_id IS NULL' : ''})';

  /// المحامي يرى كل العملاء (لازم لفحص تعارض المصالح)؛ غيره عملاء ملفاته.
  String clientScope(String a) => !_scoped || sessionRole == 'lawyer'
      ? '1'
      : '$a.client_id IN (SELECT sm.client_id FROM matters sm '
          'WHERE sm.client_id IS NOT NULL AND ${matterScope('sm')})';

  /// يُخفي المستند المربوط بملف أو دعوى خارج النطاق؛
  /// والقارئ لا يرى غير المربوط بملف.
  String documentScope(String a) {
    if (!_scoped) return '1';
    final hidden = 'NOT EXISTS (SELECT 1 FROM document_links dl WHERE '
        'dl.document_id = $a.document_id AND ('
        "(dl.entity_type = 'matter' AND CAST(dl.entity_id AS INTEGER) NOT IN "
        "(SELECT sm.id FROM matters sm WHERE ${matterScope('sm')})) OR "
        "(dl.entity_type IN ('case', 'court_case') AND dl.entity_id NOT IN "
        "(SELECT sc.case_id FROM court_cases sc WHERE ${caseScope('sc')}))))";
    if (sessionRole != 'viewer') return hidden;
    return '($hidden AND EXISTS (SELECT 1 FROM document_links vl WHERE '
        'vl.document_id = $a.document_id))';
  }

  /// المهمة المرئية: المسندة للمستخدم، أو المرتبطة بملف/دعوى/جلسة ضمن نطاقه،
  /// وغير المرتبطة بشيء (لغير القارئ). [a] اسم جدول tasks أو اختصاره.
  String taskScope(String a) {
    if (!_scoped) return '1';
    final cases = "SELECT sc.case_id FROM court_cases sc WHERE ${caseScope('sc')}";
    return '($a.assigned_to = $_uid'
        '${sessionRole == 'viewer' ? '' : ' OR $a.linked_entity_id IS NULL'}'
        " OR ($a.linked_entity_type = 'matter' AND CAST($a.linked_entity_id AS INTEGER) IN "
        "(SELECT sm.id FROM matters sm WHERE ${matterScope('sm')}))"
        " OR ($a.linked_entity_type IN ('case', 'court_case') AND $a.linked_entity_id IN ($cases))"
        " OR ($a.linked_entity_type = 'hearing' AND $a.linked_entity_id IN "
        '(SELECT sh.hearing_id FROM hearings sh WHERE sh.case_id IN ($cases))))';
  }

  /// سجلات المالية (اتفاق/دفعة/مصروف): تتبع الملف، وإلا الدعوى.
  /// غير المربوط بأيّ منهما يتبع العميل.
  String financeScope(String a) => !_scoped
      ? '1'
      : '(CASE WHEN $a.matter_id IS NOT NULL THEN $a.matter_id IN '
          "(SELECT sm.id FROM matters sm WHERE ${matterScope('sm')}) "
          'WHEN $a.case_id IS NOT NULL THEN $a.case_id IN '
          "(SELECT sc.case_id FROM court_cases sc WHERE ${caseScope('sc')}) "
          'ELSE $a.client_id IN (SELECT fc.client_id FROM clients fc '
          "WHERE ${clientScope('fc')}) END)";

  /// الإيصال يتبع دفعته.
  String receiptScope(String a) => !_scoped
      ? '1'
      : '$a.payment_id IN (SELECT sp.payment_id FROM fee_payments sp '
          "WHERE ${financeScope('sp')})";

  /// المستخدم المعزول يرى في «آخر النشاط» أفعاله هو فقط.
  String auditScope(String a) => !_scoped ? '1' : '$a.actor_id = $_uid';

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await customStatement(_v1);
          if (schemaVersion >= 2) await customStatement(_v2);
          if (schemaVersion >= 3) {
            for (final sql in _v3Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 4) {
            for (final sql in _v4Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 5) {
            for (final sql in _v5Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 6) {
            for (final sql in _v6Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 7) {
            for (final sql in _v7Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 8) {
            for (final sql in _v8Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 9) {
            for (final sql in _v9Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 10) {
            for (final sql in _v10Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 11) {
            for (final sql in _v11Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 12) {
            for (final sql in _v12Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 13) {
            for (final sql in _v13Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 14) {
            for (final sql in _v14Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 15) {
            for (final sql in _v15Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 16) {
            for (final sql in _v16Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 17) {
            for (final sql in _v17Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 18) {
            for (final sql in _v18Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 19) {
            for (final sql in _v19Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 20) {
            for (final sql in _v20Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 21) {
            for (final sql in _v21Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 22) {
            for (final sql in _v22Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 23) {
            for (final sql in _v23Statements) {
              await customStatement(sql);
            }
          }
          if (schemaVersion >= 24) await customStatement(_v24);
          if (schemaVersion >= 25) await customStatement(_v25);
          if (schemaVersion >= 26) await customStatement(_v26);
        },
        onUpgrade: (m, from, to) async {
          if (from < 2 && to >= 2) {
            await customStatement(_v2);
          }
          if (from < 3 && to >= 3) {
            for (final sql in _v3Statements) {
              await customStatement(sql);
            }
          }
          if (from < 4 && to >= 4) {
            for (final sql in _v4Statements) {
              await customStatement(sql);
            }
          }
          if (from < 5 && to >= 5) {
            for (final sql in _v5Statements) {
              await customStatement(sql);
            }
          }
          if (from < 6 && to >= 6) {
            for (final sql in _v6Statements) {
              await customStatement(sql);
            }
          }
          if (from < 7 && to >= 7) {
            for (final sql in _v7Statements) {
              await customStatement(sql);
            }
          }
          if (from < 8 && to >= 8) {
            for (final sql in _v8Statements) {
              await customStatement(sql);
            }
          }
          if (from < 9 && to >= 9) {
            for (final sql in _v9Statements) {
              await customStatement(sql);
            }
          }
          if (from < 10 && to >= 10) {
            for (final sql in _v10Statements) {
              await customStatement(sql);
            }
          }
          if (from < 11 && to >= 11) {
            for (final sql in _v11Statements) {
              await customStatement(sql);
            }
          }
          if (from < 12 && to >= 12) {
            for (final sql in _v12Statements) {
              await customStatement(sql);
            }
          }
          if (from < 13 && to >= 13) {
            for (final sql in _v13Statements) {
              await customStatement(sql);
            }
          }
          if (from < 14 && to >= 14) {
            for (final sql in _v14Statements) {
              await customStatement(sql);
            }
          }
          if (from < 15 && to >= 15) {
            for (final sql in _v15Statements) {
              await customStatement(sql);
            }
          }
          if (from < 16 && to >= 16) {
            for (final sql in _v16Statements) {
              await customStatement(sql);
            }
          }
          if (from < 17 && to >= 17) {
            for (final sql in _v17Statements) {
              await customStatement(sql);
            }
          }
          if (from < 18 && to >= 18) {
            for (final sql in _v18Statements) {
              await customStatement(sql);
            }
          }
          if (from < 19 && to >= 19) {
            for (final sql in _v19Statements) {
              await customStatement(sql);
            }
          }
          if (from < 20 && to >= 20) {
            for (final sql in _v20Statements) {
              await customStatement(sql);
            }
          }
          if (from < 21 && to >= 21) {
            for (final sql in _v21Statements) {
              await customStatement(sql);
            }
          }
          if (from < 22 && to >= 22) {
            for (final sql in _v22Statements) {
              await customStatement(sql);
            }
          }
          if (from < 23 && to >= 23) {
            for (final sql in _v23Statements) {
              await customStatement(sql);
            }
          }
          if (from < 24 && to >= 24) await customStatement(_v24);
          if (from < 25 && to >= 25) await customStatement(_v25);
          if (from < 26 && to >= 26) await customStatement(_v26);
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  Future<void> logAudit({
    required String action,
    required String entityType,
    required String entityId,
    String actorId = 'local',
    String? beforeHash,
    String? afterHash,
    String? reason,
  }) async {
    if (schemaVersion >= 3) {
      await customInsert(
        'INSERT INTO audit_events(at, action, entity_id, actor_id, entity_type, before_hash, after_hash, reason) '
        'VALUES (?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(nowUtcIso()),
          Variable.withString(action),
          Variable.withString(entityId),
          Variable.withString(sessionUserId ?? actorId),
          Variable.withString(entityType),
          Variable<String>(beforeHash),
          Variable<String>(afterHash),
          Variable<String>(reason),
        ],
      );
    } else {
      await customInsert(
        'INSERT INTO audit_events(at, action, entity_id) VALUES (?,?,?)',
        variables: [
          Variable.withString(nowUtcIso()),
          Variable.withString(action),
          Variable.withString(entityId),
        ],
      );
    }
  }

  Future<int> addMatter(
    String title, {
    String? clientId,
    String domainCode = 'other',
    String? subject,
    String actorId = 'local',
  }) =>
      transaction(() async {
        final now = nowUtcIso();
        final id = schemaVersion >= 3
            ? await customInsert(
                'INSERT INTO matters(title, matter_uuid, client_id, domain_code, subject, status, opened_at) '
                'VALUES (?,?,?,?,?,?,?)',
                variables: [
                  Variable.withString(title),
                  Variable.withString(newUuidV4()),
                  Variable<String>(clientId),
                  Variable.withString(domainCode),
                  Variable<String>(subject),
                  Variable.withString('open'),
                  Variable.withString(now),
                ],
              )
            : await customInsert(
                'INSERT INTO matters(title) VALUES (?)',
                variables: [Variable.withString(title)],
              );
        await logAudit(
          action: 'matter.create',
          entityType: 'matter',
          entityId: '$id',
          actorId: actorId,
        );
        return id;
      });

  Future<List<Map<String, Object?>>> rows(
    String table, {
    String orderBy = 'id',
  }) async =>
      (await customSelect('SELECT * FROM $table ORDER BY $orderBy').get())
          .map((r) => r.data)
          .toList();

  Future<int> count(String table) async =>
      (await customSelect('SELECT count(*) c FROM $table').getSingle())
          .read<int>('c');
}
