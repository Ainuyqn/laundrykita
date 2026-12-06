/// Pilihan ukuran kertas Nota PDF LaundryKita.
enum ReceiptPaperFormat {
  roll80mm('Struk 80mm'),
  a5('Nota A5');

  const ReceiptPaperFormat(this.label);
  final String label;
}

/// Profil identitas usaha yang dicetak pada kop dan kaki Nota Laundry.
class BusinessReceiptProfile {
  const BusinessReceiptProfile({
    required this.outletId,
    required this.businessName,
    required this.businessAddress,
    required this.businessPhone,
    required this.receiptFooter,
    this.logoPath,
  });

  final String outletId;
  final String businessName;
  final String businessAddress;
  final String businessPhone;
  final String receiptFooter;
  final String? logoPath;
}
