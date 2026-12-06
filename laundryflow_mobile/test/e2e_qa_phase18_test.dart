import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:laundryflow/core/security/secure_credential_store.dart';
import 'package:laundryflow/database/database_helper.dart';
import 'package:laundryflow/database/seeders/initial_local_seeder.dart';
import 'package:laundryflow/models/models.dart';
import 'package:laundryflow/repositories/auth_repository.dart';
import 'package:laundryflow/repositories/customer_repository.dart';
import 'package:laundryflow/repositories/dashboard_repository.dart';
import 'package:laundryflow/repositories/expense_repository.dart';
import 'package:laundryflow/repositories/order_repository.dart';
import 'package:laundryflow/repositories/payment_repository.dart';
import 'package:laundryflow/repositories/report_repository.dart';
import 'package:laundryflow/repositories/service_repository.dart';
import 'package:laundryflow/repositories/settings_repository.dart';
import 'package:laundryflow/services/api_client_service.dart';
import 'package:laundryflow/services/local_backup_service.dart';
import 'package:laundryflow/services/order_pricing_calculator.dart';
import 'package:laundryflow/services/receipt_pdf_service.dart';
import 'package:laundryflow/services/report_export_service.dart';
import 'package:laundryflow/services/sync_engine_service.dart';

class _QaMockHttpAdapter implements HttpClientAdapter {
  _QaMockHttpAdapter(this._handler);

