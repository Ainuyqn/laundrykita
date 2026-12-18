import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:laundryflow/database/database_helper.dart';
import 'package:laundryflow/providers/database_provider.dart';
import 'package:laundryflow/repositories/customer_repository.dart';
import 'package:laundryflow/repositories/service_repository.dart';
import 'package:laundryflow/screens/customers/widgets/customer_form_sheet.dart';
import 'package:laundryflow/screens/services/widgets/service_form_sheet.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
    SharedPreferences.setMockInitialValues({});
  });

  group('Sprint 2 — Validasi Form Pelanggan & Layanan + Widget Test', () {
    testWidgets(
      'CustomerFormSheet memvalidasi nama, awalan nomor HP 08/62, dan menyimpan pelanggan valid ke SQLite',
      (WidgetTester tester) async {
        late DatabaseHelper testDb;
        await tester.runAsync(() async {
          testDb = await DatabaseHelper.openCustom(
            factory: databaseFactoryFfi,
            path: inMemoryDatabasePath,
          );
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
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: CustomerFormSheet(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Submit kosong -> muncul pesan validasi wajib
        await tester.tap(find.text('Simpan Pelanggan'));
        await tester.pumpAndSettle();
        expect(find.text('Nama pelanggan minimal 2 karakter'), findsOneWidget);
        expect(
          find.text('Masukkan nomor HP valid (8-16 digit)'),
          findsOneWidget,
        );

        // 2. Nama hanya berisi angka & nomor telepon tidak diawali 08/62 -> ditolak
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), '12345');
        await tester.enterText(fields.at(1), '02199887766');
        await tester.tap(find.text('Simpan Pelanggan'));
        await tester.pumpAndSettle();

        expect(
          find.text('Nama pelanggan tidak boleh hanya berisi angka'),
          findsOneWidget,
        );
        expect(
          find.text('Nomor HP harus diawali 08 atau 62'),
          findsOneWidget,
        );

        // 3. Input data pelanggan valid -> berhasil tersimpan ke SQLite
        await tester.enterText(fields.at(0), 'Siti Rahmawati');
        await tester.enterText(fields.at(1), '081298765432');
        await tester.enterText(fields.at(2), 'Jl. Cendana No. 18');
        await tester.enterText(fields.at(3), 'Parfum sakura lembut');

        await tester.runAsync(() async {
          await tester.tap(find.text('Simpan Pelanggan'));
          await Future<void>.delayed(const Duration(milliseconds: 120));
        });
        await tester.pumpAndSettle();

        late int savedCount;
        await tester.runAsync(() async {
          final list = await CustomerRepository(testDb).getCustomers(
            searchQuery: 'Siti Rahmawati',
          );
          savedCount = list.length;
        });
        expect(savedCount, equals(1));
      },
    );

    testWidgets(
      'ServiceFormSheet memvalidasi nama layanan, batas harga minimum Rp500, estimasi jam, & menyimpan ke SQLite',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(500, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        late DatabaseHelper testDb;
        await tester.runAsync(() async {
          testDb = await DatabaseHelper.openCustom(
            factory: databaseFactoryFfi,
            path: inMemoryDatabasePath,
          );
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
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: ServiceFormSheet(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final fields = find.byType(TextFormField);

        // 1. Nama hanya angka, harga di bawah Rp500, estimasi jam > 720 -> ditolak
        await tester.enterText(fields.at(0), '999');
        await tester.enterText(fields.at(1), '100');
        await tester.enterText(fields.at(2), '900');
        await tester.tap(find.text('Simpan Layanan'));
        await tester.pumpAndSettle();

        expect(
          find.text('Nama layanan tidak boleh hanya berisi angka'),
          findsOneWidget,
        );
        expect(
          find.text('Harga layanan minimal Rp500'),
          findsOneWidget,
        );
        expect(
          find.text('Masukkan estimasi 1 - 720 jam'),
          findsOneWidget,
        );

        // 2. Pilih preset ActionChip "Express 6 Jam" & masukkan data layanan valid
        await tester.tap(find.text('Express 6 Jam'));
        await tester.pumpAndSettle();

        await tester.enterText(fields.at(0), 'Cuci Karpet Masjid');
        await tester.enterText(fields.at(1), '25000');
        await tester.enterText(fields.at(3), 'Pencucian vakum & pengeringan higienis');

        await tester.runAsync(() async {
          await tester.tap(find.text('Simpan Layanan'));
          await Future<void>.delayed(const Duration(milliseconds: 120));
        });
        await tester.pumpAndSettle();

        late bool existsInDb;
        await tester.runAsync(() async {
          final services = await ServiceRepository(testDb).getServices(
            searchQuery: 'Cuci Karpet Masjid',
          );
          existsInDb = services.isNotEmpty &&
              services.first.price == 25000 &&
              services.first.estimatedHours == 6;
        });
        expect(existsInDb, isTrue);
      },
    );
  });
}
