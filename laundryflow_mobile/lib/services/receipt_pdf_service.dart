import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../core/platform/platform_bridge.dart';
import '../core/utils/formatters.dart';
import '../models/models.dart';

/// Generator Nota Laundry Profesional (PDF 80mm Thermal & A5, Simpan, Bagikan, Cetak,
/// serta Formatter Teks Thermal 32/48 kolom untuk ekspansi Printer Bluetooth ESC/POS).
class ReceiptPdfService {
  ReceiptPdfService._();

  static String _asciiSafe(String input) {
    return input
        .replaceAll('\u00A0', ' ')
        .replaceAll('•', '-')
        .replaceAll('×', 'x')
        .replaceAll('→', '->')
        .replaceAll('–', '-');
  }

  static String _money(num amount) => _asciiSafe(AppFormatters.rupiah(amount));

  /// Membangun teks struk terformat lebar tetap (32 karakter untuk printer Bluetooth 58mm,
  /// atau 48 karakter untuk 80mm) sebagai fondasi modul pengembangan Printer Bluetooth.
  static String buildThermalPlainText({
    required OrderDetailBundle bundle,
    required BusinessReceiptProfile profile,
    int lineWidth = 32,
  }) {
    final o = bundle.order;
    final divider = '-' * lineWidth;
    final doubleDivider = '=' * lineWidth;

    String lr(String left, String right) {
      final l = _asciiSafe(left);
      final r = _asciiSafe(right);
      final space = lineWidth - l.length - r.length;
      if (space >= 1) {
        return '$l${' ' * space}$r';
      }
      return '$l\n${' ' * (lineWidth - r.length).clamp(0, lineWidth)}$r';
    }

    final sb = StringBuffer()
      ..writeln(_asciiSafe(profile.businessName).toUpperCase())
      ..writeln(_asciiSafe(profile.businessAddress))
      ..writeln('Telp: ${_asciiSafe(profile.businessPhone)}')
      ..writeln(doubleDivider)
      ..writeln(lr('No Order:', o.orderNumber))
      ..writeln(lr('Tanggal:', AppFormatters.dateTime(o.transactionDate)))
      ..writeln(lr('Pelanggan:', o.customerNameSnapshot))
      ..writeln(lr('No HP:', o.customerPhoneSnapshot))
      ..writeln(lr('Status:', o.laundryStatus.label))
      ..writeln(divider);

    for (final item in bundle.items) {
      sb.writeln(_asciiSafe(item.serviceNameSnapshot));
      final qtySpec = item.unitType == ServiceUnitType.kg
          ? '${AppFormatters.weight(item.weightKg)} x ${_money(item.unitPrice)}'
          : '${item.quantity} pcs x ${_money(item.unitPrice)}';
      sb.writeln(lr('  $qtySpec', _money(item.subtotal)));
    }

    sb
      ..writeln(divider)
      ..writeln(lr('Subtotal:', _money(o.subtotalAmount)));
    if (o.additionalFee > 0) {
      sb.writeln(lr('Biaya Tambahan:', '+${_money(o.additionalFee)}'));
    }
    if (o.discountAmount > 0) {
      sb.writeln(lr('Diskon:', '-${_money(o.discountAmount)}'));
    }
    sb
      ..writeln(doubleDivider)
      ..writeln(lr('TOTAL:', _money(o.totalAmount)))
      ..writeln(lr('Dibayar:', _money(o.paidAmount)))
      ..writeln(lr('Sisa Tagihan:', _money(o.remainingAmount)))
      ..writeln(lr('Status Bayar:', o.paymentStatus.label.toUpperCase()))
      ..writeln(divider)
      ..writeln(
        lr('Estimasi Selesai:', AppFormatters.dateTime(o.estimatedCompletionAt)),
      );

    if (o.notes != null && o.notes!.trim().isNotEmpty) {
      sb.writeln('Catatan: ${_asciiSafe(o.notes!)}');
    }
    sb
      ..writeln(divider)
      ..writeln(_asciiSafe(profile.receiptFooter));

    return sb.toString();
  }

