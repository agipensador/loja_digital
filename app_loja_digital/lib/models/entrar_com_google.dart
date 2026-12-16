/// Entrar com Google no site (L32).
///
/// O primeiro login com Google cria a conta no Auth ANTES de a pessoa aceitar
/// os Termos. Por isso nada vai ao Firestore sem o aceite: sem perfil
/// `users/{uid}` com `acceptedTermsVersion`, a tela pergunta; quem recusa sai
/// (e a conta que acabou de nascer é apagada). A sessão que sobra sem aceite
/// (página recarregada no meio) é desfeita por [conferirSessao].
///
/// Aqui fica a lógica, sem Firebase. Quem fala com o Auth e com o Firestore
/// está em `services/autenticacao_google.dart`; os testes usam falsos.
library;

import 'dart:async';

import 'package:app_loja_digital/models/cadastro_na_loja.dart';
import 'package:app_loja_digital/models/user.dart' as app;

/// O `providerId` do Google e o da senha no Firebase.
const String provedorGoogle = 'google.com';
const String provedorSenha = 'password';

const String textoBotaoGoogle = 'Entrar com Google';

/// Frases do login com Google (o de e-mail e senha tem as dele).
const String googleJanelaBloqueada =
    'O navegador bloqueou a janela do Google. Permita janelas deste site e '
    'toque de novo em "Entrar com Google".';
const String googleOutroJeito =
    'Este e-mail já tem conta com outro jeito de entrar. Entre com o e-mail '
    'e a senha.';
const String googleDesligado =
    'Entrar com Google ainda não está ligado. Use o e-mail e a senha.';
const String googleDominio =
    'Entrar com Google não está liberado neste endereço. Use o e-mail e a '
    'senha.';
const String googleSemRede =
    'Sem conexão com a internet. Confira a rede e tente de novo.';
const String googleMuitasTentativas =
    'Muitas tentativas seguidas. Espere um pouco e tente de novo.';
const String googleOutraConta =
    'Escolha a mesma conta Google com que você entrou.';
const String googleErro =
    'Não deu para entrar com o Google agora. Tente de novo.';

/// O código do Firebase (sem o "auth/") → frase para a pessoa. `null` quando
/// a própria pessoa fechou a janela: aí a tela volta calada.
String? fraseDoGoogle(String codigo) {
  switch (codigo) {
    case 'popup-closed-by-user':
    case 'cancelled-popup-request':
    case 'user-cancelled':
      return null;
    case 'popup-blocked':
      return googleJanelaBloqueada;
    case 'account-exists-with-different-credential':
    case 'credential-already-in-use':
    case 'email-already-in-use':
      return googleOutroJeito;
    case 'user-disabled':
      return falhaContaBloqueada;
    case 'operation-not-allowed':
      return googleDesligado;
    case 'unauthorized-domain':
      return googleDominio;
    case 'network-request-failed':
    case 'timeout':
      return googleSemRede;
    case 'too-many-requests':
      return googleMuitasTentativas;
    case 'user-mismatch':
      return googleOutraConta;
    default:
      return googleErro;
  }
}

/// Recusa do Auth no login com Google ([codigo] sem o "auth/").
class FalhaDoGoogle implements Exception {
  const FalhaDoGoogle(this.codigo);

  final String codigo;

  @override
  String toString() => 'FalhaDoGoogle($codigo)';
}

/// Quem acabou de entrar pela janela do Google.
class ContaDoGoogle {
  const ContaDoGoogle({
    required this.uid,
    required this.nome,
    required this.email,
    required this.novaConta,
  });

  final String uid;
  final String nome;
  final String email;

  /// A conta nasceu neste login (`additionalUserInfo.isNewUser`).
  final bool novaConta;
}

/// O que o site precisa do Auth para o Google. A de verdade está em
/// `services/autenticacao_google.dart`.
abstract class AutenticacaoGoogle {
  /// Só no site (no app de celular não há janela).
  bool get disponivel;

  /// Abre a janela do Google (com a escolha de conta). Chame direto do
  /// toque, sem esperar nada antes, senão o navegador bloqueia. Lança
  /// [FalhaDoGoogle].
  Future<ContaDoGoogle> entrar();

