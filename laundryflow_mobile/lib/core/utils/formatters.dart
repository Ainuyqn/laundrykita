import 'package:intl/intl.dart';

/// Utilitas pemformatan mata uang Rupiah, berat/kuantitas, dan tanggal.
class AppFormatters {
  AppFormatters._();

  static final NumberFormat _rupiahFormatter = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp',
    decimalDigits: 0,
  );

  static final DateFormat _dateTimeFormatter = DateFormat('dd MMM yyyy, HH:mm');
  static final DateFormat _dateOnlyFormatter = DateFormat('dd MMM yyyy');
  static final DateFormat _orderDatePartFormatter = DateFormat('yyyyMMdd');

  static String rupiah(num amount) => _rupiahFormatter.format(amount.round());

  static String dateTime(DateTime dt) => _dateTimeFormatter.format(dt.toLocal());

  static String dateOnly(DateTime dt) => _dateOnlyFormatter.format(dt.toLocal());

  static String orderDateToken(DateTime dt) =>
      _orderDatePartFormatter.format(dt.toLocal());

  static String weight(double kg) {
    if (kg == kg.roundToDouble()) {
      return '${kg.toInt()} kg';
    }
    return '${kg.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '')} kg';
  }
}
