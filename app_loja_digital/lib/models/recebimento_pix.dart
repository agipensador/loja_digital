import 'dart:async';

import 'package:app_loja_digital/services/criacao_de_loja.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

// L23 (ficha `LOJA-pix-direto.md`, fatia 4): o Pix em que a loja recebe.
// O documento `stores/{id}/recebimento/pix` só é lido pelo dono/sócio e pelo
// painel-mestre; só as funções da L20 gravam (`guardarPixDaLoja`,
// `liberarRecebimento`).

const String textoAvisoChavePublica =
    'A chave aparece para quem compra. Prefira a chave aleatória ou a do CNPJ.';
const String textoAvisoTrocarChave =
    'Trocar a chave suspende as vendas até nova liberação.';
const String textoAguardandoLiberacao = 'Aguardando liberação da InfoRizz';
const String textoSemChave = 'A loja ainda não informou a chave Pix.';
const String textoSuspenso = 'Recebimento suspenso pela InfoRizz';
const String textoPixMudou =
    'A loja trocou o Pix com esta janela aberta. Confira de novo.';
const String textoSoDonoVePix = 'Só o dono ou um sócio da loja vê o Pix.';

/// "DD/MM" na hora local.
String diaMes(DateTime d) {
  String dois(int n) => n.toString().padLeft(2, '0');
  final l = d.toLocal();
  return '${dois(l.day)}/${dois(l.month)}';
}

String textoLiberadoEm(DateTime d) => 'Liberado em ${diaMes(d)}';

/// Tipos aceitos pela função (`functions/src/recebimento/pix.ts`).
const Map<String, String> tiposDeChave = <String, String>{
  'aleatoria': 'Chave aleatória',
  'cnpj': 'CNPJ',
  'cpf': 'CPF',
  'email': 'E-mail',
  'celular': 'Celular',
};

enum SituacaoDoPix { semChave, aguardando, liberado, suspenso }

class PixDaLojaGuardado {
  const PixDaLojaGuardado({
    required this.tipo,
    required this.chave,
    required this.recebedor,
    required this.cidade,
    required this.whatsapp,
    this.liberado = false,
    this.liberadoPor,
    this.liberadoEm,
  });

  /// `null` quando não há chave (como a função lê).
  static PixDaLojaGuardado? deMapa(Object? dados) {
    if (dados is! Map) return null;
    final chave = dados['chave'];
    if (chave is! String || chave.isEmpty) return null;
    String s(Object? v) => v is String ? v : '';
    final em = dados['liberadoEm'];
    final por = dados['liberadoPor'];
    return PixDaLojaGuardado(
      tipo: s(dados['tipo']),
      chave: chave,
      recebedor: s(dados['recebedor']),
      cidade: s(dados['cidade']),
      whatsapp: s(dados['whatsapp']),
      liberado: dados['liberado'] == true,
      liberadoPor: por is String ? por : null,
      liberadoEm: em is Timestamp ? em.toDate() : null,
    );
  }

  final String tipo;
  final String chave;
  final String recebedor;
  final String cidade;
  final String whatsapp;
  final bool liberado;
  final String? liberadoPor;
  final DateTime? liberadoEm;

  /// Desligado pelo painel depois de olhado (tem quem decidiu) é
  /// "suspenso"; chave nova sem ninguém ter olhado é "aguardando".
  SituacaoDoPix get situacao {
    if (liberado) return SituacaoDoPix.liberado;
    return liberadoPor == null
        ? SituacaoDoPix.aguardando
        : SituacaoDoPix.suspenso;
  }

  /// O mesmo Pix para a liberação: tipo, chave e recebedor (como a função).
  bool mesmoPix(PixDaLojaGuardado outro) =>
      tipo == outro.tipo &&
      chave == outro.chave &&
      recebedor == outro.recebedor;

  String get tipoLegivel => tiposDeChave[tipo] ?? tipo;
}

/// Situação de uma loja (sem documento = sem chave).
SituacaoDoPix situacaoDe(PixDaLojaGuardado? pix) =>
    pix?.situacao ?? SituacaoDoPix.semChave;

/// Rótulo da coluna "Pix" do painel-mestre.
String rotuloNoPainel(SituacaoDoPix s) => switch (s) {
  SituacaoDoPix.semChave => 'sem chave',
  SituacaoDoPix.aguardando => 'aguardando',
  SituacaoDoPix.liberado => 'liberado',
  SituacaoDoPix.suspenso => 'suspenso',
};

/// A frase da situação para o lojista.
String fraseDaSituacao(PixDaLojaGuardado? pix) {
  switch (situacaoDe(pix)) {
    case SituacaoDoPix.semChave:
      return textoSemChave;
    case SituacaoDoPix.aguardando:
      return textoAguardandoLiberacao;
    case SituacaoDoPix.suspenso:
      return textoSuspenso;
    case SituacaoDoPix.liberado:
      final em = pix!.liberadoEm;
      return em == null ? 'Liberado' : textoLiberadoEm(em);
  }
}

typedef LerPixDaLoja = Stream<PixDaLojaGuardado?> Function(String storeId);

Stream<PixDaLojaGuardado?> lerPixDoBanco(String storeId) =>
    FirebaseFirestore.instance
        .collection('stores')
        .doc(storeId)
        .collection('recebimento')
        .doc('pix')
        .snapshots(includeMetadataChanges: true)
        .map(
          (d) => LeituraDoPix(
            PixDaLojaGuardado.deMapa(d.data()),
            doCache: d.metadata.isFromCache,
          ),
        )
        .soDoServidor();