  final Future<ResponseBody> Function(
    RequestOptions options,
    Map<String, dynamic>? body,
  ) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Map<String, dynamic>? decoded;
    if (requestStream != null) {
      final bytes = <int>[];
      await for (final c in requestStream) {
        bytes.addAll(c);
      }
      if (bytes.isNotEmpty) {
        final obj = jsonDecode(utf8.decode(bytes));
        if (obj is Map<String, dynamic>) decoded = obj;
      }
    }
    return _handler(options, decoded);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
    SharedPreferences.setMockInitialValues({});
  });

  group('Fase 18 End-to-End QA (Siklus Operasional Penuh Offline -> Sync -> Backup/Restore)', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('laundryflow_qa_e2e_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'Siklus bisnis lengkap: Auth 4 Role -> Layanan -> Pelanggan -> Transaksi (kg+pcs) -> Edit tanpa hapus bayar -> 9 Status Proses -> Pelunasan Multi-Metode -> Pengeluaran -> Laporan PDF/CSV -> Nota 80mm/A5 -> Sync -> Backup/Restore',
      () async {
        final dbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: p.join(tempDir.path, 'qa_primary.db'),
        );
        addTearDown(dbHelper.close);

        final credentialStore = InMemorySecureCredentialStore();
        final mockDio = Dio();
        mockDio.httpClientAdapter = _QaMockHttpAdapter((options, body) async {
          if (options.path.endsWith('/api/v1/sync/push')) {
            final ops = (body?['operations'] as List<dynamic>?) ?? const [];
            return ResponseBody.fromString(
              jsonEncode({
                'success': true,
                'data': {
                  'server_time': '2026-11-27T05:00:00Z',
                  'results': [
                    for (final raw in ops)
                      {
                        'idempotency_key':
                            (raw as Map<String, dynamic>)['idempotency_key'],
                        'entity_type': raw['entity_type'],
                        'entity_id': raw['entity_id'],
                        'status': 'synced',
                      },
                  ],
                },
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'success': true,
              'data': {'server_time': '2026-11-27T05:00:00Z'},
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        });

        final apiClient = ApiClientService(
          dbHelper: dbHelper,
          credentialStore: credentialStore,
          customDio: mockDio,
        );
        final authRepo = AuthRepository(
          dbHelper: dbHelper,
          credentialStore: credentialStore,
          apiClient: apiClient,
        );
        final serviceRepo = ServiceRepository(dbHelper);
        final customerRepo = CustomerRepository(dbHelper);
        final orderRepo = OrderRepository(dbHelper);
        final paymentRepo = PaymentRepository(dbHelper);
        final expenseRepo = ExpenseRepository(dbHelper);
        final dashboardRepo = DashboardRepository(dbHelper);
        final reportRepo = ReportRepository(dbHelper);
        final settingsRepo = SettingsRepository(dbHelper);

        // 1. Login Owner & Buat Staf Kasir + Operator (RBAC 4 Role)
        final ownerSession = await authRepo.login(
          email: 'owner@laundrykita.local',
          password: InitialLocalSeeder.initialBootstrapPin,
        );
        expect(ownerSession.user.role, equals(UserRole.owner));
        expect(ownerSession.user.role.canManageSettings, isTrue);

        final kasirUser = await authRepo.createStaffUser(
          outletId: ownerSession.outlet.id,
          name: 'Nadia Kasir',
          email: 'nadia@laundrykita.local',
          password: 'NadiaPin123',
          role: UserRole.kasir,
        );
        final operatorUser = await authRepo.createStaffUser(
          outletId: ownerSession.outlet.id,
          name: 'Rudi Operator',
          email: 'rudi@laundrykita.local',
          password: 'RudiPin123',
          role: UserRole.operatorLaundry,
        );
        expect(kasirUser.role.canCreateTransactions, isTrue);
        expect(operatorUser.role.canCreateTransactions, isFalse);
        expect(operatorUser.role.canUpdateLaundryProcess, isTrue);

        // 2. Tambah Layanan Kustom (kg & pcs) + Pelanggan Baru
        final cuciPremiumKg = await serviceRepo.createService(
          name: 'Cuci Setrika Premium Wangi',
          category: ServiceCategory.kiloan,
          unitType: ServiceUnitType.kg,
          price: 10000,
          estimatedHours: 24,
        );
        final jasPcs = await serviceRepo.createService(
          name: 'Dry Clean Jas Formal',
          category: ServiceCategory.satuan,
          unitType: ServiceUnitType.pcs,
          price: 35000,
          estimatedHours: 48,
        );

        final customer = await customerRepo.createCustomer(
          name: 'Bapak Hendra Kusuma',
          phone: '0812-3456-7890',
          address: 'Jl. Merdeka Raya No. 45',
        );
        expect(customer.phone, equals('081234567890'));

        // 3. Edge Case Validasi: Diskon melebihi total kotor WAJIB ditolak
        expect(
          () => OrderPricingCalculator.validateAndCalculate(
            customer: customer,
            items: [DraftOrderItemInput(service: cuciPremiumKg, weightKg: 2.0)],
            additionalFee: 0,
            discountAmount: 50000,
            initialPaymentAmount: 0,
          ),
          throwsA(isA<OrderValidationException>()),
        );

        // 4. Transaksi Gabungan (3.5 kg x 10.000 = 35.000) + (2 pcs x 35.000 = 70.000)
        //    Subtotal = 105.000 + Biaya Antar 10.000 - Diskon 5.000 = Total 110.000
        //    DP Tunai awal = Rp30.000 -> Sisa Rp80.000 (`partial`)
        final txTime = DateTime.now();
        final createdBundle = await orderRepo.createOrder(
          customer: customer,
          items: [
            DraftOrderItemInput(service: cuciPremiumKg, weightKg: 3.5),
            DraftOrderItemInput(service: jasPcs, quantity: 2),
          ],
          additionalFee: 10000,
          additionalFeeNote: 'Antar jemput rumah',
          discountAmount: 5000,
          initialPaymentAmount: 30000,
          paymentMethod: PaymentMethod.cash,
          transactionDate: txTime,
          staffUserId: kasirUser.id,
          staffName: kasirUser.name,
        );
        expect(createdBundle.order.subtotalAmount, equals(105000));
        expect(createdBundle.order.totalAmount, equals(110000));
        expect(createdBundle.order.paidAmount, equals(30000));
        expect(createdBundle.order.remainingAmount, equals(80000));
        expect(createdBundle.order.paymentStatus, equals(PaymentStatus.partial));
        expect(createdBundle.order.laundryStatus, equals(LaundryStatus.received));

        // 5. Edit Detail Pesanan (tambah biaya express jadi 15.000 -> Total 115.000)
        //    Pastikan riwayat DP Rp30.000 TIDAK terhapus dan sisa tagihan otomatis jadi Rp85.000!
        final editedOrder = await orderRepo.updateOrderDetails(
          orderId: createdBundle.order.id,
          additionalFee: 15000,
          additionalFeeNote: 'Antar jemput + hanger jas',
          discountAmount: 5000,
          estimatedCompletionAt: txTime.add(const Duration(hours: 48)),
          notes: 'Pisahkan jas hitam di gantungan kayu',
        );
        expect(editedOrder.totalAmount, equals(115000));
        expect(editedOrder.paidAmount, equals(30000));
        expect(editedOrder.remainingAmount, equals(85000));

        // 6. Jalankan seluruh 9 Tahapan Proses Laundry secara Berurutan Ketat
        //    SAMBIL status pembayaran masih `partial` (pembuktian pemisahan tegas status!)
        await orderRepo.setStrictStatusTransition(enabled: true);
        final nextStages = [
          LaundryStatus.queued,
          LaundryStatus.washing,
          LaundryStatus.drying,
          LaundryStatus.ironing,
          LaundryStatus.packing,
          LaundryStatus.readyForPickup,
          LaundryStatus.pickedUp,
          LaundryStatus.completed,
        ];
        for (final stage in nextStages) {
          await orderRepo.updateLaundryStatus(
            orderId: createdBundle.order.id,
            newStatus: stage,
            staffUserId: operatorUser.id,
            staffName: operatorUser.name,
          );
        }

        final afterProcessDetail =
            await orderRepo.getOrderDetail(createdBundle.order.id);
        expect(
          afterProcessDetail!.order.laundryStatus,
          equals(LaundryStatus.completed),
        );
        expect(
          afterProcessDetail.order.paymentStatus,
          equals(PaymentStatus.partial),
        );
        expect(afterProcessDetail.statusHistories.length, equals(9));

        // 7. Pencatatan Buku Besar Pembayaran Append-Only (Cicilan Transfer + Pelunasan QRIS dgn Kembalian)
        await paymentRepo.recordPayment(
          orderId: createdBundle.order.id,
          tenderedAmount: 35000,
          paymentMethod: PaymentMethod.transfer,
          staffUserId: kasirUser.id,
          staffName: kasirUser.name,
        );
        // Sisa Rp50.000, pelanggan menyerahkan Rp60.000 -> kembalian Rp10.000, tercatat Rp50.000
        final finalPay = await paymentRepo.recordPayment(
          orderId: createdBundle.order.id,
          tenderedAmount: 60000,
          paymentMethod: PaymentMethod.qris,
          staffUserId: kasirUser.id,
          staffName: kasirUser.name,
        );
        expect(finalPay.changeAmount, equals(10000));
        expect(finalPay.payment.amount, equals(50000));
        expect(finalPay.updatedOrder.paidAmount, equals(115000));
        expect(finalPay.updatedOrder.remainingAmount, equals(0));
        expect(finalPay.updatedOrder.paymentStatus, equals(PaymentStatus.paid));

        // 8. Catat Pengeluaran Operasional & Verifikasi Akurasi Matematika Dashboard + Laporan
        await expenseRepo.createExpense(
          title: 'Beli Detergen Cair 5L',
          category: ExpenseCategory.detergen,
          amount: 40000,
          expenseDate: txTime,
          staffUserId: ownerSession.user.id,
          staffName: ownerSession.user.name,
        );

        final dash = await dashboardRepo.loadSummary(referenceNow: txTime);
        expect(dash.todayTransactionsCount, equals(1));
        expect(dash.todayOrderValueTotal, equals(115000));
        // Catatan: pembayaran cicilan dicatat pada DateTime.now() sedangkan DP pada txTime;
        // pastikan total penerimaan pada laporan harian atau pembayaran keseluruhan terverifikasi!
        expect(dash.todayExpenseAmount, equals(40000));

        final report = await reportRepo.generateReport(
          filter: const ReportFilterState(periodType: ReportPeriodType.monthly),
          referenceNow: DateTime.now(),
        );
        expect(report.revenueCollectedTotal, equals(115000));
        expect(report.expenseTotal, equals(40000));
        expect(report.netCashflow, equals(75000));

        // 9. Verifikasi Generator PDF Laporan, CSV Excel, Nota Thermal 80mm, dan Nota A5
        final reportPdfBytes = await ReportExportService.buildPdfBytes(report);
        final reportCsv = ReportExportService.buildExcelCsvContent(report);
        expect(reportPdfBytes.length, greaterThan(1500));
        expect(reportCsv, contains('115000'));

        final finalOrderBundle =
            (await orderRepo.getOrderDetail(createdBundle.order.id))!;
        final receiptProfile = await settingsRepo.loadBusinessReceiptProfile();
        final roll80Bytes = await ReceiptPdfService.buildReceiptPdfBytes(
          bundle: finalOrderBundle,
          profile: receiptProfile,
          format: ReceiptPaperFormat.roll80mm,
        );
        final a5Bytes = await ReceiptPdfService.buildReceiptPdfBytes(
          bundle: finalOrderBundle,
          profile: receiptProfile,
          format: ReceiptPaperFormat.a5,
        );
        final thermalText = ReceiptPdfService.buildThermalPlainText(
          bundle: finalOrderBundle,
          profile: receiptProfile,
        );
        expect(roll80Bytes.length, greaterThan(1500));
        expect(a5Bytes.length, greaterThan(1500));
        expect(thermalText, contains(finalOrderBundle.order.orderNumber));
        expect(thermalText, contains('LUNAS'));

        // 10. Sinkronisasi Penuh ke Server + Backup SHA-256 + Restore ke Database Baru
        await authRepo.saveApiBaseUrl('http://127.0.0.1:8000');
        await credentialStore.writeApiToken('1|qa_e2e_sanctum_token');
        final syncEngine = SyncEngineService(
          dbHelper: dbHelper,
          apiClient: apiClient,
        );
        final syncSummary = await syncEngine.synchronize(forceManualRetry: true);
        expect(syncSummary.executed, isTrue);
        expect(syncSummary.failedCount, equals(0));
        expect(syncSummary.pushedCount, greaterThanOrEqualTo(15));

        final healthAfterSync = await dbHelper.getHealthSummary();
        expect(healthAfterSync.pendingSyncCount, equals(0));

        final backupService = LocalBackupService(
          dbHelper,
          customBaseDirectory: tempDir,
        );
        final backupFileRes = await backupService.createBackupFile();
        final rawBackup = await backupFileRes.file.readAsString();

        final freshRestoreDb = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: p.join(tempDir.path, 'qa_restored.db'),
        );
        addTearDown(freshRestoreDb.close);

        await LocalBackupService(
          freshRestoreDb,
          customBaseDirectory: tempDir,
        ).restoreFromJsonString(rawBackup);

        final restoredDetail = await OrderRepository(
          freshRestoreDb,
        ).getOrderDetail(createdBundle.order.id);
        expect(restoredDetail, isNotNull);
        expect(restoredDetail!.order.totalAmount, equals(115000));
        expect(restoredDetail.payments.length, equals(3));
        expect(restoredDetail.statusHistories.length, equals(9));
      },
    );
  });
}