  /// Pede o Google de novo para a conta logada (excluir a conta). Se a conta
  /// logada não é [uidEsperado], ou outra conta é escolhida, lança
  /// [FalhaDoGoogle] `user-mismatch` (no primeiro caso, sem abrir a janela).
  Future<void> reautenticar(String uidEsperado);

  /// O uid da conta logada no Auth agora.
  String? get uidAtual;

  /// Token novo: traz o `email_verified` que as regras comparam.
  Future<void> renovarToken();

  /// Apaga do Auth a conta logada, se ainda for [uid].
  Future<void> apagarConta(String uid);

  Future<void> sair();

  /// `providerId` de cada jeito de entrar da conta logada.
  List<String> get provedores;
}

/// `users/{uid}`: ler (do servidor) e gravar o aceite.
abstract class PerfilDaConta {
  /// Do servidor; sem rede, falha. `null` quando não existe.
  Future<Map<String, dynamic>?> ler(String uid);

  /// Grava (merge) [dados] em `users/{uid}`.
  Future<void> gravar(String uid, Map<String, dynamic> dados);

  /// O carimbo de hora do servidor.
  Object get agora;
}

/// O perfil traz o aceite dos Termos (de qualquer versão)?
bool temAceite(Map<String, dynamic>? perfil) {
  final v = perfil?['acceptedTermsVersion'];
  return v is String && v.isNotEmpty;
}

/// A conta entra só pelo Google (sem senha).
bool soComGoogle(List<String> provedores) =>
    provedores.contains(provedorGoogle) && !provedores.contains(provedorSenha);

/// Como excluir a conta pede a confirmação: com senha quando ela existe
/// (como sempre foi), com o Google quando é o único jeito de entrar.
enum JeitoDeConfirmar { senha, google }

JeitoDeConfirmar jeitoDeConfirmarExclusao(List<String> provedores) =>
    soComGoogle(provedores) ? JeitoDeConfirmar.google : JeitoDeConfirmar.senha;

/// O que gravar no aceite. Perfil que já existe só ganha o aceite (o nome
/// dele fica); perfil novo nasce com nome e e-mail, como no cadastro.
Map<String, dynamic> dadosDoAceite({
  required Map<String, dynamic>? perfil,
  required String nome,
  required String email,
  required Object agora,
}) {
  final semNome = ((perfil?['name'] ?? '') as String).trim().isEmpty;
  final nomeFinal = nome.trim().isNotEmpty ? nome.trim() : email.trim();
  return {
    if (perfil == null || semNome) 'name': nomeFinal,
    if (perfil == null) 'email': email.trim().toLowerCase(),
    'acceptedTermsVersion': app.User.currentTermsVersion,
    'acceptedTermsAt': agora,
  };
}

enum ResultadoDoGoogle {
  /// Entrou, com perfil e aceite gravados.
  entrou,

  /// A pessoa fechou a janela: nada muda, nada aparece.
  cancelado,

  /// Fechou ou recusou o aceite: saiu (e a conta nova foi apagada).
  recusouTermos,

  /// Deu errado; [DesfechoDoGoogle.frase] diz o quê. A sessão foi desfeita.
  falhou,
}

class DesfechoDoGoogle {
  const DesfechoDoGoogle(this.resultado, {this.conta, this.frase});

  final ResultadoDoGoogle resultado;
  final ContaDoGoogle? conta;
  final String? frase;
}

