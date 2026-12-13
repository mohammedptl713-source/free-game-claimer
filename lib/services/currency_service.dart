import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import 'database_service.dart';

class CurrencyService {
  CurrencyService._();
  static final CurrencyService instance = CurrencyService._();

  final ValueNotifier<String> currency = ValueNotifier<String>('INR');

  final Map<String, double> _ratesFromUsd = {
    'USD': 1.0,
    'INR': 84.5,
    'EUR': 0.92,
    'GBP': 0.79,
    'CAD': 1.38,
  };

  static const Map<String, String> symbols = {
    'INR': '₹',
    'USD': '\$',
    'EUR': '€',
    'GBP': '£',
    'CAD': 'C\$',
  };

  String get symbol => symbols[currency.value] ?? '₹';

  Future<void> init() async {
    final saved =
        await DatabaseService.instance.getSetting('display_currency', 'INR');
    currency.value = symbols.containsKey(saved) ? saved : 'INR';
    _fetchLiveRates();
  }

  Future<void> setCurrency(String code) async {
    if (!symbols.containsKey(code)) return;
    currency.value = code;
    await DatabaseService.instance.setSetting('display_currency', code);
  }

  Future<void> _fetchLiveRates() async {
    try {
      final resp = await http
          .get(Uri.parse('https://open.er-api.com/v6/latest/USD'))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final rates = data['rates'] as Map<String, dynamic>?;
      if (rates == null) return;
      for (final code in _ratesFromUsd.keys.toList()) {
        final v = rates[code];
        if (v is num && v > 0) {
          _ratesFromUsd[code] = v.toDouble();
        }
      }
    } catch (_) {}
  }

  double convertUsd(double usd) {
    final rate = _ratesFromUsd[currency.value] ?? 1.0;
    return usd * rate;
  }

  String formatUsd(double usd) {
    final converted = convertUsd(usd);
    if (currency.value == 'INR') {
      return '$symbol${NumberFormat('#,##0').format(converted.round())}';
    }
    return '$symbol${converted.toStringAsFixed(2)}';
  }

  String formatUsdString(String rawUsd) {
    final cleaned = rawUsd.replaceAll(RegExp(r'[^0-9.]'), '');
    final numVal = double.tryParse(cleaned);
    if (numVal == null) return rawUsd;
    return formatUsd(numVal);
  }
}
