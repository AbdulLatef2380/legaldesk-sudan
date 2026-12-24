import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/image_editor/data/image_derivative_editor.dart';
import 'package:legaldesk/features/image_editor/data/image_derivative_repository.dart';
import 'package:legaldesk/features/image_editor/domain/image_annotation_models.dart';
import 'package:legaldesk/features/documents/data/document_repository.dart';
import '../security/vault_test.dart' show MemKeyStore;

RawRgbaImage makeTestImage(int w, int h) {
  final px = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
      px[i] = (x * 40) % 256;
      px[i + 1] = (y * 40) % 256;
      px[i + 2] = 120;
      px[i + 3] = 255;
    }
  }
  return RawRgbaImage(width: w, height: h, pixels: px);
}

void main() {
  test('removeShadows whitens shaded paper and keeps ink dark', () {
    // ورقة نصفها مظلل (120) ونصفها مضاء (230) مع نقطة حبر في الظل.
    final px = Uint8List(64 * 64 * 4);
    for (var i = 0; i < 64 * 64; i++) {
      final v = i % 64 < 32 ? 120 : 230;
      px.setRange(i * 4, i * 4 + 4, [v, v, v, 255]);
    }
    const ink = (20 * 64 + 8) * 4;
    px.setRange(ink, ink + 3, [20, 20, 20]);
    final out = ImageDerivativeEditor.removeShadows(
        RawRgbaImage(width: 64, height: 64, pixels: px));
    expect(out.pixels[0], greaterThan(240));
    expect(out.pixels[ink], lessThan(60));
  });

  test('ImageDerivativeEditor supports crop, rotate, perspective, brightness, contrast, bw, sharpen, denoise, presets & multi-page PDF merge', () {
    final img = makeTestImage(6, 4);

    expect(ImageDerivativeEditor.crop(img, x: 1, y: 1, w: 3, h: 2).width, 3);
    expect(ImageDerivativeEditor.rotate90Clockwise(img).width, 4);
    expect(ImageDerivativeEditor.rotate180(img).width, 6);
    expect(ImageDerivativeEditor.rotate270Clockwise(img).height, 6);

    final warped = ImageDerivativeEditor.perspectiveWarp(
      img,
      const PerspectiveQuad(
        topLeft: NormalizedPoint(0.1, 0.1),
        topRight: NormalizedPoint(0.9, 0.05),
        bottomRight: NormalizedPoint(0.95, 0.95),
        bottomLeft: NormalizedPoint(0.05, 0.9),
      ),
      outWidth: 8,
      outHeight: 6,
    );
    expect(warped.width, 8);
    expect(warped.height, 6);

    final bright = ImageDerivativeEditor.adjustBrightness(img, 30);
    expect(bright.pixels[0], greaterThanOrEqualTo(img.pixels[0]));

    final bw = ImageDerivativeEditor.toBlackAndWhite(img);
    expect(bw.pixels[0] == 0 || bw.pixels[0] == 255, isTrue);

    expect(ImageDerivativeEditor.enhanceTextClarity(img).pixels.length, img.pixels.length);
    expect(ImageDerivativeEditor.denoiseBox3x3(img).pixels.length, img.pixels.length);

    for (final preset in ImageFilterPreset.values) {
      final out = ImageDerivativeEditor.applyFilterPreset(img, preset);
      expect(out.width, img.width);
    }

    // إعادة ترتيب الصفحات ودمج صورتين في PDF واحد
    final p1 = makeTestImage(2, 2);
    final p2 = makeTestImage(3, 2);
    final pdf = ImageDerivativeEditor.mergeImagesToPdfBytes(
      [p1, p2],
      pageOrder: [1, 0],
    );
    final header = utf8.decode(pdf.sublist(0, 8));
    expect(header, '%PDF-1.4');
    final pdfText = latin1.decode(pdf);
    expect(pdfText, contains('/Count 2'));
  });

  test('ImageDerivativeRepository prevents overwriting original & logs derivative lineage', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('صور رسمية', 'img-pass-1'),
      'img-pass-1',
    );
    final db = await VaultDb.open(session);
    const guard = PermissionGuard(role: AppRole.lawyer);
    final docs = DocumentRepository(db, session, guard);
    final repo = ImageDerivativeRepository(db, guard, actorId: 'lawyer_1');

    final orig = await docs.importOriginal(
      originalName: 'صورة_عقد_رسمي.png',
      bytes: 'SYNTHETIC-OFFICIAL-SCAN'.codeUnits,
      mimeType: 'image/png',
    );

    // منع استخدام معرّف كائن الأصل نفسه (حماية من الكتابة فوق الأصل)
    expect(
      () => repo.createDerivativeVersion(
        sourceDocumentId: orig.documentId,
        derivativeKind: ImageDerivativeKind.workingCopy,
        derivativeSha256: 'hash_copy_1',
        derivativeEncryptedObjectId: orig.encryptedObjectId,
      ),
      throwsA(isA<ValidationError>()),
    );

    // إنشاء نسخة عمل محسَّنة
    final v1 = await repo.createDerivativeVersion(
      sourceDocumentId: orig.documentId,
      derivativeKind: ImageDerivativeKind.workingCopy,
      derivativeSha256: 'hash_work_1',
      derivativeEncryptedObjectId: '${orig.encryptedObjectId}-work-1',
      operationsApplied: ['perspectiveWarp', 'filter:shadows', 'enhanceTextClarity'],
      note: 'تحسين قراءة العقد دون تعديل الأصل',
    );

    // إنشاء نسخة مشروحة بملاحظة وسهم
    final v2 = await repo.createDerivativeVersion(
      sourceDocumentId: orig.documentId,
      derivativeKind: ImageDerivativeKind.annotatedCopy,
      derivativeSha256: 'hash_ann_1',
      derivativeEncryptedObjectId: '${orig.encryptedObjectId}-ann-1',
      parentVersionId: v1.versionId,
      operationsApplied: ['annotation:arrow', 'annotation:note'],
      annotations: [
        const ImageAnnotation(
          id: 'ann-1',
          kind: ImageAnnotationKind.arrow,
          start: NormalizedPoint(0.2, 0.3),
          end: NormalizedPoint(0.6, 0.3),
          text: 'بند التوقيع محل المراجعة',
          createdBy: 'lawyer_1',
          createdAt: '2026-12-22T21:00:00Z',
        ),
      ],
    );

    final history = await repo.listDerivatives(orig.documentId);
    expect(history.length, 2);
    expect(history.map((h) => h.versionId), containsAll([v1.versionId, v2.versionId]));
    expect(
      history.firstWhere((h) => h.versionId == v2.versionId).annotations.single.text,
      'بند التوقيع محل المراجعة',
    );

    await db.close();
    session.lock();
  });
}
