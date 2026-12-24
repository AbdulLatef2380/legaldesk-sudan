#!/usr/bin/env python3
"""
معيار قياس CER / WER لمحركات OCR العربية على عينات مستندات سودانية (مطابق لمنطق tesseract_ocr_and_benchmark.dart).
"""
import re
import time

def normalize_arabic(text: str) -> str:
    text = re.sub(r'[\u0610-\u061A\u064B-\u065F\u0670\u0640]', '', text)  # إزالة التشكيل والتطويل
    text = re.sub(r'[أإآ]', 'ا', text)
    text = text.replace('ة', 'ه').replace('ى', 'ي')
    return re.sub(r'\s+', ' ', text).strip()

def levenshtein(a, b) -> int:
    m, n = len(a), len(b)
    dp = list(range(n + 1))
    for i in range(1, m + 1):
        prev = dp[0]
        dp[0] = i
        for j in range(1, n + 1):
            temp = dp[j]
            cost = 0 if a[i - 1] == b[j - 1] else 1
            dp[j] = min(dp[j] + 1, dp[j - 1] + 1, prev + cost)
            prev = temp
    return dp[n]

def cer(ref: str, hyp: str, normalize: bool = True) -> float:
    r = normalize_arabic(ref) if normalize else ref
    h = normalize_arabic(hyp) if normalize else hyp
    if not r:
        return 0.0 if not h else 1.0
    return levenshtein(r, h) / len(r)

def wer(ref: str, hyp: str, normalize: bool = True) -> float:
    r = (normalize_arabic(ref) if normalize else ref).split()
    h = (normalize_arabic(hyp) if normalize else hyp).split()
    if not r:
        return 0.0 if not h else 1.0
    return levenshtein(r, h) / len(r)

if __name__ == '__main__':
    samples = [
        (
            "printed_official_letter",
            "جمهورية السودان محكمة بورتسودان المدنية رقم القضية م/2026/14",
            "جمهورية السودان محكمة بورتسودان المدنية رقم القضية م/2026/14",
        ),
        (
            "hamza_and_taa_marbuta_variant",
            "إفادة رسمية صادرة من إدارة التسجيلات",
            "افاده رسميه صادره من اداره التسجيلات",
        ),
        (
            "stamp_noise_sample",
            "يعتمد الختم الرسمي للمحكمة بتاريخ 23 ديسمبر 2026",
            "يعتمد الختم الرسمي للمحكمة بتاريخ 23 ديسمر 2026",
        ),
        (
            "mixed_ar_en",
            "طلب استخراج شهادة بحث Plot 12 Block 88",
            "طلب استخراج شهادة بحث Plot 12 Block 88",
        ),
    ]
    t0 = time.perf_counter()
    total_cer, total_wer = 0.0, 0.0
    print("=== Arabic OCR CER/WER Benchmark Verification ===")
    for name, ref, hyp in samples:
        c = cer(ref, hyp)
        w = wer(ref, hyp)
        total_cer += c
        total_wer += w
        print(f"  {name}: CER={c:.4f}, WER={w:.4f}")
    elapsed_ms = (time.perf_counter() - t0) * 1000
    print(f"AVG CER={total_cer/len(samples):.4f}, AVG WER={total_wer/len(samples):.4f} ({elapsed_ms:.2f} ms)")
    assert cer("إفادة", "افاده") == 0.0
    assert cer("مطبوع", "مطبوع") == 0.0
    print("OK - CER/WER benchmark harness verified!")
