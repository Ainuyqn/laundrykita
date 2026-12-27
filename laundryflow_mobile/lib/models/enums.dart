/// Status sinkronisasi data lokal terhadap server Laravel API.
enum SyncStatus {
  pending('pending', 'Menunggu Sinkron'),
  syncing('syncing', 'Sedang Sinkron'),
  synced('synced', 'Tersinkron'),
  failed('failed', 'Gagal Sinkron');

  const SyncStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static SyncStatus fromDb(String? value) {
    return SyncStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => SyncStatus.pending,
    );
  }
}

/// Empat role pengguna resmi LaundryKita beserta hak aksesnya.
enum UserRole {
  owner('owner', 'Owner'),
  admin('admin', 'Admin'),
  kasir('kasir', 'Kasir'),
  operatorLaundry('operator', 'Operator');

  const UserRole(this.dbValue, this.label);
  final String dbValue;
  final String label;

  bool get canViewFinancialReports => this == UserRole.owner || this == UserRole.admin;
  bool get canManageUsers => this == UserRole.owner;
  bool get canManageSettings => this == UserRole.owner;
  bool get canManageServices => this == UserRole.owner || this == UserRole.admin;
  bool get canCreateTransactions =>
      this == UserRole.owner || this == UserRole.admin || this == UserRole.kasir;
  bool get canManagePayments =>
      this == UserRole.owner || this == UserRole.admin || this == UserRole.kasir;
  bool get canUpdateLaundryProcess => true;

  static UserRole fromDb(String? value) {
    return UserRole.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => UserRole.kasir,
    );
  }
}

/// Satuan perhitungan harga layanan laundry.
enum ServiceUnitType {
  kg('kg', 'Kilogram (kg)', 'kg'),
  pcs('pcs', 'Satuan (pcs)', 'pcs');

  const ServiceUnitType(this.dbValue, this.label, this.shortUnit);
  final String dbValue;
  final String label;
  final String shortUnit;

  static ServiceUnitType fromDb(String? value) {
    return ServiceUnitType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => ServiceUnitType.kg,
    );
  }
}

/// Kategori layanan laundry.
enum ServiceCategory {
  kiloan('kiloan', 'Laundry Kiloan'),
  satuan('satuan', 'Laundry Satuan'),
  express('express', 'Layanan Express'),
  khusus('khusus', 'Perawatan Khusus');

  const ServiceCategory(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static ServiceCategory fromDb(String? value) {
    return ServiceCategory.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => ServiceCategory.kiloan,
    );
  }
}

/// Sembilan tahapan resmi status pengerjaan pesanan laundry.
/// Terpisah secara tegas dari status pembayaran (`PaymentStatus`).
enum LaundryStatus {
  received('received', 'Pesanan Diterima', 1),
  queued('queued', 'Menunggu Proses', 2),
  washing('washing', 'Proses Pencucian', 3),
  drying('drying', 'Proses Pengeringan', 4),
  ironing('ironing', 'Proses Setrika', 5),
  packing('packing', 'Proses Packing', 6),
  readyForPickup('ready_for_pickup', 'Siap Diambil', 7),
  pickedUp('picked_up', 'Sudah Diambil', 8),
  completed('completed', 'Selesai', 9);

  const LaundryStatus(this.dbValue, this.label, this.stepOrder);
  final String dbValue;
  final String label;
  final int stepOrder;

  bool get isActiveInWorkshop => stepOrder >= 1 && stepOrder <= 6;

  /// Memvalidasi apakah perpindahan ke `target` diizinkan.
  /// Jika `strictSequential == true`, status hanya boleh maju bertahap (+1, atau loncat pengeringan/setrika untuk layanan khusus).
  /// Jika `strictSequential == false`, petugas dapat melompat maju/koreksi selama belum `completed`.
  bool canTransitionTo(LaundryStatus target, {bool strictSequential = false}) {
    if (this == target) return false;
    if (this == LaundryStatus.completed) return false;
    if (strictSequential) {
      return target.stepOrder == stepOrder + 1;
    }
    return true;
  }

  static LaundryStatus fromDb(String? value) {
    return LaundryStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => LaundryStatus.received,
    );
  }
}

/// Status pembayaran pesanan (terpisah dari status pengerjaan).
enum PaymentStatus {
  unpaid('unpaid', 'Belum Lunas'),
  partial('partial', 'Bayar Sebagian'),
  paid('paid', 'Lunas');

