import 'dart:math' as math;

import '../models/models.dart';

/// Exception validasi bisnis pada perhitungan atau pembuatan transaksi laundry.
class OrderValidationException implements Exception {
  const OrderValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Input satu baris item layanan pada keranjang kasir sebelum disimpan.
class DraftOrderItemInput {
  const DraftOrderItemInput({
    required this.service,
    this.weightKg = 0.0,
    this.quantity = 0,
    this.notes,
  });

  final ServiceModel service;
  final double weightKg;
  final int quantity;
  final String? notes;

  DraftOrderItemInput copyWith({
    ServiceModel? service,
    double? weightKg,
    int? quantity,
    String? notes,
  }) {
    return DraftOrderItemInput(
      service: service ?? this.service,
      weightKg: weightKg ?? this.weightKg,
      quantity: quantity ?? this.quantity,
      notes: notes ?? this.notes,
    );
  }
}

/// Hasil kalkulasi lengkap dan deterministik transaksi laundry.
class OrderCalculationResult {
  const OrderCalculationResult({
    required this.itemSubtotals,
    required this.servicesSubtotal,
    required this.additionalFee,
    required this.discountAmount,
    required this.grandTotal,
    required this.tenderedAmount,
    required this.recordedPaidAmount,
    required this.changeAmount,
    required this.remainingAmount,
    required this.paymentStatus,
    required this.suggestedPaymentType,
    required this.maxEstimatedHours,
  });

  final List<int> itemSubtotals;
  final int servicesSubtotal;
  final int additionalFee;
  final int discountAmount;
  final int grandTotal;

  /// Nominal uang yang diserahkan pelanggan saat transaksi.
  final int tenderedAmount;

  /// Nominal pembayaran yang dicatat terhadap tagihan (`min(tenderedAmount, grandTotal)`).
  final int recordedPaidAmount;

  /// Uang kembalian kasir jika `tenderedAmount > grandTotal`.
  final int changeAmount;

  /// Sisa tagihan = `grandTotal - recordedPaidAmount`.
  final int remainingAmount;

  final PaymentStatus paymentStatus;
  final PaymentType suggestedPaymentType;
  final int maxEstimatedHours;
}

/// Mesin perhitungan otomatis harga layanan kiloan, satuan, biaya tambahan, diskon, dan sisa tagihan.
/// Sesuai Bagian 8 Master Prompt:
/// - Layanan kiloan: berat × harga per kg
/// - Layanan satuan: jumlah barang × harga satuan
/// - Total tagihan = total layanan + biaya tambahan - diskon
/// - Sisa tagihan = total tagihan - total pembayaran
class OrderPricingCalculator {
  OrderPricingCalculator._();

  /// Menghitung subtotal satu baris layanan berdasarkan jenis satuannya (`kg` vs `pcs`).
  static int calculateItemSubtotal({
    required ServiceUnitType unitType,
    required int unitPrice,
    double weightKg = 0.0,
    int quantity = 0,
  }) {
    if (unitPrice < 0) return 0;
    switch (unitType) {
      case ServiceUnitType.kg:
        if (weightKg <= 0) return 0;
        return (weightKg * unitPrice).round();
      case ServiceUnitType.pcs:
        if (quantity <= 0) return 0;
        return quantity * unitPrice;
    }
  }

  /// Menghitung seluruh komponen biaya pesanan secara real-time untuk tampilan kasir maupun penyimpanan.
  static OrderCalculationResult calculateOrder({
    required List<DraftOrderItemInput> items,
    int additionalFee = 0,
    int discountAmount = 0,
    int initialPaymentAmount = 0,
  }) {
    final safeAddFee = math.max(0, additionalFee);
    final safeDiscount = math.max(0, discountAmount);
    final safeTendered = math.max(0, initialPaymentAmount);

    final itemSubtotals = <int>[];
    int servicesSubtotal = 0;
    int maxHours = 24;

    for (final item in items) {
      final sub = calculateItemSubtotal(
        unitType: item.service.unitType,
        unitPrice: item.service.price,
        weightKg: item.weightKg,
        quantity: item.quantity,
      );
      itemSubtotals.add(sub);
      servicesSubtotal += sub;
      if (item.service.estimatedHours > maxHours) {
        maxHours = item.service.estimatedHours;
      }
    }

    final grossBeforeDiscount = servicesSubtotal + safeAddFee;
    final grandTotal = math.max(0, grossBeforeDiscount - safeDiscount);
    final recordedPaid = math.min(safeTendered, grandTotal);
    final changeAmount = math.max(0, safeTendered - grandTotal);
    final remainingAmount = math.max(0, grandTotal - recordedPaid);

    final paymentStatus = PaymentStatus.fromAmounts(
      totalAmount: grandTotal,
      paidAmount: recordedPaid,
    );

    final PaymentType suggestedType;
    if (recordedPaid >= grandTotal && grandTotal > 0) {
      suggestedType = PaymentType.full;
    } else {
      suggestedType = PaymentType.dp;
    }

    return OrderCalculationResult(
      itemSubtotals: itemSubtotals,
      servicesSubtotal: servicesSubtotal,
      additionalFee: safeAddFee,
      discountAmount: safeDiscount,
      grandTotal: grandTotal,
      tenderedAmount: safeTendered,
      recordedPaidAmount: recordedPaid,
      changeAmount: changeAmount,
      remainingAmount: remainingAmount,
      paymentStatus: paymentStatus,
      suggestedPaymentType: suggestedType,
      maxEstimatedHours: items.isEmpty ? 48 : maxHours,
    );
  }

  /// Memvalidasi seluruh input transaksi sebelum disimpan ke SQLite.
  static OrderCalculationResult validateAndCalculate({
    required CustomerModel? customer,
    required List<DraftOrderItemInput> items,
    required int additionalFee,
    required int discountAmount,
    required int initialPaymentAmount,
  }) {
    if (customer == null) {
      throw const OrderValidationException(
        'Pilih pelanggan terlebih dahulu sebelum menyimpan transaksi.',
      );
    }
    if (items.isEmpty) {
      throw const OrderValidationException(
        'Tambahkan minimal 1 layanan laundry ke dalam pesanan.',
      );
    }
    if (additionalFee < 0) {
      throw const OrderValidationException(
        'Biaya tambahan tidak boleh bernilai negatif.',
      );
    }
    if (discountAmount < 0) {
      throw const OrderValidationException(
        'Diskon tidak boleh bernilai negatif.',
      );
    }
    if (initialPaymentAmount < 0) {
      throw const OrderValidationException(
        'Nominal pembayaran awal tidak boleh negatif.',
      );
    }

    for (final item in items) {
      if (item.service.unitType == ServiceUnitType.kg && item.weightKg <= 0) {
        throw OrderValidationException(
          'Berat cucian untuk layanan "${item.service.name}" harus lebih dari 0 kg.',
        );
      }
      if (item.service.unitType == ServiceUnitType.pcs && item.quantity <= 0) {
        throw OrderValidationException(
          'Jumlah barang untuk layanan "${item.service.name}" minimal 1 pcs.',
        );
      }
    }

    final result = calculateOrder(
      items: items,
      additionalFee: additionalFee,
      discountAmount: discountAmount,
      initialPaymentAmount: initialPaymentAmount,
    );

    if (discountAmount > (result.servicesSubtotal + additionalFee)) {
      throw const OrderValidationException(
        'Diskon tidak boleh melebihi total layanan ditambah biaya tambahan.',
      );
    }

    if (result.grandTotal <= 0) {
      throw const OrderValidationException(
        'Total tagihan harus lebih besar dari Rp0.',
      );
    }

    return result;
  }
}