/// O toque em "Entrar com Google".
///
/// 1) Abre a janela (primeira coisa, sem esperar nada). 2) Lê o perfil do
/// servidor: sem rede, sai sem pedir aceite nem apagar nada. 3) Conta
/// bloqueada sai. 4) Sem aceite, [pedirAceite]; recusou, sai (e apaga a
/// conta que nasceu agora e não tem perfil). 5) Grava o aceite. 6) Renova o
/// token (o `email_verified` que as regras olham).
///
/// [aoAbrirConta] avisa assim que a janela devolve a conta (antes de ler o
/// perfil): é a hora de a tela esquecer uma conta anterior diferente.
Future<DesfechoDoGoogle> entrarComGoogle({
  required AutenticacaoGoogle auth,
  required PerfilDaConta perfil,
  required Future<bool> Function() pedirAceite,
  void Function(ContaDoGoogle conta)? aoAbrirConta,
  Duration prazo = const Duration(seconds: 15),
}) async {
  final ContaDoGoogle conta;
  try {
    conta = await auth.entrar();
    aoAbrirConta?.call(conta);
  } on FalhaDoGoogle catch (e) {
    final frase = fraseDoGoogle(e.codigo);
    return frase == null
        ? const DesfechoDoGoogle(ResultadoDoGoogle.cancelado)
        : DesfechoDoGoogle(ResultadoDoGoogle.falhou, frase: frase);
  } catch (_) {
    return const DesfechoDoGoogle(ResultadoDoGoogle.falhou, frase: googleErro);
  }

  Future<void> sair() async {
    try {
      await auth.sair();
    } catch (_) {}
  }

  Future<void> apagarSeNova(Map<String, dynamic>? lido) async {
    if (!conta.novaConta || lido != null) return;
    try {
      await auth.apagarConta(conta.uid);
    } catch (_) {
      // Fica a conta sem perfil no Auth; a sessão sai do mesmo jeito e o
      // próximo login pergunta de novo.
    }
  }

  final Map<String, dynamic>? lido;
  try {
    lido = await perfil.ler(conta.uid).timeout(prazo);
  } catch (_) {
    // Não deu para saber se tem perfil: não pergunta e não apaga.
    await sair();
    return const DesfechoDoGoogle(
      ResultadoDoGoogle.falhou,
      frase: googleSemRede,
    );
  }
  if (lido?['blocked'] == true) {
    await sair();
    return const DesfechoDoGoogle(
      ResultadoDoGoogle.falhou,
      frase: falhaContaBloqueada,
    );
  }

  if (!temAceite(lido)) {
    bool aceitou;
    try {
      aceitou = await pedirAceite();
    } catch (_) {
      aceitou = false;
    }
    if (!aceitou) {
      await apagarSeNova(lido);
      await sair();
      return DesfechoDoGoogle(ResultadoDoGoogle.recusouTermos, conta: conta);
    }
    try {
      await perfil
          .gravar(
            conta.uid,
            dadosDoAceite(
              perfil: lido,
              nome: conta.nome,
              email: conta.email,
              agora: perfil.agora,
            ),
          )
          .timeout(prazo);
    } catch (_) {
      await sair();
      return const DesfechoDoGoogle(
        ResultadoDoGoogle.falhou,
        frase: googleSemRede,
      );
    }
  }

  try {
    await auth.renovarToken().timeout(prazo);
  } catch (_) {
    // Sem o token novo a loja pendente não é assumida agora; o resto segue.
  }
  return DesfechoDoGoogle(ResultadoDoGoogle.entrou, conta: conta);
}

/// A sessão guardada no navegador pode entrar? (página recarregada no meio
/// do aceite deixa a conta Google logada sem perfil).
enum SituacaoDaSessao {
  /// Pode carregar como sempre.
  segue,

  /// Só Google e sem aceite: sai, sem gravar nada.
  sair,

  /// Não deu para ler o perfil: não carrega agora, mas não sai nem apaga.
  naoSei,
}

/// Contas com senha seguem como sempre (o app não pede aceite novo a elas).
Future<SituacaoDaSessao> conferirSessao({
  required String uid,
  required List<String> provedores,
  required PerfilDaConta perfil,
  Duration prazo = const Duration(seconds: 15),
}) async {
  if (!soComGoogle(provedores)) return SituacaoDaSessao.segue;
  try {
    final lido = await perfil.ler(uid).timeout(prazo);
    return temAceite(lido) ? SituacaoDaSessao.segue : SituacaoDaSessao.sair;
  } catch (_) {
    return SituacaoDaSessao.naoSei;
  }
}

