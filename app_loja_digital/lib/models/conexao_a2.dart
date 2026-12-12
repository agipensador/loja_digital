import 'package:app_loja_digital/services/criacao_de_loja.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

/// Situação da loja no A2 (L11), em `stores/{id}.a2Connection`. Só as
/// funções gravam ali (regra); o app só lê.
enum EstadoA2 { semConexao, pedido, conectada, desconectada }

class ConexaoA2 {
  const ConexaoA2({this.estado = EstadoA2.semConexao, this.em});

  factory ConexaoA2.fromMap(Object? dados) {
    if (dados is! Map) return const ConexaoA2();
    final em = dados['em'];
    return ConexaoA2(
      estado: switch (dados['estado']) {
        'pedido' => EstadoA2.pedido,
        'conectada' => EstadoA2.conectada,
        'desconectada' => EstadoA2.desconectada,
        _ => EstadoA2.semConexao,
      },
      em: em is Timestamp ? em.toDate() : null,
    );
  }

  final EstadoA2 estado;

  /// Quando a situação mudou pela última vez.
  final DateTime? em;

  bool get conectada => estado == EstadoA2.conectada;

  /// O lojista pode pedir (nunca pediu, ou desconectou).
  bool get podePedir =>
      estado == EstadoA2.semConexao || estado == EstadoA2.desconectada;

  /// Para o painel-mestre.
  String get rotulo => switch (estado) {
    EstadoA2.semConexao => '—',
    EstadoA2.pedido => 'Pedido',
    EstadoA2.conectada => 'Conectada',
    EstadoA2.desconectada => 'Desconectada',
  };
}

/// Erro de uma das funções, com a frase que o servidor mandou (já em
/// português, sem segredo nenhum).
class FalhaNaConexaoA2 implements Exception {
  const FalhaNaConexaoA2(this.frase);
  final String frase;
  @override
  String toString() => frase;
}

/// As três funções da conexão (`functions/src/a2/conexao.ts`). A chave do A2
/// só vai; nunca volta.
abstract class ServicoConexaoA2 {
  Future<EstadoA2> pedir(String storeId);
  Future<EstadoA2> guardarChave(
    String storeId, {
    required String chave,
    String storeKey = '',
  });

  /// Devolve quantas ofertas saíram do A2.
  Future<int> desconectar(String storeId);
}

class FirebaseConexaoA2 implements ServicoConexaoA2 {
  FirebaseConexaoA2({FirebaseFunctions? functions})
    : _functions =
          functions ?? FirebaseFunctions.instanceFor(region: regiaoDasFuncoes);

  final FirebaseFunctions _functions;

  static const frasePadrao =
      'Não foi possível agora. Confira a internet e tente de novo.';

  Future<Map<String, dynamic>> _chamar(
    String nome,
    Map<String, Object> dados,
  ) async {
    try {
      final r = await _functions.httpsCallable(nome).call<Object?>(dados);
      return Map<String, dynamic>.from(r.data! as Map);
    } on FirebaseFunctionsException catch (e) {
      // `internal` e `unavailable` trazem texto técnico: frase própria.
      final doServidor =
          const {
                'invalid-argument',
                'not-found',
                'failed-precondition',
                'permission-denied',
                'unauthenticated',
              }.contains(e.code)
              ? e.message
              : null;
      throw FalhaNaConexaoA2(doServidor ?? frasePadrao);
    }
  }

  static EstadoA2 _estado(Object? e) => ConexaoA2.fromMap({'estado': e}).estado;

  @override
  Future<EstadoA2> pedir(String storeId) async => _estado(
    (await _chamar('pedirConexaoA2', {'storeId': storeId}))['estado'],
  );

  @override
  Future<EstadoA2> guardarChave(
    String storeId, {
    required String chave,
    String storeKey = '',
  }) async => _estado(
    (await _chamar('guardarChaveA2', {
      'storeId': storeId,
      'chave': chave,
      if (storeKey.trim().isNotEmpty) 'storeKey': storeKey.trim(),
    }))['estado'],
  );

  @override
  Future<int> desconectar(String storeId) async =>
      ((await _chamar('desconectarA2', {'storeId': storeId}))['retiradas']
                  as num? ??
              0)
          .toInt();
}
