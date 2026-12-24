import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/theme/device_prefs.dart';

/// مقاس الورقة بالمليمتر ونص الترويسة.
typedef BlankPageSpec = ({double widthMm, double heightMm, String letterhead});

const _sizes = {'A4': (210.0, 297.0), 'A5': (148.0, 210.0)};

Future<BlankPageSpec?> askBlankPage(BuildContext context) async {
  var size = 'A4';
  final width = TextEditingController(text: '210');
  final height = TextEditingController(text: '297');
  // الترويسة تُحفظ في تفضيلات الجهاز (غير مشفرة) لإعادة استخدامها.
  final head = TextEditingController(text: DevicePrefs.letterhead);
  // لا تُتلف المتحكمات هنا: النافذة تبقى تستخدمها أثناء حركة الإغلاق.
  return showDialog<BlankPageSpec>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: const Text('ورقة جديدة'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Wrap(spacing: 8, children: [
              for (final name in [..._sizes.keys, 'مخصص'])
                ChoiceChip(
                  label: Text(name),
                  selected: size == name,
                  onSelected: (_) => set(() => size = name),
                ),
            ]),
            if (size == 'مخصص')
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: width,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'العرض (مم)'))),
                const SizedBox(width: 8),
                Expanded(
                    child: TextField(
                        controller: height,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'الطول (مم)'))),
              ]),
            TextField(
              controller: head,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'الترويسة (اختياري)'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              final (w, h) = _sizes[size] ??
                  (double.tryParse(width.text) ?? 0, double.tryParse(height.text) ?? 0);
              if (w < 50 || w > 420 || h < 50 || h > 420) {
                ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('المقاس بين 50 و420 مم.')));
                return;
              }
              final text = head.text.trim();
              await DevicePrefs.set('letterhead', text);
              if (d.mounted) {
                Navigator.pop<BlankPageSpec>(d, (widthMm: w, heightMm: h, letterhead: text));
              }
            },
            child: const Text('إنشاء'),
          ),
        ],
      ),
    ),
  );
}

/// صورة PNG بيضاء بدقة 150dpi مع الترويسة في أعلاها.
Future<Uint8List> renderBlankPage(BlankPageSpec spec) async {
  final w = (spec.widthMm / 25.4 * 150).round();
  final h = (spec.heightMm / 25.4 * 150).round();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(Colors.white, BlendMode.src);
  if (spec.letterhead.isNotEmpty) {
    final margin = w * 0.08;
    final text = TextPainter(
      text: TextSpan(
          text: spec.letterhead,
          style: TextStyle(color: Colors.black, fontSize: w * 0.026, height: 1.5)),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
      maxLines: 4,
      ellipsis: '…',
    )..layout(minWidth: w - 2 * margin, maxWidth: w - 2 * margin);
    text.paint(canvas, Offset(margin, margin / 2));
    final y = margin / 2 + text.height + margin / 4;
    canvas.drawLine(Offset(margin, y), Offset(w - margin, y),
        Paint()..strokeWidth = 2..color = Colors.black);
  }
  final image = await recorder.endRecording().toImage(w, h);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}
