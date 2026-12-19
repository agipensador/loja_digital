import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/models/clientes_da_loja.dart';
import 'package:app_loja_digital/models/order.dart';
import 'package:cloud_firestore/cloud_firestore.dart' hide Order;

/// `stores/{loja}/customers`, só pelo caminho da loja (a regra não tem
/// `collectionGroup` para clientes). Ordenar por um campo só não pede índice.
class ClientesFirestore implements FonteDeClientes {
  ClientesFirestore();

  CollectionReference<Map<String, dynamic>> get _col => Tenant.col('customers');

  @override
  Future<PaginaDeClientes> pagina({
    Object? cursor,
    int limite = clientesPorPagina,
  }) async {
    var q = _col.orderBy('lastSeenAt', descending: true).limit(limite);
    if (cursor is DocumentSnapshot) q = q.startAfterDocument(cursor);
    final snap = await _traduzir(q.get);
    final docs = snap.docs;
    return PaginaDeClientes([
      for (final d in docs) ClienteDaLoja.doMapa(d.id, d.data()),
    ], docs.length < limite ? null : docs.last);
  }

  @override
  Future<int> total() async {
    final r = await _traduzir(_col.count().get);
    return r.count ?? 0;
  }
}

/// Pedidos da pessoa nesta loja, o mais novo primeiro. [unidades] é o
/// `restrictedLocationIds` de quem olha (`null` = todas). Sem `orderBy` na
/// consulta (pediria índice composto): ordena aqui.
Future<List<Order>> pedidosDoCliente(
  String uid, {
  List<String>? unidades,
}) async {
  var q = Tenant.col('orders').where('user', isEqualTo: uid);
  // Funcionário preso a unidades: a regra (worksAt) exige este filtro, como
  // no OrdersManager; sem ele o Firestore recusa a consulta inteira.
  if (unidades != null) q = q.where('locationId', whereIn: unidades);
  final snap = await _traduzir(q.limit(100).get);
  final pedidos = [for (final d in snap.docs) Order.fromDocument(d)];
  pedidos.sort((a, b) {
    final da = a.date, db = b.date;
    if (da == null || db == null) return da == null ? 1 : -1;
    return db.compareTo(da);
  });
  return pedidos;
}

Future<T> _traduzir<T>(Future<T> Function() f) async {
  try {
    return await f();
  } on FirebaseException catch (e) {
    if (e.code == 'permission-denied') throw const SemPermissao();
    rethrow;
  }
}
