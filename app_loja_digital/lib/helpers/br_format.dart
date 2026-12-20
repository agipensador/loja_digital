import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// Formatos brasileiros: dinheiro (R$ 1.234,56), CEP, CPF, telefone.
class Br {
  Br._();

  static final NumberFormat _money = NumberFormat.currency(
    locale: 'pt_BR',
    symbol: 'R\$',
    decimalDigits: 2,
  );

  /// R$ 1.234,56
  static String money(num value) => _money.format(value);

  /// Lê "1.234,56", "1234,56" ou "1234.56" (campos de preço).
  static num parseMoney(String text) {
    var t = text.replaceAll(RegExp(r'[^0-9,\.]'), '');
    if (t.contains(',')) t = t.replaceAll('.', '').replaceAll(',', '.');
    return num.tryParse(t) ?? 0;
  }

  /// Valor para preencher um campo de preço: "89,90".
  static String moneyInput(num value) =>
      value <= 0 ? '' : value.toStringAsFixed(2).replaceAll('.', ',');

  static String digits(String text) => text.replaceAll(RegExp(r'\D'), '');

  /// 93010-000
  static String cep(String text) {
    final d = digits(text);
    return d.length == 8 ? '${d.substring(0, 5)}-${d.substring(5)}' : text;
  }

  /// 123.456.789-09
  static String cpf(String text) {
    final d = digits(text);
    if (d.length != 11) return text;
    return '${d.substring(0, 3)}.${d.substring(3, 6)}.'
        '${d.substring(6, 9)}-${d.substring(9)}';
  }

  /// CPF válido (dígitos verificadores; rejeita 000.000.000-00 etc.).
  static bool isValidCpf(String text) {
    final d = digits(text);
    if (d.length != 11 || RegExp(r'^(\d)\1{10}$').hasMatch(d)) return false;
    int check(int len) {
      var sum = 0;
      for (var i = 0; i < len; i++) {
        sum += int.parse(d[i]) * (len + 1 - i);
      }
      final r = (sum * 10) % 11;
      return r == 10 ? 0 : r;
    }

    return check(9) == int.parse(d[9]) && check(10) == int.parse(d[10]);
  }

  /// CNPJ só com o que conta: números e, desde 2026, letras maiúsculas
  /// nas 12 primeiras posições (os 2 dígitos do fim continuam números).
  static String cnpjLimpo(String text) =>
      text.toUpperCase().replaceAll(RegExp(r'[^0-9A-Z]'), '');

  /// 12.ABC.345/01DE-35
  static String cnpj(String text) {
    final d = cnpjLimpo(text);
    if (d.length != 14) return text;
    return '${d.substring(0, 2)}.${d.substring(2, 5)}.${d.substring(5, 8)}/'
        '${d.substring(8, 12)}-${d.substring(12)}';
  }

  /// CNPJ válido, numérico ou com letras: cada caractere vale o código
  /// ASCII menos 48 (0–9 valem 0–9; A vale 17), pesos de 2 a 9 da direita
  /// para a esquerda, módulo 11. Rejeita 00.000.000/0000-00 e afins.
  static bool isValidCnpj(String text) {
    final d = cnpjLimpo(text);
    if (!RegExp(r'^[0-9A-Z]{12}[0-9]{2}$').hasMatch(d)) return false;
    if (RegExp(r'^(\d)\1{13}$').hasMatch(d)) return false;
    int check(int len) {
      var sum = 0;
      var peso = 2;
      for (var i = len - 1; i >= 0; i--) {
        sum += (d.codeUnitAt(i) - 48) * peso;
        peso = peso == 9 ? 2 : peso + 1;
      }
      final r = sum % 11;
      return r < 2 ? 0 : 11 - r;
    }

    return check(12) == int.parse(d[12]) && check(13) == int.parse(d[13]);
  }
}

/// Máscara do CNPJ (12.ABC.345/01DE-35): letras e números nas 12 primeiras
/// posições, só números nas 2 últimas; letra vira maiúscula.
class CnpjFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final buffer = StringBuffer();
    var n = 0;
    for (final ch in Br.cnpjLimpo(newValue.text).split('')) {
      if (n >= 14) break;
      if (n >= 12 && !RegExp(r'[0-9]').hasMatch(ch)) continue;
      if (n == 2 || n == 5) buffer.write('.');
      if (n == 8) buffer.write('/');
      if (n == 12) buffer.write('-');
      buffer.write(ch);
      n++;
    }
    final text = buffer.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Máscara genérica: '#' = dígito. Ex.: '#####-###' (CEP).
class MaskFormatter extends TextInputFormatter {
  MaskFormatter(this.mask);

  final String mask;

  static final cep = MaskFormatter('#####-###');
  static final cpf = MaskFormatter('###.###.###-##');

  /// Celular com 9 dígitos; fixo cabe também (fica com um dígito a menos).
  static final phone = MaskFormatter('(##) #####-####');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final buffer = StringBuffer();
    var i = 0;
    for (final ch in mask.split('')) {
      if (i >= digits.length) break;
      if (ch == '#') {
        buffer.write(digits[i++]);
      } else {
        buffer.write(ch);
      }
    }
    final text = buffer.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
