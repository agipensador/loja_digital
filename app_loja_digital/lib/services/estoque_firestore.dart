import 'dart:async';

import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/models/mudanca_de_estoque.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// Um movimento da história do estoque (`stockMoves`, gravado pelo servidor
/// na L38).
class MovimentoDeEstoque {
  const MovimentoDeEstoque({
    required this.variante,
    required this.locationId,
    required this.delta,
    required this.depois,
    required this.motivo,
    required this.por,
    required this.em,
  });

  factory MovimentoDeEstoque.doMapa(Map<String, dynamic> d) {
    final em = d['em'];
    return MovimentoDeEstoque(
      variante: (d['variante'] ?? '') as String,
      locationId: (d['locationId'] ?? '') as String,
      delta: ((d['delta'] ?? 0) as num).toInt(),
      depois: ((d['depois'] ?? 0) as num).toInt(),
      motivo: (d['motivo'] ?? '') as String,
      por: (d['por'] ?? '') as String,
      em: em is Timestamp ? em.toDate() : null,
    );
  }

  final String variante;
  final String locationId;
  final int delta;
  final int depois;

  /// Código do motivo (`venda_balcao`...); ver [rotuloDoMotivo].
  final String motivo;

  /// uid de quem mudou.
  final String por;
  final DateTime? em;
}

/// O que o painel de estoque precisa do banco. A tela recebe por parâmetro,
/// para o teste usar um banco falso.
abstract class GravadorDeEstoque {
  /// Lê o estoque **do banco** numa transação, aplica a mudança e grava
  /// `sizes` e `mudanca` juntos. Lança [RecusaDoEstoque] com a frase.
  Future<MudancaFeita> mudar(
    String productId, {
    required String variante,
    required String locationId,
    required MotivoDeEstoque motivo,
    int? soma,
    int? fixar,
  });

  /// Os últimos [limite] movimentos do produto, do mais novo ao mais velho.
  Stream<List<MovimentoDeEstoque>> historico(String productId, {int limite});
}

class EstoqueFirestore implements GravadorDeEstoque {
  EstoqueFirestore([FirebaseFirestore? db])
    : _db = db ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  /// Sem resposta do servidor nesse tempo: não gravou (transação não roda
  /// sem rede).
  static const limite = Duration(seconds: 20);

  @override
  Future<MudancaFeita> mudar(
    String productId, {
    required String variante,
    required String locationId,
    required MotivoDeEstoque motivo,
    int? soma,
    int? fixar,
  }) async {
    final ref = Tenant.col('products').doc(productId);
    final Object resultado;
    try {
      // A recusa volta como valor, não como exceção: erro lançado dentro
      // da transação chega embrulhado de jeito diferente em cada plataforma.
      resultado = await _db
          .runTransaction<Object>((tx) async {
            final snap = await tx.get(ref);
            final dados = snap.data();
            if (!snap.exists || dados == null || dados['deleted'] == true) {
              return varianteApagada;
            }
            try {
              final (sizes, feita) = aplicarMudanca(
                dados['sizes'] as List<dynamic>?,
                variante: variante,
                locationId: locationId,
                motivo: motivo,
                soma: soma,
                fixar: fixar,
              );
              tx.update(ref, {
                'sizes': sizes,
                'mudanca': novaMudanca(motivo),
                'updatedAt': FieldValue.serverTimestamp(),
              });
              return feita;
            } on RecusaDoEstoque catch (r) {
              return r;
            }
          })
          .timeout(limite);
    } on TimeoutException {
      // O tempo esgotado não cancela a transação: ela ainda pode gravar
      // (revisão da L39). Não dá para dizer que não gravou.
      throw semResposta;
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable') throw semConexao;
      if (e.code == 'deadline-exceeded') throw semResposta;
      if (e.code == 'permission-denied') {
        throw const RecusaDoEstoque(
          'Você não tem permissão de mexer no estoque.',
        );
      }
      // Disputa que esgotou as tentativas (`aborted`) e o resto: a
      // transação não gravou.
      throw const RecusaDoEstoque(
        'Não deu para gravar agora. Nada mudou; tente de novo.',
      );
    }
    if (resultado is RecusaDoEstoque) throw resultado;
    return resultado as MudancaFeita;
  }

  @override
  Stream<List<MovimentoDeEstoque>> historico(
    String productId, {
    int limite = 30,
  }) {
    // `ordem` = "<produto>|<hora ISO>|<id>" (L38): um campo só, com o
    // índice automático, em vez de um índice composto (a esteira publica
    // só as regras, não os índices).
    return Tenant.col('stockMoves')
        .where('ordem', isGreaterThanOrEqualTo: '$productId|')
        .where('ordem', isLessThan: '$productId|\uf8ff')
        .orderBy('ordem', descending: true)
        .limit(limite)
        .snapshots()
        .map(
          (s) =>
              s.docs.map((d) => MovimentoDeEstoque.doMapa(d.data())).toList(),
        );
  }
}