  const PaymentStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static PaymentStatus fromAmounts({
    required int totalAmount,
    required int paidAmount,
  }) {
    if (paidAmount <= 0 && totalAmount > 0) {
      return PaymentStatus.unpaid;
    }
    if (paidAmount >= totalAmount) {
      return PaymentStatus.paid;
    }
    return PaymentStatus.partial;
  }

  static PaymentStatus fromDb(String? value) {
    return PaymentStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => PaymentStatus.unpaid,
    );
  }
}

/// Metode pembayaran transaksi laundry.
enum PaymentMethod {
  cash('cash', 'Tunai'),
  transfer('transfer', 'Transfer Bank'),
  qris('qris', 'QRIS');

  const PaymentMethod(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static PaymentMethod fromDb(String? value) {
    return PaymentMethod.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => PaymentMethod.cash,
    );
  }
}

/// Jenis pencatatan pembayaran pada buku besar `payments`.
enum PaymentType {
  dp('dp', 'DP (Uang Muka)'),
  partial('partial', 'Pembayaran Sebagian'),
  settlement('settlement', 'Pelunasan'),
  full('full', 'Lunas Langsung');

  const PaymentType(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static PaymentType fromDb(String? value) {
    return PaymentType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => PaymentType.full,
    );
  }
}

/// Sepuluh kategori resmi pengeluaran operasional laundry.
enum ExpenseCategory {
  detergen('detergen', 'Detergen'),
  pewangi('pewangi', 'Pewangi'),
  plastik('plastik', 'Plastik & Kemasan'),
  listrik('listrik', 'Listrik'),
  air('air', 'Air'),
  gaji('gaji', 'Gaji Karyawan'),
  sewa('sewa', 'Sewa Tempat'),
  perawatanMesin('perawatan_mesin', 'Perawatan Mesin'),
  transportasi('transportasi', 'Transportasi & Antar-Jemput'),
  lainnya('lainnya', 'Lainnya');

  const ExpenseCategory(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static ExpenseCategory fromDb(String? value) {
    return ExpenseCategory.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => ExpenseCategory.lainnya,
    );
  }
}

/// Kategori bahan operasional laundry (Sprint 2 — Backlog PB-06 Stok Bahan).
enum InventoryCategory {
  deterjen('deterjen', 'Deterjen'),
  pewangi('pewangi', 'Pewangi'),
  pelembut('pelembut', 'Pelembut / Softener'),
  pemutih('pemutih', 'Pemutih & Noda'),
  kemasan('kemasan', 'Plastik & Kemasan'),
  lainnya('lainnya', 'Bahan Lainnya');

  const InventoryCategory(this.dbValue, this.label);
  final String dbValue;
  final String label;

  ExpenseCategory get mappedExpenseCategory {
    switch (this) {
      case InventoryCategory.deterjen:
      case InventoryCategory.pemutih:
        return ExpenseCategory.detergen;
      case InventoryCategory.pewangi:
      case InventoryCategory.pelembut:
        return ExpenseCategory.pewangi;
      case InventoryCategory.kemasan:
        return ExpenseCategory.plastik;
      case InventoryCategory.lainnya:
        return ExpenseCategory.lainnya;
    }
  }

  static InventoryCategory fromDb(String? value) {
    return InventoryCategory.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => InventoryCategory.deterjen,
    );
  }
}

/// Satuan takaran stok bahan laundry.
enum InventoryUnit {
  liter('liter', 'Liter (L)', 'L'),
  ml('ml', 'Mililiter (mL)', 'mL'),
  kg('kg', 'Kilogram (kg)', 'kg'),
  gram('gram', 'Gram (g)', 'g'),
  pcs('pcs', 'Buah / Botol (pcs)', 'pcs'),
  pack('pack', 'Pak / Roll (pack)', 'pack');

  const InventoryUnit(this.dbValue, this.label, this.shortUnit);
  final String dbValue;
  final String label;
  final String shortUnit;

  static InventoryUnit fromDb(String? value) {
    return InventoryUnit.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => InventoryUnit.liter,
    );
  }
}

/// Jenis transaksi mutasi stok bahan laundry.
enum InventoryMovementType {
  restock('restock', 'Stok Masuk'),
  usage('usage', 'Pemakaian'),
  adjustment('adjustment', 'Penyesuaian Opname');

  const InventoryMovementType(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static InventoryMovementType fromDb(String? value) {
    return InventoryMovementType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => InventoryMovementType.restock,
    );
  }
}
