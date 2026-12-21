import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import 'share_temp_cleanup.dart';

/// Offline sharing of a calendar day / month table as PNG or PDF.
///
/// Privacy rules baked in here:
/// - The shared content is a rendered image of a dedicated share
///   widget (Arabic RTL and the app font are therefore exact; the PDF
///   embeds that image and contains no direct Arabic text, which the
///   `pdf` package cannot shape reliably).
/// - No coordinates, no EXIF, no location metadata, and file names are
///   generic (`masjedy-day.png`) — nothing about where the user is
///   leaks through a name or a document property.
/// - Bytes are handed to the platform share sheet from memory
///   ([XFile.fromData]); no storage/photo permission is requested and
///   no file is written to shared storage. share_plus itself still
///   materialises a copy under `<temp>/<UUID>/masjedy-*.png|pdf`
///   (and on Android under `cache/share_plus/`); those copies are
///   deleted at startup, before the next share, and by delete-my-data
///   via [ShareTempCleanup] — never immediately after the share sheet
///   returns, while the receiving app may still be reading.
class ShareExport {
  ShareExport._();

  static const dayPngName = 'masjedy-day.png';
  static const dayPdfName = 'masjedy-day.pdf';
  static const monthPngName = 'masjedy-month.png';
  static const monthPdfName = 'masjedy-month.pdf';

  /// Renders the widget behind [boundaryKey] to PNG bytes.
  static Future<Uint8List> capturePng(
    GlobalKey boundaryKey, {
    double pixelRatio = 3.0,
  }) async {
    final context = boundaryKey.currentContext;
    if (context == null) throw StateError('Share preview is not mounted');
    final boundary = context.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw StateError('Could not render share image');
    return data.buffer.asUint8List();
  }

  /// Wraps PNG bytes in a one-page PDF (image only, A4 portrait).
  /// The month card is rendered at exact A4 ratio, so it fills the
  /// whole page edge to edge with no white frame; any other aspect
  /// (the day card) is fitted inside small margins on the app's dark
  /// background colour instead of white. Generated locally with the
  /// `pdf` package alone — no printing plugin, no network, no fonts
  /// to embed because there is no text layer.
  static Future<Uint8List> buildPdfFromPng(Uint8List pngBytes) async {
    // Metadata, honestly: Title is the generic 'Masjedy' and
    // author/creator/subject/keywords are OMITTED (null), not empty
    // strings. The pdf package still always writes
    // Producer = its own library URL and a CreationDate with the
    // current UTC timestamp; the date is scrubbed below.
    final doc = pw.Document(title: 'Masjedy');
    final image = pw.MemoryImage(pngBytes);
    // AppColor.surfaceDim, so fitted images never sit on white.
    const pageBackground = PdfColor.fromInt(0xFF0B1528);
    final aspect = (image.width ?? 0) / (image.height ?? 1);
    final a4Aspect = PdfPageFormat.a4.width / PdfPageFormat.a4.height;
    final fullPage = (aspect - a4Aspect).abs() < 0.02;
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: fullPage
            ? pw.EdgeInsets.zero
            : const pw.EdgeInsets.all(24),
        theme: pw.ThemeData.withFont(),
        build: (_) => pw.FullPage(
          ignoreMargins: fullPage,
          child: pw.Container(
            color: pageBackground,
            alignment: pw.Alignment.center,
            child: pw.Image(
              image,
              fit: fullPage ? pw.BoxFit.fill : pw.BoxFit.contain,
            ),
          ),
        ),
      ),
    );
    return _scrubCreationDate(await doc.save());
  }

  /// The pdf package unconditionally embeds `/CreationDate` = the
  /// current UTC timestamp, telling every recipient exactly when
  /// the file was made. There is no API to omit it, so the digits
  /// are replaced in-place with a fixed epoch value of exactly the
  /// same byte length — xref offsets therefore stay valid.
  static Uint8List _scrubCreationDate(Uint8List pdfBytes) {
    final text = String.fromCharCodes(pdfBytes);
    final match = RegExp(
      r"/CreationDate\s*\(D:(\d{14})(?:Z|[+-]\d{2}'\d{2}')\)",
    ).firstMatch(text);
    if (match == null) return pdfBytes;
    final out = Uint8List.fromList(pdfBytes);
    // Same length: 14 digits -> epoch digits; any UTC-offset digits
    // after them -> zeros.
    final digitsStart = match.start + match.group(0)!.indexOf(match.group(1)!);
    out.setRange(digitsStart, digitsStart + 14, '19700101000000'.codeUnits);
    for (var i = digitsStart + 14; i < match.end; i++) {
      if (out[i] >= 0x30 && out[i] <= 0x39) out[i] = 0x30; // '0'
    }
    return out;
  }


  static Future<void> sharePng(
    Uint8List pngBytes, {
    required String fileName,
    Rect? sharePositionOrigin,
  }) => _share(pngBytes, fileName, 'image/png', sharePositionOrigin);

  static Future<void> sharePdf(
    Uint8List pdfBytes, {
    required String fileName,
    Rect? sharePositionOrigin,
  }) => _share(pdfBytes, fileName, 'application/pdf', sharePositionOrigin);

  static Future<void> _share(
    Uint8List bytes,
    String fileName,
    String mimeType,
    Rect? sharePositionOrigin,
  ) async {
    // Remove copies left by any PREVIOUS share before creating a new
    // one. Deliberately not after this share returns: the receiving
    // app may not have read the file yet at that point.
    await ShareTempCleanup.cleanPlatformShareTemp();
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, name: fileName, mimeType: mimeType)],
        // XFile.fromData's name is ignored on IO platforms; without
        // this override share_plus invents a UUID-derived file name
        // instead of our generic masjedy-*.png|pdf (which the cleanup
        // above also relies on to recognise our files).
        fileNameOverrides: [fileName],
        // Required on iPad/iOS so the share popover anchors correctly.
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }

  /// Anchor rect for the iOS share popover, from the tapped button.
  static Rect? originOf(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }
}
