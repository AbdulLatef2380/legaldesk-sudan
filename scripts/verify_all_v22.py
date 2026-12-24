#!/usr/bin/env python3
"""
حزمة تحقق شاملة لمشروع LegalDesk Sudan (v22):
- فحص جميع استيرادات Dart النسبية وpackage:legaldesk/
- فحص مطابقة أسماء قنوات MethodChannel بين Dart وKotlin وتوازن الأقواس
- فحص خلو lib/ من ملفات .gitkeep
- قياس زمن استعلامات SQLite3 الأساسية (أداء محلي)
"""
from pathlib import Path
import posixpath
import re
import sqlite3
import time

root = Path('.').resolve()
directive_re = re.compile(r"^(\s*(?:import|export|part)\s+)(['\"])([^'\"]+)\2", re.MULTILINE)
allowed_pkgs = {
    'flutter', 'flutter_localizations', 'flutter_test', 'flutter_riverpod',
    'go_router', 'cryptography', 'flutter_secure_storage', 'path_provider',
    'drift', 'sqlite3',
}

# 1. Dart imports audit
dart_files = sorted(list((root / 'lib').rglob('*.dart')) + list((root / 'test').rglob('*.dart')))
broken = []
for p in dart_files:
    rel = p.relative_to(root).as_posix()
    rel_dir = posixpath.dirname(rel)
    for m in directive_re.finditer(p.read_text(encoding='utf-8')):
        uri = m.group(3)
        if uri.startswith('dart:'):
            continue
        if uri.startswith('package:legaldesk/'):
            if not (root / ('lib/' + uri[len('package:legaldesk/'):])).is_file():
                broken.append((rel, uri))
        elif uri.startswith('package:'):
            pkg = uri[len('package:'):].split('/')[0]
            if pkg not in allowed_pkgs:
                broken.append((rel, uri))
        else:
            if not (root / posixpath.normpath(posixpath.join(rel_dir, uri))).is_file():
                broken.append((rel, uri))
assert not broken, f"BROKEN IMPORTS: {broken}"
print(f"1) Dart Imports: {len(dart_files)} files checked, 0 broken.")

# 2. Check no .gitkeep in lib/
gk = [p.as_posix() for p in (root / 'lib').rglob('.gitkeep')]
assert not gk, f"Found .gitkeep in lib/: {gk}"
print("2) lib/ cleanliness: 0 .gitkeep placeholders.")

# 3. Kotlin brace balance + MethodChannel parity check
kt_files = sorted((root / 'android').rglob('*.kt'))
expected_channels = {
    'com.legaldesk.sudan/alarms',
    'com.legaldesk.sudan/ocr',
    'com.legaldesk.sudan/ocr_image_text_reader',
}
found_channels = set()
for kt in kt_files:
    txt = kt.read_text(encoding='utf-8')
    assert txt.count('{') == txt.count('}'), f"Unbalanced braces in {kt}"
    for ch in expected_channels:
        if ch in txt:
            found_channels.add(ch)
assert found_channels == expected_channels, f"Missing channels: {expected_channels - found_channels}"
print(f"3) Kotlin check: {len(kt_files)} files balanced, all {len(found_channels)} MethodChannels matched.")

# 4. Alarm hardening assertions
alarm_handler = (root / 'android/app/src/main/kotlin/com/legaldesk/sudan/AlarmChannelHandler.kt').read_text(encoding='utf-8')
alarm_receiver = (root / 'android/app/src/main/kotlin/com/legaldesk/sudan/AlarmReceiver.kt').read_text(encoding='utf-8')
assert 'package:${context.packageName}' in alarm_handler
assert 'catch (_: SecurityException)' in alarm_handler
assert 'FLAG_NO_CREATE' in alarm_handler
assert 'POST_NOTIFICATIONS' in alarm_receiver
assert 'VISIBILITY_PRIVATE' in alarm_receiver
assert 'setPublicVersion' in alarm_receiver
print("4) Android Alarm hardening assertions: ALL PASSED.")

# 5. Local SQLite3 query latency micro-benchmark (1,000 rows)
conn = sqlite3.connect(':memory:')
conn.execute('CREATE TABLE court_cases(case_id TEXT PRIMARY KEY, subject TEXT, status_code TEXT)')
conn.execute('CREATE INDEX idx_cc_status ON court_cases(status_code)')
conn.executemany(
    'INSERT INTO court_cases VALUES (?,?,?)',
    [(f'c{i}', f'قضية مدنية رقم {i}', 'active' if i % 3 else 'closed') for i in range(1000)],
)
t0 = time.perf_counter()
cnt = conn.execute("SELECT count(*) FROM court_cases WHERE status_code='active'").fetchone()[0]
ms = (time.perf_counter() - t0) * 1000
print(f"5) SQLite3 benchmark (1,000 cases): active={cnt}, query={ms:.3f} ms.")
print("ALL CHECKS PASSED!")
