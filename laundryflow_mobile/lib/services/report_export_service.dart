import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../core/platform/platform_bridge.dart';
import '../core/utils/formatters.dart';
import '../models/models.dart';

/// Layanan pembuatan dan ekspor Laporan Bisnis LaundryKita ke format PDF dan CSV (Excel-compatible)
/// secara 100% offline.
class ReportExportService {
  ReportExportService._();

  static final DateFormat _fileStampFormat = DateFormat('yyyyMMdd_HHmmss');

  static String _pdfMoney(num amount) =>
      AppFormatters.rupiah(amount).replaceAll('\u00A0', ' ');

  /// Menyusun konten CSV lengkap yang dioptimalkan untuk Microsoft Excel (UTF-8 BOM + delimiter ';').
  static String buildExcelCsvContent(ComprehensiveReportBundle report) {
    final rows = <List<dynamic>>[
      ['LAPORAN OPERASIONAL & KEUANGAN LAUNDRYKITA'],
      ['Outlet', report.outletName],
      ['Alamat', report.outletAddress],
      ['Telepon', report.outletPhone],
      ['Jenis Periode', report.periodType.label],
      [
        'Rentang Periode',
        '${AppFormatters.dateOnly(report.periodStartLocal)} s/d ${AppFormatters.dateOnly(report.periodEndInclusiveLocal)}',
      ],
      ['Dicetak Pada', AppFormatters.dateTime(report.generatedAt)],
      [],
      ['RINGKASAN KEUANGAN PERIODE'],
      ['Indikator', 'Nilai'],
      ['Jumlah Transaksi Masuk', report.ordersCount],
      ['Total Nilai Pesanan (Rp)', report.grossOrderValueTotal],
      ['Total Biaya Tambahan (Rp)', report.totalAdditionalFee],
      ['Total Diskon Diberikan (Rp)', report.totalDiscountGiven],
      ['Total Pendapatan Diterima (Rp)', report.revenueCollectedTotal],
      ['Total Pengeluaran (Rp)', report.expenseTotal],
      ['Arus Kas Bersih (Rp)', report.netCashflow],
      ['Jumlah Nota Piutang Aktif', report.receivablesCount],
      ['Total Sisa Piutang (Rp)', report.receivablesTotalAmount],
      [],
      ['RINCIAN PEMBAYARAN PER METODE'],
      ['Metode Pembayaran', 'Jumlah Transaksi', 'Total Nominal (Rp)'],
      for (final m in report.paymentMethodBreakdowns)
        [m.method.label, m.transactionsCount, m.totalAmount],
      [],
      ['LAYANAN PALING BANYAK DIGUNAKAN'],
      ['Nama Layanan', 'Satuan', 'Frekuensi Pakai', 'Total Kg', 'Total Pcs', 'Total Nilai (Rp)'],
      for (final s in report.topServices)
        [
          s.serviceName,
          s.unitType.shortUnit,
          s.usageCount,
          s.totalWeightKg,
          s.totalQuantityPcs,
          s.totalSubtotalAmount,
        ],
      [],
      ['LAPORAN PELANGGAN'],
      ['Nama Pelanggan', 'Nomor HP', 'Jumlah Order', 'Total Belanja (Rp)', 'Total Dibayar (Rp)', 'Sisa Piutang (Rp)'],
      for (final c in report.topCustomers)
        [
          c.customerName,
          c.customerPhone,
          c.ordersCount,
          c.totalOrderAmount,
          c.totalPaidAmount,
          c.totalRemainingAmount,
        ],
      [],
      ['DAFTAR TRANSAKSI PERIODE'],
      ['Nomor Order', 'Tanggal', 'Pelanggan', 'Status Proses', 'Status Bayar', 'Total (Rp)', 'Dibayar (Rp)', 'Sisa (Rp)'],
      for (final o in report.periodOrders)
        [
          o.orderNumber,
          AppFormatters.dateTime(o.transactionDate),
          o.customerNameSnapshot,
          o.laundryStatus.label,
          o.paymentStatus.label,
          o.totalAmount,
          o.paidAmount,
          o.remainingAmount,
        ],
      [],
      ['DAFTAR PENGELUARAN PERIODE'],
      ['Tanggal', 'Nama Pengeluaran', 'Kategori', 'Petugas', 'Nominal (Rp)'],
      for (final e in report.periodExpenses)
        [
          AppFormatters.dateOnly(e.expenseDate),
          e.title,
          e.category.label,
          e.recordedByName,
          e.amount,
        ],
      [],
      ['DAFTAR PIUTANG BELUM LUNAS'],
      ['Nomor Order', 'Tanggal', 'Pelanggan', 'No HP', 'Total (Rp)', 'Dibayar (Rp)', 'Sisa Piutang (Rp)'],
      for (final r in report.receivableOrders)
        [
          r.orderNumber,
          AppFormatters.dateOnly(r.transactionDate),
          r.customerNameSnapshot,
          r.customerPhoneSnapshot,
          r.totalAmount,
          r.paidAmount,
          r.remainingAmount,
        ],
    ];

    return excel.encode(rows);
  }