/// Excluir a conta de quem só tem Google: pede o Google de novo e, só então,
/// [excluirConta] (mesma ordem e mesmas travas). A janela fechada pela
/// pessoa volta [cancelada] sem apagar nada.
enum ResultadoDaExclusaoComGoogle { excluida, cancelada, donoDeLoja, falhou }

class DesfechoDaExclusao {
  const DesfechoDaExclusao(this.resultado, {this.frase});

  final ResultadoDaExclusaoComGoogle resultado;
  final String? frase;
}

///
/// [uidEsperado] é a conta que a exclusão vai apagar (a da tela). Se o Auth
/// estiver em outra, para antes de abrir a janela, com a frase de outra
/// conta.
Future<DesfechoDaExclusao> excluirComGoogle({
  required AutenticacaoGoogle auth,
  required PassosDaExclusao passos,
  required String uidEsperado,
  String? lojaAberta,
}) async {
  if (auth.uidAtual != uidEsperado) {
    return const DesfechoDaExclusao(
      ResultadoDaExclusaoComGoogle.falhou,
      frase: googleOutraConta,
    );
  }
  try {
    await auth.reautenticar(uidEsperado);
  } on FalhaDoGoogle catch (e) {
    final frase = fraseDoGoogle(e.codigo);
    return frase == null
        ? const DesfechoDaExclusao(ResultadoDaExclusaoComGoogle.cancelada)
        : DesfechoDaExclusao(ResultadoDaExclusaoComGoogle.falhou, frase: frase);
  } catch (_) {
    return const DesfechoDaExclusao(
      ResultadoDaExclusaoComGoogle.falhou,
      frase: googleErro,
    );
  }
  final r = await excluirConta(passos, lojaAberta: lojaAberta);
  switch (r) {
    case ResultadoDaExclusao.excluida:
      return const DesfechoDaExclusao(ResultadoDaExclusaoComGoogle.excluida);
    case ResultadoDaExclusao.donoDeLoja:
      return const DesfechoDaExclusao(
        ResultadoDaExclusaoComGoogle.donoDeLoja,
        frase: falhaDonoNaoExclui,
      );
    case ResultadoDaExclusao.falhou:
      return const DesfechoDaExclusao(
        ResultadoDaExclusaoComGoogle.falhou,
        frase: falhaAoExcluir,
      );
  }
}

/// A loja nasceu sem dono, esperando o e-mail [pendente]: a conta assume se
/// o e-mail é o mesmo e está confirmado (a regra confere o
/// `email_verified` do token; por isso o token é renovado ao entrar).
bool assumeALojaPendente({
  required String pendente,
  required List<dynamic> donos,
  required String? email,
  required bool emailVerificado,
}) =>
    pendente.isNotEmpty &&
    donos.isEmpty &&
    pendente == (email ?? '').toLowerCase() &&
    emailVerificado;

// ---------------------------------------------------------------------------
// Decisões do UserManager (revisão da L32), puras para testar.
// ---------------------------------------------------------------------------

/// O login devolveu outra conta: a anterior sai da tela na hora (carrinho,
/// cadastro e nome dela não podem ficar com o Auth na conta nova).
bool esqueceContaAnterior({required String? anterior, required String nova}) =>
    anterior != null && anterior != nova;

/// No fim do login, a tela (perfil e sessão) é da conta que está no Auth?
/// Se não for, o login falha e nada fica pela metade.
bool contaDaTelaConfere({
  required String? uidDoAuth,
  required String? uidDaSessao,
  required String? uidDoPerfil,
}) => uidDoAuth != null && uidDaSessao == uidDoAuth && uidDoPerfil == uidDoAuth;

/// A sessão restaurada só é desfeita se nenhum login começou enquanto ela
/// era conferida (o login com Google em andamento tem o mesmo uid e ainda
/// não gravou o aceite).
bool restauracaoPodeSair({
  required int vezNoInicio,
  required int vezAgora,
  required bool loginEmAndamento,
}) => vezNoInicio == vezAgora && !loginEmAndamento;

/// O login entrou no Auth, mas a tela não ficou com a conta (perfil não
/// lido, conta trocada no meio).
const String falhaAoCarregarConta =
    'Não deu para carregar a sua conta agora. Confira a internet e tente de '
    'novo.';
