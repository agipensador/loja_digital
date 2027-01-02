import 'dart:async';

import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/models/giro_do_estoque.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// Lê a história do estoque (L38) para os gráficos. Sempre do servidor: com
/// parte dos meses no cache, a conta do valor sairia errada sem avisar.
class GiroFirestore implements FonteDoGiro {
  static const _doServidor = GetOptions(source: Source.server);
  static const _limite = Duration(seconds: 20);

  static String fraseDoErro(String codigo) => switch (codigo) {
    'permission-denied' => 'Você não tem permissão para ver o giro do estoque.',
    'unavailable' ||
    'deadline-exceeded' => 'Sem conexão. Confira a internet e tente de novo.',
    _ => 'Não deu para carregar agora. Tente de novo.',
  };

  Future<QuerySnapshot<Map<String, dynamic>>> _ler(
    Query<Map<String, dynamic>> q,
  ) async {
    try {
      return await q.get(_doServidor).timeout(_limite);
    } on TimeoutException {
      throw const FalhaDoGiro(
        'O servidor não respondeu. Confira a internet e tente de novo.',
      );
    } on FirebaseException catch (e) {
      throw FalhaDoGiro(fraseDoErro(e.code));
    }
  }

  @override
  Future<List<SomaDoMes>> meses(String desde) async {
    final s = await _ler(
      Tenant.col(
        'stockMonths',
      ).where(FieldPath.documentId, isGreaterThanOrEqualTo: desde),
    );
    return [for (final d in s.docs) SomaDoMes.doMapa(d.id, d.data())];
  }

  @override
  Future<DateTime?> primeiroMovimento() async {
    final s = await _ler(Tenant.col('stockMoves').orderBy('em').limit(1));
    final em = s.docs.isEmpty ? null : s.docs.first.data()['em'];
    return em is Timestamp ? em.toDate() : null;
  }

  @override
  Future<List<SomaDoProduto>> maisVendidos(
    String mes, {
    int limite = 10,
  }) async {
    final s = await _ler(
      Tenant.col('stockMonths')
          .doc(mes)
          .collection('produtos')
          .where('vendeu', isGreaterThan: 0)
          .orderBy('vendeu', descending: true)
          .limit(limite),
    );
    return [for (final d in s.docs) SomaDoProduto.doMapa(d.id, d.data())];
  }

  /// Um campo só (`em`): não precisa de índice composto.
  @override
  Future<List<MovimentoDoGiro>> movimentosDesde(DateTime desde) async {
    final s = await _ler(
      Tenant.col(
        'stockMoves',
      ).where('em', isGreaterThanOrEqualTo: Timestamp.fromDate(desde)),
    );
    return [for (final d in s.docs) MovimentoDoGiro.doMapa(d.data())];
  }

  /// Não usa o catálogo já carregado: ele só pede o que é mais novo que o
  /// cache e pode ficar sem a venda feita em outro aparelho (revisão da L40).
  @override
  Future<List<Product>> produtos() async {
    final s = await _ler(Tenant.col('products'));
    return [
      for (final d in s.docs)
        if (d.data()['deleted'] != true) Product.fromDocument(d),
    ];
  }
}