/// Uma leitura do documento, dizendo se veio do cache do aparelho.
class LeituraDoPix {
  const LeituraDoPix(this.pix, {required this.doCache});
  final PixDaLojaGuardado? pix;
  final bool doCache;
}

/// Não chegou resposta do servidor a tempo.
class PixSemRede implements Exception {
  const PixSemRede();
}

extension SoDoServidor on Stream<LeituraDoPix> {
  /// Só o que o servidor confirmou. O cache pode ter a chave antiga (liberar
  /// ou regravar a chave errada) ou nada (parecer "sem chave" com a loja
  /// liberada). Sem resposta em [limite], avisa com [PixSemRede] e segue
  /// ouvindo: quando a rede volta, a tela se acerta sozinha.
  Stream<PixDaLojaGuardado?> soDoServidor({
    Duration limite = const Duration(seconds: 12),
  }) {
    late final StreamController<PixDaLojaGuardado?> saida;
    StreamSubscription<LeituraDoPix>? entrada;
    Timer? espera;
    saida = StreamController<PixDaLojaGuardado?>(
      onListen: () {
        espera = Timer(limite, () => saida.addError(const PixSemRede()));
        entrada = listen(
          (l) {
            if (l.doCache) return;
            espera?.cancel();
            saida.add(l.pix);
          },
          onError: (Object e, StackTrace s) {
            espera?.cancel();
            saida.addError(e, s);
          },
          onDone: () {
            espera?.cancel();
            saida.close();
          },
        );
      },
      onCancel: () {
        espera?.cancel();
        return entrada?.cancel();
      },
    );
    return saida.stream;
  }
}

/// Erro ao ler o Pix: só a recusa da regra diz "só o dono".
String fraseDoErroDeLeitura(Object? e) =>
    e is FirebaseException && e.code == 'permission-denied'
        ? textoSoDonoVePix
        : FirebaseRecebimento.frasePadrao;

/// O que vai para `liberarRecebimento`: ao liberar, o Pix que foi conferido.
Map<String, Object> pedidoDeLiberacao(
  String storeId, {
  required bool liberar,
  PixDaLojaGuardado? conferido,
}) => <String, Object>{
  'storeId': storeId,
  'liberar': liberar,
  if (conferido != null)
    'conferido': <String, Object>{
      'tipo': conferido.tipo,
      'chave': conferido.chave,
      'recebedor': conferido.recebedor,
    },
};

/// Recusa de uma das funções, já com a frase da tela.
class FalhaNoRecebimento implements Exception {
  const FalhaNoRecebimento(this.frase);
  final String frase;
  @override
  String toString() => frase;
}

abstract class ServicoRecebimento {
  /// Guarda o Pix (dono ou sócio). Devolve se a loja segue liberada.
  Future<bool> guardar(
    String storeId, {
    required String tipo,
    required String chave,
    required String recebedor,
    required String cidade,
    required String whatsapp,
  });

  /// Liga ou desliga o recebimento (só o painel-mestre). Para ligar, vai o
  /// Pix [conferido]: o servidor recusa se a loja trocou nesse meio-tempo.
  Future<bool> liberar(
    String storeId, {
    required bool liberar,
    PixDaLojaGuardado? conferido,
  });
}

class FirebaseRecebimento implements ServicoRecebimento {
  FirebaseRecebimento({FirebaseFunctions? functions})
    : _functions =
          functions ?? FirebaseFunctions.instanceFor(region: regiaoDasFuncoes);

  final FirebaseFunctions _functions;

  static const frasePadrao =
      'Não foi possível agora. Confira a internet e tente de novo.';

  Future<bool> _chamar(String nome, Map<String, Object> dados) async {
    try {
      final r = await _functions
          .httpsCallable(nome)
          .call<Object?>(dados)
          .timeout(const Duration(seconds: 30));
      final m = r.data;
      return m is Map && m['liberado'] == true;
    } on FirebaseFunctionsException catch (e) {
      throw FalhaNoRecebimento(fraseDaRecusa(e.code, e.message));
    } on FalhaNoRecebimento {
      rethrow;
    } catch (_) {
      throw const FalhaNoRecebimento(frasePadrao);
    }
  }

  @override
  Future<bool> guardar(
    String storeId, {
    required String tipo,
    required String chave,
    required String recebedor,
    required String cidade,
    required String whatsapp,
  }) => _chamar('guardarPixDaLoja', {
    'storeId': storeId,
    'tipo': tipo,
    'chave': chave.trim(),
    'recebedor': recebedor.trim(),
    'cidade': cidade.trim(),
    'whatsapp': whatsapp.trim(),
  });

  @override
  Future<bool> liberar(
    String storeId, {
    required bool liberar,
    PixDaLojaGuardado? conferido,
  }) => _chamar(
    'liberarRecebimento',
    pedidoDeLiberacao(storeId, liberar: liberar, conferido: conferido),
  );
}

/// A frase do servidor nos códigos que trazem frase da tela; nos outros
/// (`internal`, `unavailable`, ...), a frase padrão.
String fraseDaRecusa(String code, String? mensagem) {
  const comFrase = {
    'invalid-argument',
    'not-found',
    'failed-precondition',
    'permission-denied',
    'unauthenticated',
  };
  if (comFrase.contains(code) && mensagem != null && mensagem.isNotEmpty) {
    return mensagem;
  }
  return FirebaseRecebimento.frasePadrao;
}