  /// Menghasilkan dokumen PDF Laporan Bisnis A4 profesional secara offline.
  static Future<Uint8List> buildPdfBytes(
    ComprehensiveReportBundle report,
  ) async {
    final doc = pw.Document(
      title: 'Laporan LaundryKita - ${report.periodType.label}',
      author: report.outletName,
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => [
          // Header Laporan
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    report.outletName,
                    style: pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(report.outletAddress, style: const pw.TextStyle(fontSize: 10)),
                  pw.Text('Telp: ${report.outletPhone}', style: const pw.TextStyle(fontSize: 10)),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'LAPORAN ${report.periodType.label.toUpperCase()}',
                    style: pw.TextStyle(
                      fontSize: 14,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.blueGrey800,
                    ),
                  ),
                  pw.Text(
                    '${AppFormatters.dateOnly(report.periodStartLocal)} - ${AppFormatters.dateOnly(report.periodEndInclusiveLocal)}',
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                  pw.Text(
                    'Dicetak: ${AppFormatters.dateTime(report.generatedAt)}',
                    style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Divider(),
          pw.SizedBox(height: 10),

          // Ringkasan Keuangan Utama
          pw.Text(
            '1. Ringkasan Eksekutif & Arus Kas',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: const ['Indikator', 'Nilai'],
            cellStyle: const pw.TextStyle(fontSize: 10),
            headerStyle: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
            data: [
              ['Jumlah Pesanan Masuk', '${report.ordersCount} transaksi'],
              ['Total Nilai Pesanan', _pdfMoney(report.grossOrderValueTotal)],
              ['Total Pendapatan Diterima', _pdfMoney(report.revenueCollectedTotal)],
              ['Total Pengeluaran Operasional', _pdfMoney(report.expenseTotal)],
              ['Arus Kas Bersih (Pendapatan - Pengeluaran)', _pdfMoney(report.netCashflow)],
              [
                'Total Piutang Belum Lunas (${report.receivablesCount} nota)',
                _pdfMoney(report.receivablesTotalAmount),
              ],
            ],
          ),
          pw.SizedBox(height: 16),

          // Rincian Metode Pembayaran
          pw.Text(
            '2. Laporan Pembayaran per Metode',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: const ['Metode Pembayaran', 'Jumlah Pembayaran', 'Total Diterima'],
            cellStyle: const pw.TextStyle(fontSize: 10),
            headerStyle: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.teal800),
            data: [
              for (final m in report.paymentMethodBreakdowns)
                [
                  m.method.label,
                  '${m.transactionsCount}x',
                  _pdfMoney(m.totalAmount),
                ],
            ],
          ),
          pw.SizedBox(height: 16),

          // Layanan Terlaris
          pw.Text(
            '3. Layanan Paling Banyak Digunakan',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          if (report.topServices.isEmpty)
            pw.Text('Belum ada data layanan pada periode ini.', style: const pw.TextStyle(fontSize: 10))
          else
            pw.TableHelper.fromTextArray(
              headers: const ['Layanan', 'Frekuensi', 'Volume', 'Kontribusi'],
              cellStyle: const pw.TextStyle(fontSize: 10),
              headerStyle: pw.TextStyle(
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.indigo800),
              data: [
                for (final s in report.topServices)
                  [
                    s.serviceName,
                    '${s.usageCount}x',
                    s.unitType == ServiceUnitType.kg
                        ? AppFormatters.weight(s.totalWeightKg)
                        : '${s.totalQuantityPcs} pcs',
                    _pdfMoney(s.totalSubtotalAmount),
                  ],
              ],
            ),
          pw.SizedBox(height: 16),

          // Pelanggan Terbaik
          pw.Text(
            '4. Laporan Pelanggan',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          if (report.topCustomers.isEmpty)
            pw.Text('Belum ada transaksi pelanggan pada periode ini.', style: const pw.TextStyle(fontSize: 10))
          else
            pw.TableHelper.fromTextArray(
              headers: const ['Pelanggan', 'No HP', 'Order', 'Total Belanja', 'Sisa Piutang'],
              cellStyle: const pw.TextStyle(fontSize: 9.5),
              headerStyle: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey700),
              data: [
                for (final c in report.topCustomers)
                  [
                    c.customerName,
                    c.customerPhone,
                    '${c.ordersCount}',
                    _pdfMoney(c.totalOrderAmount),
                    _pdfMoney(c.totalRemainingAmount),
                  ],
              ],
            ),
        ],
      ),
    );

    return doc.save();
  }