  /// Menghasilkan byte dokumen PDF Nota Laundry profesional (mendukung Struk 80mm & Nota A5).
  static Future<Uint8List> buildReceiptPdfBytes({
    required OrderDetailBundle bundle,
    required BusinessReceiptProfile profile,
    ReceiptPaperFormat format = ReceiptPaperFormat.roll80mm,
  }) async {
    final o = bundle.order;
    final doc = pw.Document(
      title: 'Nota ${o.orderNumber}',
      author: _asciiSafe(profile.businessName),
    );

    pw.MemoryImage? customLogo;
    final logoBytes =
        await PlatformBridge.readOptionalLocalFileBytes(profile.logoPath);
    if (logoBytes != null) {
      customLogo = pw.MemoryImage(logoBytes);
    }

    pw.Widget buildLogoBadge({double size = 34}) {
      if (customLogo != null) {
        return pw.Container(
          width: size,
          height: size,
          child: pw.Image(customLogo, fit: pw.BoxFit.contain),
        );
      }
      final initials = _asciiSafe(profile.businessName)
          .split(RegExp(r'\s+'))
          .where((s) => s.isNotEmpty)
          .take(2)
          .map((s) => s[0].toUpperCase())
          .join();
      return pw.Container(
        width: size,
        height: size,
        alignment: pw.Alignment.center,
        decoration: pw.BoxDecoration(
          color: PdfColors.teal800,
          borderRadius: pw.BorderRadius.circular(8),
        ),
        child: pw.Text(
          initials.isEmpty ? 'LF' : initials,
          style: pw.TextStyle(
            color: PdfColors.white,
            fontWeight: pw.FontWeight.bold,
            fontSize: size * 0.42,
          ),
        ),
      );
    }

    pw.Widget kvRow(
      String label,
      String value, {
      bool bold = false,
      double fontSize = 9,
      PdfColor? valueColor,
    }) {
      final style = pw.TextStyle(
        fontSize: fontSize,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        color: valueColor ?? PdfColors.black,
      );
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Text(_asciiSafe(label), style: style),
            ),
            pw.SizedBox(width: 8),
            pw.Text(_asciiSafe(value), style: style),
          ],
        ),
      );
    }

    final paymentMethodsSummary = bundle.payments.isEmpty
        ? 'Belum ada pembayaran'
        : bundle.payments
            .map((p) => '${p.paymentMethod.label} (${_money(p.amount)})')
            .join(', ');

    List<pw.Widget> buildReceiptContent({required double baseFont}) {
      return [
        // 1. Header Logo + Identitas Usaha
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            buildLogoBadge(size: format == ReceiptPaperFormat.a5 ? 42 : 34),
            pw.SizedBox(height: 6),
            pw.Text(
              _asciiSafe(profile.businessName),
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                fontSize: baseFont + 4,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              _asciiSafe(profile.businessAddress),
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: baseFont - 0.5),
            ),
            pw.Text(
              'Telp/WA: ${_asciiSafe(profile.businessPhone)}',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: baseFont - 0.5),
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Divider(thickness: 1),

        // 2. Informasi Order & Pelanggan
        kvRow('No. Order', o.orderNumber, bold: true, fontSize: baseFont),
        kvRow(
          'Tanggal Masuk',
          AppFormatters.dateTime(o.transactionDate),
          fontSize: baseFont - 0.5,
        ),
        kvRow(
          'Pelanggan',
          '${o.customerNameSnapshot} (${o.customerPhoneSnapshot})',
          bold: true,
          fontSize: baseFont - 0.5,
        ),
        kvRow(
          'Status Order',
          o.laundryStatus.label,
          fontSize: baseFont - 0.5,
        ),
        kvRow(
          'Estimasi Selesai',
          AppFormatters.dateTime(o.estimatedCompletionAt),
          bold: true,
          fontSize: baseFont - 0.5,
        ),
        pw.Divider(thickness: 0.7),

        // 3. Detail Layanan (Berat/Jumlah & Harga)
        pw.Text(
          'RINCIAN LAYANAN',
          style: pw.TextStyle(
            fontSize: baseFont - 0.5,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.SizedBox(height: 4),
        for (final item in bundle.items) ...[
          pw.Text(
            _asciiSafe(item.serviceNameSnapshot),
            style: pw.TextStyle(
              fontSize: baseFont,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          kvRow(
            item.unitType == ServiceUnitType.kg
                ? '  ${AppFormatters.weight(item.weightKg)} x ${_money(item.unitPrice)}/kg${item.quantity > 0 ? ' (${item.quantity} ptg)' : ''}'
                : '  ${item.quantity} pcs x ${_money(item.unitPrice)}/pcs',
            _money(item.subtotal),
            fontSize: baseFont - 0.5,
          ),
          pw.SizedBox(height: 2),
        ],
        pw.Divider(thickness: 0.7),

        // 4. Rincian Tagihan, Biaya Tambahan, Diskon, Total, Pembayaran & Sisa
        kvRow('Subtotal Layanan', _money(o.subtotalAmount), fontSize: baseFont - 0.5),
        kvRow(
          o.additionalFeeNote != null
              ? 'Biaya Tambahan (${o.additionalFeeNote})'
              : 'Biaya Tambahan',
          '+ ${_money(o.additionalFee)}',
          fontSize: baseFont - 0.5,
        ),
        kvRow('Diskon', '- ${_money(o.discountAmount)}', fontSize: baseFont - 0.5),
        pw.Divider(thickness: 1),
        kvRow(
          'TOTAL TAGIHAN',
          _money(o.totalAmount),
          bold: true,
          fontSize: baseFont + 1.5,
        ),
        kvRow('Pembayaran', _money(o.paidAmount), fontSize: baseFont),
        kvRow(
          'Metode Bayar',
          paymentMethodsSummary,
          fontSize: baseFont - 1,
        ),
        kvRow(
          'Sisa Tagihan',
          _money(o.remainingAmount),
          bold: true,
          fontSize: baseFont,
          valueColor:
              o.remainingAmount > 0 ? PdfColors.red800 : PdfColors.green800,
        ),
        kvRow(
          'Status Pembayaran',
          o.paymentStatus.label.toUpperCase(),
          bold: true,
          fontSize: baseFont - 0.5,
        ),

        if (o.notes != null && o.notes!.trim().isNotEmpty) ...[
          pw.Divider(thickness: 0.7),
          pw.Align(
            alignment: pw.Alignment.centerLeft,
            child: pw.Text(
              'Catatan: ${_asciiSafe(o.notes!)}',
              style: pw.TextStyle(
                fontSize: baseFont - 0.5,
                fontStyle: pw.FontStyle.italic,
              ),
            ),
          ),
        ],

        pw.SizedBox(height: 10),
        pw.Center(
          child: pw.BarcodeWidget(
            barcode: pw.Barcode.code128(),
            data: o.orderNumber,
            width: format == ReceiptPaperFormat.a5 ? 180 : 140,
            height: 34,
            drawText: false,
          ),
        ),
        pw.SizedBox(height: 8),
        pw.Text(
          _asciiSafe(profile.receiptFooter),
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            fontSize: baseFont - 1,
            color: PdfColors.grey800,
          ),
        ),
      ];
    }

    if (format == ReceiptPaperFormat.roll80mm) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.roll80.copyWith(
            marginTop: 14,
            marginBottom: 16,
            marginLeft: 10,
            marginRight: 10,
          ),
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            mainAxisSize: pw.MainAxisSize.min,
            children: buildReceiptContent(baseFont: 8.5),
          ),
        ),
      );
    } else {
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a5,
          margin: const pw.EdgeInsets.all(24),
          build: (_) => buildReceiptContent(baseFont: 10),
        ),
      );
    }

    return doc.save();
  }

  /// Menyimpan Nota PDF ke penyimpanan lokal perangkat (atau mengunduh di Browser Web).
  static Future<PlatformSavedFile> saveReceiptPdfToFile({
    required OrderDetailBundle bundle,
    required BusinessReceiptProfile profile,
    ReceiptPaperFormat format = ReceiptPaperFormat.roll80mm,
    Object? customDirectory,
    bool triggerWebDownload = true,
  }) async {
    final safeOrderNo = bundle.order.orderNumber.replaceAll(
      RegExp(r'[^A-Za-z0-9_-]'),
      '_',
    );
    final fileName = 'Nota_${safeOrderNo}_${format.name}.pdf';
    final bytes = await buildReceiptPdfBytes(
      bundle: bundle,
      profile: profile,
      format: format,
    );
    return PlatformBridge.saveBytesFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/pdf',
      customDirectory: customDirectory,
      triggerWebDownload: triggerWebDownload,
    );
  }

  /// Membagikan Nota PDF ke aplikasi lain (mis. WhatsApp pelanggan) atau unduh di Web.
  static Future<void> shareReceiptPdf({
    required OrderDetailBundle bundle,
    required BusinessReceiptProfile profile,
    ReceiptPaperFormat format = ReceiptPaperFormat.roll80mm,
  }) async {
    final file = await saveReceiptPdfToFile(
      bundle: bundle,
      profile: profile,
      format: format,
      triggerWebDownload: false,
    );
    await PlatformBridge.shareSavedFile(
      file: file,
      mimeType: 'application/pdf',
      text:
          'Nota Laundry ${bundle.order.orderNumber} - ${profile.businessName} (${AppFormatters.rupiah(bundle.order.totalAmount)})',
    );
  }

  /// Mencetak Nota PDF melalui layanan pencetakan Android.
  static Future<void> printReceiptPdf({
    required OrderDetailBundle bundle,
    required BusinessReceiptProfile profile,
    ReceiptPaperFormat format = ReceiptPaperFormat.roll80mm,
  }) async {
    await Printing.layoutPdf(
      name: 'Nota_${bundle.order.orderNumber}',
      onLayout: (_) => buildReceiptPdfBytes(
        bundle: bundle,
        profile: profile,
        format: format,
      ),
    );
  }
}
