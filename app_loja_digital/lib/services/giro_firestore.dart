import 'dart:async';

import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/models/giro_do_estoque.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// Lê a história do estoque (L38) para os gráficos. Sempre do servidor: com
/// parte dos meses no cache, a conta do valor sairia errada sem avisar.
class GiroFirestore implements FonteDoGiro {
  static const _doServidor = GetOptions(source: Source.server);
  static const _limite = Duration(seconds: 20);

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
      throw FalhaDoGiro(switch (e.code) {
        'permission-denied' =>
          'Você não tem permissão para ver o giro do estoque.',
        'unavailable' || 'deadline-exceeded' =>
          'Sem conexão. Confira a internet e tente de novo.',
        _ => 'Não deu para carregar agora. Tente de novo.',
      });
    }
  }

  CollectionReference<Map<String, dynamic>> _produtos(String mes) =>
      Tenant.col('stockMonths').doc(mes).collection('produtos');

  @override
  Future<List<SomaDoMes>> meses(String desde) async {
    final s = await _ler(
      Tenant.col(
        'stockMonths',
      ).where(FieldPath.documentId, isGreaterThanOrEqualTo: desde),
    );
    return [for (final d in s.docs) SomaDoMes.doMapa(d.id, d.data())];
  }

  static PrimeiroMovimento? _primeiro(QuerySnapshot<Map<String, dynamic>> s) {
    if (s.docs.isEmpty) return null;
    final d = s.docs.first.data();
    final em = d['em'];
    final antes = d['antes'];
    if (em is! Timestamp) return null;
    return PrimeiroMovimento(
      em: em.toDate(),
      antes: antes is num ? antes.toInt() : 0,
    );
  }

  @override
  Future<PrimeiroMovimento?> primeiroDaLoja() async =>
      _primeiro(await _ler(Tenant.col('stockMoves').orderBy('em').limit(1)));

  @override
  Future<List<SomaDoProduto>> maisVendidos(
    String mes, {
    int limite = 10,
  }) async {
    final s = await _ler(
      _produtos(mes)
          .where('vendeu', isGreaterThan: 0)
          .orderBy('vendeu', descending: true)
          .limit(limite),
    );
    return [for (final d in s.docs) SomaDoProduto.doMapa(d.id, d.data())];
  }

  @override
  Future<List<SomaDoProduto>> produtosDoMes(String mes) async {
    final s = await _ler(_produtos(mes));
    return [for (final d in s.docs) SomaDoProduto.doMapa(d.id, d.data())];
  }

  /// `ordem` = produto, hora ISO e id, com "|" entre eles (L38): sem índice
  /// composto.
  Query<Map<String, dynamic>> _movimentos(String id, {String desde = ''}) =>
      Tenant.col('stockMoves')
          .where('ordem', isGreaterThanOrEqualTo: '$id|$desde')
          .where('ordem', isLessThan: '$id|\uf8ff')
          .orderBy('ordem');

  @override
  Future<int> vendidoDesde(String productId, DateTime desde) async {
    final s = await _ler(
      _movimentos(productId, desde: desde.toUtc().toIso8601String()),
    );
    var vendeu = 0;
    for (final d in s.docs) {
      final m = d.data();
      final delta = m['delta'];
      // "Desfazer" grava o mesmo motivo ao contrário: a soma volta a zero.
      if ((m['motivo'] == 'venda_balcao' || m['motivo'] == 'venda_site') &&
          delta is num) {
        vendeu -= delta.toInt();
      }
    }
    return vendeu;
  }

  @override
  Future<PrimeiroMovimento?> primeiroDoProduto(String productId) async =>
      _primeiro(await _ler(_movimentos(productId).limit(1)));
}