  /// Menyimpan berkas CSV laporan ke penyimpanan lokal aplikasi (atau mengunduh di Web).
  static Future<PlatformSavedFile> saveCsvToFile(
    ComprehensiveReportBundle report, {
    Object? customDirectory,
    bool triggerWebDownload = true,
  }) async {
    final stamp = _fileStampFormat.format(report.generatedAt);
    final fileName = 'Laporan_LaundryKita_${report.periodType.name}_$stamp.csv';
    final content = buildExcelCsvContent(report);
    final bytes = Uint8List.fromList(utf8.encode(content));
    return PlatformBridge.saveBytesFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'text/csv;charset=utf-8',
      customDirectory: customDirectory,
      triggerWebDownload: triggerWebDownload,
    );
  }

  /// Menyimpan berkas PDF laporan ke penyimpanan lokal aplikasi (atau mengunduh di Web).
  static Future<PlatformSavedFile> savePdfToFile(
    ComprehensiveReportBundle report, {
    Object? customDirectory,
    bool triggerWebDownload = true,
  }) async {
    final stamp = _fileStampFormat.format(report.generatedAt);
    final fileName = 'Laporan_LaundryKita_${report.periodType.name}_$stamp.pdf';
    final bytes = await buildPdfBytes(report);
    return PlatformBridge.saveBytesFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/pdf',
      customDirectory: customDirectory,
      triggerWebDownload: triggerWebDownload,
    );
  }

  /// Membuka pratinjau cetak/simpan PDF bawaan sistem melalui `printing`.
  static Future<void> previewOrPrintPdf(
    ComprehensiveReportBundle report,
  ) async {
    await Printing.layoutPdf(
      name: 'Laporan_LaundryKita_${report.periodType.label}',
      onLayout: (_) => buildPdfBytes(report),
    );
  }

  /// Membagikan berkas PDF atau CSV melalui menu Share Android (atau mengunduh di Web).
  static Future<void> shareExportedFile(
    PlatformSavedFile file, {
    required String title,
  }) async {
    final isCsv = file.fileName.toLowerCase().endsWith('.csv');
    await PlatformBridge.shareSavedFile(
      file: file,
      mimeType: isCsv ? 'text/csv;charset=utf-8' : 'application/pdf',
      text: title,
    );
  }
}
