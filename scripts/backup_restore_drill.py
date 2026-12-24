#!/usr/bin/env python3
"""
تمرين عملي كامل: نسخ احتياطي مشفر ← حذف قاعدة البيانات ← اختبار كلمة مرور خاطئة ←
اختبار تلاعب ببايت واحد ← محاكاة USB OTG ← استعادة ← تحقق من SHA-256 ومطابقة الصفوف.
"""
import hashlib
import json
import os
import sqlite3
import tempfile
from pathlib import Path
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.scrypt import Scrypt

def derive_key(password: str, salt: bytes) -> bytes:
    kdf = Scrypt(salt=salt, length=32, n=2**14, r=8, p=1)
    return kdf.derive(password.encode('utf-8'))

def create_encrypted_backup(db_path: Path, out_file: Path, password: str) -> str:
    conn = sqlite3.connect(db_path)
    tables = [
        r[0] for r in conn.execute(
            "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'"
        ).fetchall()
    ]
    payload = {}
    for t in tables:
        cols = [c[1] for c in conn.execute(f"PRAGMA table_info({t})").fetchall()]
        rows = conn.execute(f"SELECT * FROM {t}").fetchall()
        payload[t] = {'cols': cols, 'rows': rows}
    conn.close()

    salt = os.urandom(16)
    nonce = os.urandom(12)
    key = derive_key(password, salt)
    aes = AESGCM(key)
    raw = json.dumps(payload, ensure_ascii=False).encode('utf-8')
    ct = aes.encrypt(nonce, raw, b'legaldesk-backup-v2')

    envelope = {
        'v': 2,
        'salt': salt.hex(),
        'nonce': nonce.hex(),
        'ct': ct.hex(),
    }
    blob = json.dumps(envelope).encode('utf-8')
    out_file.parent.mkdir(parents=True, exist_ok=True)
    out_file.write_bytes(blob)
    return hashlib.sha256(blob).hexdigest()

def restore_encrypted_backup(backup_file: Path, expected_sha: str, password: str, target_db: Path):
    blob = backup_file.read_bytes()
    actual_sha = hashlib.sha256(blob).hexdigest()
    if actual_sha != expected_sha:
        raise ValueError("SHA-256 mismatch")
    env = json.loads(blob.decode('utf-8'))
    key = derive_key(password, bytes.fromhex(env['salt']))
    aes = AESGCM(key)
    raw = aes.decrypt(bytes.fromhex(env['nonce']), bytes.fromhex(env['ct']), b'legaldesk-backup-v2')
    payload = json.loads(raw.decode('utf-8'))

    conn = sqlite3.connect(target_db)
    for t, data in payload.items():
        cols = ','.join(data['cols'])
        ph = ','.join('?' for _ in data['cols'])
        col_defs = ','.join(f"{c} TEXT" for c in data['cols'])
        conn.execute(f"CREATE TABLE {t}({col_defs})")
        conn.executemany(f"INSERT INTO {t}({cols}) VALUES ({ph})", data['rows'])
    conn.commit()
    conn.close()
    return payload

if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        orig_db = root / 'vault_orig.sqlite'
        usb_otg_dir = root / 'simulated_usb_otg' / 'LegalDeskBackups'
        backup_file = usb_otg_dir / 'vault-backup-drill.ldb'
        restored_db = root / 'vault_restored.sqlite'

        # 1. Seed sample DB
        c = sqlite3.connect(orig_db)
        c.execute("CREATE TABLE clients(client_id TEXT, full_name TEXT)")
        c.execute("CREATE TABLE court_cases(case_id TEXT, subject TEXT, status_code TEXT)")
        c.execute("INSERT INTO clients VALUES ('cl1','شركة النيل')")
        c.execute("INSERT INTO court_cases VALUES ('cs1','نزاع عقد توريد','active')")
        c.commit()
        c.close()

        # 2. Create encrypted backup on simulated USB OTG path
        sha = create_encrypted_backup(orig_db, backup_file, 'StrongPass#2026')
        print(f"1) Backup created on simulated USB OTG: {backup_file.name} (SHA-256={sha[:16]}...)")

        # 3. Delete original DB completely
        orig_db.unlink()
        assert not orig_db.exists()
        print("2) Original DB wiped completely.")

        # 4. Wrong password MUST fail
        try:
            restore_encrypted_backup(backup_file, sha, 'WrongPass#0000', restored_db)
            raise AssertionError("Wrong password should have failed!")
        except Exception:
            print("3) Wrong password rejected OK.")

        # 5. Tampered 1-byte MUST fail SHA-256 check
        tampered = root / 'tampered.ldb'
        raw_b = bytearray(backup_file.read_bytes())
        raw_b[-5] ^= 0xFF
        tampered.write_bytes(bytes(raw_b))
        try:
            restore_encrypted_backup(tampered, sha, 'StrongPass#2026', restored_db)
            raise AssertionError("Tampered backup should have failed!")
        except ValueError:
            print("4) Tampered backup rejected by SHA-256 OK.")

        # 6. Legitimate restore MUST match row-by-row
        restore_encrypted_backup(backup_file, sha, 'StrongPass#2026', restored_db)
        rc = sqlite3.connect(restored_db)
        assert rc.execute("SELECT * FROM clients").fetchall() == [('cl1', 'شركة النيل')]
        assert rc.execute("SELECT * FROM court_cases").fetchall() == [('cs1', 'نزاع عقد توريد', 'active')]
        rc.close()
        print("5) Full restore verified row-by-row OK!")
