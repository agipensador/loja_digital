import 'dart:math';

import 'package:app_loja_digital/models/address.dart';
import 'package:app_loja_digital/models/cart_product.dart';
import 'package:app_loja_digital/models/delivery_option.dart';
import 'package:app_loja_digital/services/criacao_de_loja.dart'
    show regiaoDasFuncoes;
import 'package:cloud_functions/cloud_functions.dart';

// L24: o pedido nasce no servidor (`criarPedido`, L22). O app só manda o
// que o cliente escolheu e o total que ele viu; preço, estoque, frete,
// número e o Pix são do servidor.

/// O pedido que o servidor gravou: o número (id do documento em `orders`) e
/// o total em reais.
class PedidoCriado {
  const PedidoCriado({required this.orderId, required this.total});

  final String orderId;
  final num total;
}

/// Recusa da `criarPedido`. [motivo] é o `details.motivo` do servidor
/// (`total_mudou`, `sem_estoque`, `loja_nao_recebe`...) ou `sem_resposta`
/// quando a chamada não chegou ou não voltou.
class RecusaDoPedido implements Exception {
  const RecusaDoPedido(this.motivo, this.frase);

  final String motivo;

  /// A frase para a tela.
  final String frase;

  static const String semResposta = 'sem_resposta';

  bool get totalMudou => motivo == 'total_mudou';

  @override
  String toString() => 'RecusaDoPedido($motivo): $frase';
}

const String textoSemRespostaDoPedido =
    'O servidor não respondeu. Tente de novo: o mesmo pedido não é feito '
    'duas vezes.';
const String textoPedidoNaoFeito =
    'Não deu para fazer o pedido agora. Tente de novo.';

/// Quem cria o pedido (falso nos testes).
abstract class CriadorDePedido {
  Future<PedidoCriado> criar(Map<String, Object?> dados);
}

class CriadorDePedidoNoServidor implements CriadorDePedido {
  CriadorDePedidoNoServidor({FirebaseFunctions? functions})
    : _functions =
          functions ?? FirebaseFunctions.instanceFor(region: regiaoDasFuncoes);

  final FirebaseFunctions _functions;

  @override
  Future<PedidoCriado> criar(Map<String, Object?> dados) async {
    try {
      final r = await _functions
          .httpsCallable(
            'criarPedido',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 30)),
          )
          .call<Object?>(dados);
      final m = Map<String, dynamic>.from(r.data! as Map);
      return PedidoCriado(
        orderId: m['orderId'] as String,
        total: m['total'] as num,
      );
    } on FirebaseFunctionsException catch (e) {
      throw recusaDaFuncao(e.code, e.message, e.details);
    }
  }
}

/// Erro da `criarPedido` → recusa (público para teste). Toda recusa do
/// servidor traz `details.motivo` e a frase pronta (`erros_http.ts`); sem
/// motivo, a chamada não chegou ou não voltou (no web, sem rede, o SDK
/// devolve `internal` com a mensagem "internal").
RecusaDoPedido recusaDaFuncao(String codigo, String? frase, Object? detalhes) {
  final motivo = detalhes is Map ? detalhes['motivo'] : null;
  if (motivo is String && motivo.isNotEmpty) {
    if (motivo == 'total_mudou') {
      return const RecusaDoPedido('total_mudou', 'O valor mudou, confira.');
    }
    return RecusaDoPedido(
      motivo,
      frase != null && frase.isNotEmpty ? frase : textoPedidoNaoFeito,
    );
  }
  const semResposta = {
    'internal',
    'unavailable',
    'deadline-exceeded',
    'unknown',
  };
  return semResposta.contains(codigo)
      ? const RecusaDoPedido(
        RecusaDoPedido.semResposta,
        textoSemRespostaDoPedido,
      )
      : const RecusaDoPedido('desconhecido', textoPedidoNaoFeito);
}

/// O que vai para a `criarPedido` (função pura, testada). [itens] são os da
/// unidade deste pedido; [totalEmCentavos] é o que a tela mostrou.
Map<String, Object?> dadosDoPedido({
  required String storeId,
  required List<CartProduct> itens,
  required DeliveryOption entrega,
  required Address? endereco,
  required DateTime? diaPreferido,
  required int totalEmCentavos,
  required String chaveDaTentativa,
}) {
  final retirada = entrega.method == DeliveryMethods.pickup;
  return {
    'storeId': storeId,
    'itens': [
      for (final cp in itens)
        {
          'pid': cp.productId,
          'size': cp.size,
          'quantity': cp.quantity,
          'locationId': cp.locationId,
        },
    ],
    if (!retirada && endereco != null) 'endereco': endereco.toMap(),
    'entrega': {
      'method': entrega.method,
      if (entrega.zone != null) 'zoneId': entrega.zone!.id,
      // O dia preferido só existe na entrega da loja (por área).
      if (entrega.zone != null && diaPreferido != null)
        'preferredDate': diaPreferido.toUtc().toIso8601String(),
    },
    'totalEsperado': totalEmCentavos / 100,
    'chaveDaTentativa': chaveDaTentativa,
  };
}

/// A chave da tentativa de compra aberta na tela. Enquanto o que ela cobre
/// (carrinho, entrega e total) não muda, repetir usa a mesma chave e o
/// servidor devolve o mesmo pedido; mudou algo, ou o pedido saiu, chave nova.
class TentativaDeCompra {
  TentativaDeCompra({String Function()? sortear})
    : _sortear = sortear ?? novaChaveDaTentativa;

  final String Function() _sortear;
  String? _chave;
  String? _cobre;

  String chavePara(String cobre) {
    if (_chave == null || _cobre != cobre) {
      _chave = _sortear();
      _cobre = cobre;
    }
    return _chave!;
  }

  /// O pedido saiu: a próxima compra é outra tentativa.
  void concluir() {
    _chave = null;
    _cobre = null;
  }
}

/// Uma chave por tentativa de compra: a mesma chave devolve o mesmo pedido
/// (rede caiu, toque duplo). 24 letras e números.
String novaChaveDaTentativa([Random? sorteio]) {
  const letras =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  final r = sorteio ?? Random.secure();
  return List.generate(24, (_) => letras[r.nextInt(letras.length)]).join();
}
