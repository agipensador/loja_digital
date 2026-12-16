import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/models/cadastro_na_loja.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:app_loja_digital/services/banco_do_cadastro.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Os produtos favoritados pela pessoa NESTA loja (L31):
/// `stores/{loja}/customers/{uid}/favorites`.
class FavoritesManager extends ChangeNotifier {
  FavoritesManager();

  String? _userId;
  final Set<String> _ids = {};

  /// Cada troca de conta ou de loja joga fora as respostas atrasadas.
  final ContaDaVez _conta = ContaDaVez();

  Set<String> get ids => Set.unmodifiable(_ids);
  bool get isLoggedIn => _userId != null;

  /// Chamado a cada aviso do UserManager; só recarrega se a conta mudou.
  FavoritesManager updateUser(UserManager userManager) {
    final uid = userManager.user?.id;
    if (!_conta.trocar(uid, Tenant.storeId)) return this;
    _userId = uid;
    _ids.clear();
    if (_userId != null) {
      _load(_conta.vez);
    } else {
      notifyListeners();
    }
    return this;
  }

  CollectionReference<Map<String, dynamic>> _ref() =>
      colecaoDoCliente(Tenant.storeId, _userId!, 'favorites');

  Future<void> _load(int vez) async {
    try {
      final snap = await _ref().get();
      // Trocou de conta enquanto lia: estes favoritos são da anterior.
      if (!_conta.valeAinda(vez)) return;
      _ids
        ..clear()
        ..addAll(snap.docs.map((d) => d.id));
      notifyListeners();
    } catch (e) {
      debugPrint('Erro ao carregar favoritos: $e');
    }
  }

  bool isFavorite(String productId) => _ids.contains(productId);

  Future<void> toggle(String productId) async {
    if (_userId == null) return;
    final ref = _ref().doc(productId);
    if (_ids.contains(productId)) {
      _ids.remove(productId);
      notifyListeners();
      await ref.delete();
    } else {
      _ids.add(productId);
      notifyListeners();
      await ref.set({'pid': productId, 'ts': FieldValue.serverTimestamp()});
    }
  }
}
