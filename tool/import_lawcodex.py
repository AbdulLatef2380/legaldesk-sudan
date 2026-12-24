#!/usr/bin/env python3
"""يحوّل مستودع https://github.com/LawCodex/sd إلى حزمة استيراد للتطبيق.
الاستخدام:
  git clone https://github.com/LawCodex/sd
  python3 tool/import_lawcodex.py sd/ar/laws -o sudan_laws.json [--only المعاملات]
"""
import argparse, json, pathlib, re

SEEDED = {  # (كلمة في العنوان، السنة) -> معرف مسجل في التطبيق
    ('الإجراءات المدنية', '1983'): 'sd_civil_procedure_1983',
    ('الإثبات', '1994'): 'sd_evidence_1994',
    ('المحاماة', '1983'): 'sd_advocates_1983',
    ('الإجراءات الجنائية', '1991'): 'sd_criminal_procedure_1991',
    ('القانون الجنائي', '1991'): 'sd_criminal_act_1991',
    ('المعاملات المدنية', '1984'): 'sd_civil_transactions_1984',
    ('الأحوال الشخصية', '1991'): 'sd_muslim_personal_status_1991',
}
D = str.maketrans('٠١٢٣٤٥٦٧٨٩', '0123456789')
ART = re.compile(r'^\s*(?:#{1,6}\s*)?(?:\*\*)?\s*(?:المادة\s*)?\(?(\d{1,4})\)?\s*(?:\*\*)?\s*[ـ\-–.:]+\s*(.*)$')

def convert(path):
    raw = path.read_text(encoding='utf-8-sig')
    front = re.match(r'---\n(.*?)\n---\n', raw, re.S)
    meta = dict(re.findall(r'^(\w+):\s*"?(.*?)"?\s*$', front[1], re.M)) if front else {}
    body = raw[front.end():] if front else raw
    h1 = re.search(r'^#\s+(.+)$', body, re.M)
    title = meta.get('title') or (h1[1] if h1 else path.stem)
    year = path.name[:4]
    arts, cur, seen, last = [], None, set(), 0
    for line in body.splitlines():
        m = ART.match(line.translate(D))
        # الترقيم المتصاعد يمنع اعتبار البنود الداخلية أو الفهرس مواد
        if m and m[1] not in seen and last < int(m[1]) <= last + 5:
            cur = {'no': m[1], 'body': m[2].strip(' *')}
            arts.append(cur); seen.add(m[1]); last = int(m[1])
        elif cur and line.strip() and not line.startswith('#'):
            cur['body'] += '\n' + line.strip()
    arts = [a for a in arts if a['body'].strip()]
    whole = not arts or sum(len(a['body']) for a in arts) < len(body) * 0.5
    if whole:  # تنسيق غير متوقع: نحفظ النص كاملاً حتى لا يضيع شيء
        arts = [{'no': '1', 'heading': 'النص الكامل', 'body': body.strip()}]
    iid = next((v for (k, y), v in SEEDED.items() if k in title and y == year),
               f'sd_{path.stem}')
    return {
        'instrument_id': iid,
        'instrument': {'title': title, 'year': year},
        'source': {'official_title': f'قوانين السودان (الطبعة التاسعة): {title}',
                   'publisher': 'وزارة العدل السودانية — عبر LawCodex/sd',
                   'source_url': 'https://moj.gov.sd/sudanlaws/'},
        'articles': arts,
    }, whole

ap = argparse.ArgumentParser()
ap.add_argument('folder'); ap.add_argument('-o', default='sudan_laws.json')
ap.add_argument('--only', default='')
a = ap.parse_args()
packs, fallback = [], []
for f in sorted(pathlib.Path(a.folder).rglob('*.md')):
    p, whole = convert(f)
    if a.only in p['instrument']['title']:
        packs.append(p)
        if whole: fallback.append(f.name)
if not packs:
    raise SystemExit('لم يُعثر على قوانين؛ تحقق من المسار.')
pathlib.Path(a.o).write_text(json.dumps({'packages': packs}, ensure_ascii=False), encoding='utf-8')
print(f'{len(packs)} قانون، {sum(len(p["articles"]) for p in packs)} مادة -> {a.o}')
if fallback:
    print(f'{len(fallback)} قانون حُفظ كنص واحد (راجعها):', *fallback[:10])
