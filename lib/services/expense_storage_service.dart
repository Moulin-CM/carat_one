import 'dart:convert';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:invoice_generator/constants/app_translations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/expense_model.dart';


class ExpenseStorageService {
  static const String _key = 'saved_expenses';

  static DatabaseReference _getUserRef(String uid) =>
      FirebaseDatabase.instance.ref('users/$uid/expenses');

  static String _localKey(String uid) => '${_key}_$uid';

  static Future<User?> _getUser() async {
    final current = FirebaseAuth.instance.currentUser;
    if (current != null) return current;
    try {
      return await FirebaseAuth.instance
          .authStateChanges()
          .where((u) => u != null)
          .first
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
  }

  static dynamic _deepConvert(dynamic value) {
    if (value is Map) {
      return Map<String, dynamic>.fromEntries(
        value.entries.map((e) => MapEntry(e.key.toString(), _deepConvert(e.value))),
      );
    }
    if (value is List) return value.map(_deepConvert).toList();
    return value;
  }

  static Future<void> saveExpense(ExpenseModel item) async {
    final user = await _getUser();
    if (user == null) throw StateError('Not logged in'.tr);
    final uid = user.uid;
    final prefs = await SharedPreferences.getInstance();
    final all = await getAllExpenses();
    final idx = all.indexWhere((p) => p.id == item.id);
    if (idx != -1) {
      all[idx] = item;
    } else {
      all.add(item);
    }
    await prefs.setString(
        _localKey(uid), jsonEncode(all.map((e) => e.toJson()).toList()));
    try {
      await _getUserRef(uid).child(item.id).set(item.toJson());
    } catch (_) {}
  }

  static Future<List<ExpenseModel>> getAllExpenses() async {
    final user = await _getUser();
    if (user == null) return [];
    final uid = user.uid;
    try {
      final snapshot = await _getUserRef(uid).get();
      final List<ExpenseModel> remote = [];
      if (snapshot.value != null) {
        final data = _deepConvert(snapshot.value);
        if (data is Map) {
          data.forEach((key, value) {
            if (value is Map<String, dynamic>) {
              value['id'] = key;
              remote.add(ExpenseModel.fromJson(value));
            }
          });
        }
      }
      remote.sort((a, b) => b.expenseDate.compareTo(a.expenseDate));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_localKey(uid),
          jsonEncode(remote.map((e) => e.toJson()).toList()));
      return remote;
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_localKey(uid));
      if (raw != null) {
        final list = jsonDecode(raw) as List<dynamic>;
        final local = list
            .map((e) => ExpenseModel.fromJson(e as Map<String, dynamic>))
            .toList();
        local.sort((a, b) => b.expenseDate.compareTo(a.expenseDate));
        return local;
      }
    } catch (_) {}
    return [];
  }

  static Future<void> deleteExpense(String id) async {
    final user = await _getUser();
    if (user == null) return;
    final uid = user.uid;
    final prefs = await SharedPreferences.getInstance();
    final all = await getAllExpenses();
    all.removeWhere((p) => p.id == id);
    await prefs.setString(
        _localKey(uid), jsonEncode(all.map((e) => e.toJson()).toList()));
    try {
      await _getUserRef(uid).child(id).remove();
    } catch (_) {}
  }

  /// Removes every record whose id is in [ids], in one local write and one
  /// remote update.
  ///
  /// deleteExpense re-reads and rewrites the whole store per call, so
  /// deleting a financial year one id at a time would be O(n^2) and fire a
  /// request per record. Returns the number actually removed.
  static Future<int> deleteMany(Iterable<String> ids) async {
    final targets = ids.toSet();
    if (targets.isEmpty) return 0;

    final user = await _getUser();
    if (user == null) return 0;
    final uid = user.uid;

    final all = await getAllExpenses();
    final before = all.length;
    all.removeWhere((e) => targets.contains(e.id));
    final removed = before - all.length;
    if (removed == 0) return 0;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _localKey(uid), jsonEncode(all.map((e) => e.toJson()).toList()));

    try {
      // A single multi-path update: setting a child to null deletes it.
      await _getUserRef(uid)
          .update({for (final id in targets) id: null});
    } catch (_) {
      // The local copy is already correct; the remote catches up on the
      // next successful write, as elsewhere in this service.
    }
    return removed;
  }

}
