// «شارك الصدقة» — optional, user-initiated share poster.
//
// Rendered locally with a RepaintBoundary at 1080x1350 (4:5) in the
// approved emerald-gold identity and shared through share_plus only
// when the user taps share. Nothing is auto-shared, nothing uploads.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

const _ink = Color(0xFF04231A);
const _ink2 = Color(0xFF073B2A);
const _ink3 = Color(0xFF0B4F36);
const _gold = Color(0xFFD6B46A);
const _pale = Color(0xFFF0DDAA);

/// Said's fixed wording — father first, then everyone, joined with «و»
/// (never «ثم»). Do not reword.
const zadSadaqaWording =
    'صدقة جارية عن الحاج عبد الحميد إبراهيم الغايش وعن كل المسلمين';

/// The poster itself. Sized by its parent; designed at 1080x1350 and
/// scales down for the settings preview.
class ZadShareSadaqaPoster extends StatelessWidget {
  final Uint8List logoBytes;
  final String fixedLink;
  const ZadShareSadaqaPoster({
    super.key,
    required this.logoBytes,
    required this.fixedLink,
  });

  @override
  Widget build(BuildContext context) {
    // Design units: 360x450 logical, captured at pixelRatio 3 = 1080x1350.
    return AspectRatio(
      aspectRatio: 1080 / 1350,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_ink3, _ink2, _ink],
          ),
        ),
        child: Container(
          margin: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            border: Border.all(color: _gold, width: 1.6),
          ),
          child: Container(
            margin: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              border: Border.all(color: _gold.withValues(alpha: .45)),
            ),
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Image.memory(logoBytes,
                      width: 104, height: 104, fit: BoxFit.cover),
                ),
                const SizedBox(height: 14),
                const Text('زاد الآخرة',
                    style: TextStyle(
                        color: _gold,
                        fontSize: 44,
                        fontWeight: FontWeight.bold,
                        height: 1.15)),
                const SizedBox(height: 6),
                const Text(
                    'المصحف الشريف · تلاوات نادرة · إذاعة القرآن من القاهرة\nمواقيت الصلاة والأذان · الأذكار والابتهالات',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: _pale, fontSize: 14.5, height: 1.7)),
                const Spacer(),
                Container(width: 120, height: 1.2, color: _gold),
                const SizedBox(height: 14),
                const Text(zadSadaqaWording,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: _pale,
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                        height: 1.7)),
                const SizedBox(height: 14),
                const Text('حمّل التطبيق مباشرة:',
                    style: TextStyle(color: _gold, fontSize: 13)),
                const SizedBox(height: 4),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(fixedLink,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.white70, fontSize: 10.5, height: 1.5)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Settings entry: preview sheet with an explicit share button.
Future<void> showShareSadaqaSheet(
  BuildContext context, {
  required Uint8List logoBytes,
  required String fixedLink,
}) async {
  final boundaryKey = GlobalKey();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: _ink2,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('شارك الصدقة',
                style: TextStyle(
                    color: _pale, fontSize: 19, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text('بطاقة تُرسم على هاتفك — شاركها إن أحببت، صدقة جارية',
                style: TextStyle(color: Colors.white54, fontSize: 11.5)),
            const SizedBox(height: 14),
            Flexible(
              child: RepaintBoundary(
                key: boundaryKey,
                child: ZadShareSadaqaPoster(
                    logoBytes: logoBytes, fixedLink: fixedLink),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: _gold,
                    foregroundColor: _ink,
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                icon: const Icon(Icons.share_rounded),
                label: const Text('مشاركة البطاقة',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                onPressed: () async {
                  try {
                    final boundary = boundaryKey.currentContext
                        ?.findRenderObject() as RenderRepaintBoundary?;
                    if (boundary == null) return;
                    // Capture at exactly 1080px wide (1350 tall by aspect).
                    final ratio = 1080 / boundary.size.width;
                    final image = await boundary.toImage(pixelRatio: ratio);
                    final data =
                        await image.toByteData(format: ui.ImageByteFormat.png);
                    image.dispose();
                    if (data == null) return;
                    final dir = await getTemporaryDirectory();
                    final file = File('${dir.path}/zad-share-sadaqa.png');
                    await file.writeAsBytes(data.buffer.asUint8List(),
                        flush: true);
                    await SharePlus.instance.share(ShareParams(
                      title: 'زاد الآخرة',
                      subject: 'تطبيق زاد الآخرة — صدقة جارية',
                      text: 'تطبيق زاد الآخرة\n$zadSadaqaWording\n\n'
                          'لتحميل التطبيق مباشرة (آخر إصدار):\n$fixedLink',
                      files: [XFile(file.path, mimeType: 'image/png')],
                    ));
                  } catch (_) {
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                          content: Text('تعذّرت مشاركة البطاقة الآن')));
                    }
                  }
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
