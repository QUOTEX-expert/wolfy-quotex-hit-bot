import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/market.dart';

class LocalStore {
  LocalStore({FlutterSecureStorage? secureStorage}) : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  static const _tokenKey = 'finnhub_api_token';
  static const _historyKey = 'signal_history_v1';
  final FlutterSecureStorage _secureStorage;

  Future<String?> readToken() => _secureStorage.read(key: _tokenKey);
  Future<void> saveToken(String token) => _secureStorage.write(key: _tokenKey, value: token.trim());
  Future<void> clearToken() => _secureStorage.delete(key: _tokenKey);

  Future<List<Signal>> readHistory() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_historyKey);
    if (raw == null) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded.map((item) => Signal.fromJson(item as Map<String, dynamic>)).toList();
    } on FormatException {
      return [];
    } on TypeError {
      return [];
    }
  }

  Future<void> saveSignal(Signal signal) async {
    final history = await readHistory();
    if (history.isNotEmpty && history.first.generatedAt.difference(signal.generatedAt).inMilliseconds.abs() < 2000) {
      return;
    }
    final updated = [signal, ...history].take(250).map((item) => item.toJson()).toList();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_historyKey, jsonEncode(updated));
  }
}
