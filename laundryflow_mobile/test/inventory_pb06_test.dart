import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:laundryflow/database/database_helper.dart';
import 'package:laundryflow/database/database_tables.dart';
import 'package:laundryflow/models/models.dart';
import 'package:laundryflow/providers/database_provider.dart';
import 'package:laundryflow/providers/session_provider.dart';
import 'package:laundryflow/repositories/expense_repository.dart';
import 'package:laundryflow/repositories/inventory_repository.dart';
import 'package:laundryflow/screens/inventory/inventory_screen.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
    SharedPreferences.setMockInitialValues({});
  });

  group('Sprint 2 PB-06 — Tabel, Model, Fungsi, & UI Stok Bahan (Deterjen & Pewangi)', () {
    test(
      'SQLite v4 menyiapkan 4 bahan awal, mendukung tambah bahan, stok masuk + pengeluaran otomatis, pemakaian, proteksi minus, & opname',
      () async {
        final dbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        addTearDown(dbHelper.close);

        final repo = InventoryRepository(dbHelper);
        final expenseRepo = ExpenseRepository(dbHelper);

        // 1. Verifikasi 4 katalog bahan awal (Deterjen, Pewangi, Pelembut, Plastik)
        final initialItems = await repo.getItems();
        expect(initialItems.length, equals(4));
        expect(
          initialItems.any((i) => i.category == InventoryCategory.deterjen),
          isTrue,
        );
        expect(
          initialItems.any((i) => i.category == InventoryCategory.pewangi),
          isTrue,
        );

        // 2. Tambah bahan baru dengan stok awal 10 Liter -> otomatis mencatat 1 mutasi restock
        final deterjenUltra = await repo.createItem(
          name: 'Deterjen Cair Ultra Matic',
          category: InventoryCategory.deterjen,
          unit: InventoryUnit.liter,
          initialStock: 10,
          minStock: 4,
          unitCost: 22000,
          notes: 'Khusus pencucian pakaian putih & warna',
          staffName: 'Owner',
        );
        expect(deterjenUltra.currentStock, equals(10));
        expect(deterjenUltra.isLowStock, isFalse);
        expect(deterjenUltra.estimatedStockValue, equals(220000));

        // Tolak nama bahan duplikat case-insensitive
        await expectLater(
          () => repo.createItem(
            name: 'deterjen cair ultra matic',
            category: InventoryCategory.deterjen,
            unit: InventoryUnit.liter,
            minStock: 2,
          ),
          throwsA(isA<InventoryValidationException>()),
        );

        // 3. Catat Stok Masuk (Belanja 5 Liter Rp100.000) + catat otomatis ke Pengeluaran Operasional
        final afterRestock = await repo.recordRestock(
          itemId: deterjenUltra.id,
          quantity: 5,
          purchaseTotalCost: 100000,
          recordAsExpense: true,
          notes: 'Belanja jerigen 5L grosir',
          staffName: 'Owner',
        );
        expect(afterRestock.currentStock, equals(15));
        expect(afterRestock.unitCost, equals(20000)); // 100000 / 5

        final expenseReport = await expenseRepo.getExpenseReport(
          filter: const ExpenseFilterCriteria(
            periodPreset: ExpensePeriodPreset.all,
          ),
        );
        expect(expenseReport.expenses.length, equals(1));
        expect(
          expenseReport.expenses.first.category,
          equals(ExpenseCategory.detergen),
        );
        expect(expenseReport.expenses.first.amount, equals(100000));

        // 4. Catat Pemakaian 12.5 Liter -> sisa 2.5 Liter (masuk status Stok Menipis karena <= minStock 4)
        final afterUsage = await repo.recordUsage(
          itemId: deterjenUltra.id,
          quantity: 12.5,
          notes: 'Pemakaian cucian mingguan',
          staffName: 'Owner',
        );
        expect(afterUsage.currentStock, equals(2.5));
        expect(afterUsage.isLowStock, isTrue);

        // Pemakaian melebihi sisa stok (3.0 > 2.5) wajib ditolak
        await expectLater(
          () => repo.recordUsage(
            itemId: deterjenUltra.id,
            quantity: 3.0,
          ),
          throwsA(isA<InventoryValidationException>()),
        );

        // 5. Penyesuaian Stok Opname Fisik menjadi 6 Liter -> status kembali Stok Aman
        final afterOpname = await repo.adjustStock(
          itemId: deterjenUltra.id,
          actualStock: 6,
          notes: 'Koreksi hitung fisik gudang',
          staffName: 'Owner',
        );
        expect(afterOpname.currentStock, equals(6));
        expect(afterOpname.isLowStock, isFalse);

        // 6. Verifikasi buku besar mutasi (4 kejadian untuk item ini: stok awal, restock, usage, opname)
        final movements = await repo.getMovements(itemId: deterjenUltra.id);
        expect(movements.length, equals(4));

        final summary = await repo.getSummaryMetrics();
        expect(summary.totalActiveItems, equals(5));
        expect(summary.totalMovementsCount, equals(4));
      },
    );

    testWidgets(
      'InventoryScreen menampilkan ringkasan stok, filter kategori, aksi Stok Masuk, dan Tab Riwayat Mutasi',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(460, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        late DatabaseHelper testDb;
        late ActiveSessionContext ownerSession;

        await tester.runAsync(() async {
          testDb = await DatabaseHelper.openCustom(
            factory: databaseFactoryFfi,
            path: inMemoryDatabasePath,
          );
          final db = await testDb.database;
          final outlet = OutletModel.fromMap(
            (await db.query(DatabaseTables.outlets, limit: 1)).first,
          );
          final owner = UserModel.fromMap(
            (await db.query(DatabaseTables.users, limit: 1)).first,
          );
          ownerSession = ActiveSessionContext(outlet: outlet, user: owner);
        });
        addTearDown(() async {
          await tester.runAsync(() async {
            await testDb.close();
          });
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseHelperProvider.overrideWithValue(testDb),
              activeSessionProvider.overrideWith((ref) async => ownerSession),
            ],
            child: const MaterialApp(
              home: InventoryScreen(),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Daftar Stok Bahan'), findsOneWidget);
        expect(find.text('Riwayat Mutasi'), findsOneWidget);
        expect(find.text('Deterjen Cair Matic'), findsOneWidget);

        // Uji filter kategori Pewangi -> menampilkan Pewangi Laundry Sakura
        final pewangiChip = find.widgetWithText(ChoiceChip, 'Pewangi');
        await tester.ensureVisible(pewangiChip);
        await tester.pumpAndSettle();
        await tester.tap(pewangiChip);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Pewangi Laundry Sakura'), findsOneWidget);

        // Kembalikan ke filter Semua
        final semuaChip = find.widgetWithText(ChoiceChip, 'Semua');
        await tester.ensureVisible(semuaChip);
        await tester.pumpAndSettle();
        await tester.tap(semuaChip);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pumpAndSettle();

        // Tekan tombol "Stok Masuk" pada item pertama (Deterjen Cair Matic)
        await tester.tap(find.text('Stok Masuk').first);
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Catat Stok Masuk'),
          findsOneWidget,
        );

        await tester.enterText(find.byType(TextFormField).first, '8');
        await tester.runAsync(() async {
          await tester.tap(find.text('Simpan Stok Masuk'));
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pumpAndSettle();

        // Karena item stok menipis diprioritaskan di atas, filter kategori Deterjen untuk melihat stok 8 L (Stok Aman)
        final deterjenChip = find.widgetWithText(ChoiceChip, 'Deterjen');
        await tester.ensureVisible(deterjenChip);
        await tester.pumpAndSettle();
        await tester.tap(deterjenChip);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pumpAndSettle();

        expect(find.text('8 L'), findsOneWidget);
        expect(find.text('Stok Aman'), findsOneWidget);

        // Pindah ke tab Riwayat Mutasi untuk memastikan mutasi tercatat
        await tester.tap(find.text('Riwayat Mutasi'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Deterjen Cair Matic • Stok Masuk'),
          findsOneWidget,
        );
        expect(find.text('+8 L'), findsOneWidget);
      },
    );
  });
}
