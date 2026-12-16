/// Uma conta, um cadastro por loja (L31; regras da L30).
///
/// A pessoa tem um login só. Em cada loja ela vira cliente tocando em
/// "Entrar": aí nasce `stores/{loja}/customers/{uid}`, e só então aquela loja
/// a vê. Abrir a loja já logado nunca cadastra sozinho.
///
/// Aqui fica a lógica, sem Firebase: a ordem das gravações, o que vai no
/// cadastro, as frases de erro e a exclusão em todas as lojas. Quem fala com
/// o Firestore é o [BancoDoCadastro] (`services/banco_do_cadastro.dart`).
library;

import 'dart:async';

import 'package:firebase_core/firebase_core.dart';

/// Textos da ficha `LOJA-armarinhos-da-ju.md` (agente não muda).
String perguntaDeEntrar(String loja, String nome) =>
    'Entrar na $loja como $nome?';

const String avisoDeEntrar =
    'A loja vai ver o seu nome, o seu e-mail e os pedidos que você fizer nela.';

const String botaoEntrar = 'Entrar';
const String botaoAgoraNao = 'Agora não';

/// Frases de quando o "Entrar" não dá certo.
const String falhaSemRede =
    'Sem conexão com a internet. Confira a rede e toque em "Entrar" de novo.';
const String falhaContaBloqueada =
    'Esta conta está bloqueada. Fale com a loja.';
const String falhaLojaNaoAceita =
    'A loja não está aceitando clientes agora. Tente de novo mais tarde.';

/// Como chamar a pessoa na pergunta: o nome, ou o e-mail se não há nome.
String nomeParaPergunta(String nome, String email) =>
    nome.trim().isNotEmpty ? nome.trim() : email.trim();

/// O cadastro `customers/{uid}` exatamente com os campos que a regra aceita.
///
/// [email] vai em minúsculas (a regra compara com o do login em minúsculas);
/// [emailVerificado] tem de ser o `email_verified` do token. [agora] é o
/// carimbo do servidor (`FieldValue.serverTimestamp()`) e entra em
/// `lastSeenAt` sempre e em `createdAt` só quando o cadastro é [novo].
Map<String, dynamic> dadosDoCadastro({
  required String nome,
  required String email,
  required bool emailVerificado,
  required Object agora,
  String? photoUrl,
  bool novo = false,
}) {
  return {
    'name': nome.trim(),
    'email': email.trim().toLowerCase(),
    'emailVerificado': emailVerificado,
    'photoUrl': photoUrl,
    if (novo) 'createdAt': agora,
    'lastSeenAt': agora,
  };
}

/// Por que alguém não pode entrar na equipe ([cadastro] é o
/// `customers/{uid}` achado pelo e-mail, ou `null`). `null` = pode.
String? recusaParaEquipe(Map<String, dynamic>? cadastro) {
  if (cadastro == null) {
    return 'Ninguém com este e-mail entrou nesta loja. A pessoa precisa abrir '
        'a loja e tocar em "Entrar" primeiro.';
  }
  if (cadastro['emailVerificado'] != true) {
    return 'Esta pessoa ainda não confirmou o e-mail. Peça para ela abrir o '
        'link que recebeu por e-mail e depois abrir a loja de novo.';
  }
  return null;
}

/// O que o "Entrar" deu.
enum ResultadoDeEntrar { entrou, semRede, bloqueada, lojaNaoAceita, erro }

/// Frase para a pessoa (vazia quando entrou).
String fraseDoResultado(ResultadoDeEntrar r) {
  switch (r) {
    case ResultadoDeEntrar.entrou:
      return '';
    case ResultadoDeEntrar.semRede:
      return falhaSemRede;
    case ResultadoDeEntrar.bloqueada:
      return falhaContaBloqueada;
    case ResultadoDeEntrar.lojaNaoAceita:
      return falhaLojaNaoAceita;
    case ResultadoDeEntrar.erro:
      return 'Não foi possível entrar na loja agora. Tente de novo.';
  }
}

/// Classifica uma falha do Firestore (ou o tempo esgotado) para a frase.
ResultadoDeEntrar resultadoDaFalha(Object e) {
  if (e is TimeoutException) return ResultadoDeEntrar.semRede;
  if (e is FirebaseException) {
    switch (e.code) {
      case 'unavailable':
      case 'deadline-exceeded':
        return ResultadoDeEntrar.semRede;
      case 'permission-denied':
        return ResultadoDeEntrar.lojaNaoAceita;
    }
  }
  return ResultadoDeEntrar.erro;
}

/// O que o [CadastroNaLoja] precisa do banco. A implementação de verdade
/// está em `services/banco_do_cadastro.dart`; os testes usam uma falsa.
abstract class BancoDoCadastro {
  /// `users/{uid}` lido do SERVIDOR (sem rede, falha), ou `null`.
  Future<Map<String, dynamic>?> lerPerfil(String uid);

  /// Garante `users/{uid}` e põe [loja] em `lojas` (arrayUnion). [perfil]
  /// entra junto (merge) — nome e e-mail, quando o perfil ainda não existe.
  Future<void> marcarLoja(
    String uid,
    String loja, {
    Map<String, dynamic> perfil = const {},
  });

  /// `stores/{loja}/customers/{uid}`, ou `null`.
  Future<Map<String, dynamic>?> lerCadastro(String loja, String uid);

  /// Cria ([novo]) ou atualiza o cadastro.
  Future<void> gravarCadastro(
    String loja,
    String uid,
    Map<String, dynamic> dados, {
    required bool novo,
  });

  /// Apaga carrinho, favoritos e o cadastro na [loja].
  Future<void> apagarCadastro(String loja, String uid);

  /// O carimbo de hora do servidor.
  Object get agora;
}

/// Quem está entrando.
class ContaQueEntra {
  const ContaQueEntra({
    required this.uid,
    required this.nome,
    required this.email,
    required this.emailVerificado,
    this.photoUrl,
  });

  final String uid;
  final String nome;
  final String email;

  /// O `email_verified` do token (não o do `User` em cache).
  final bool emailVerificado;
  final String? photoUrl;
}

class CadastroNaLoja {
  CadastroNaLoja(this.banco, {this.prazo = const Duration(seconds: 15)});

  final BancoDoCadastro banco;

  /// Sem rede, a gravação do Firestore na web fica esperando para sempre.
  final Duration prazo;

  Future<T> _aTempo<T>(Future<T> f) => f.timeout(prazo);

  /// O toque em "Entrar" (ou criar conta / entrar pela tela da loja).
  ///
  /// Ordem: 1) lê o perfil do servidor (sem rede para aqui; bloqueada para
  /// aqui); 2) põe a loja em `users/{uid}.lojas`, criando o perfil se faltar
  /// (a regra exige o perfil antes do cadastro); 3) cria ou atualiza o
  /// cadastro. Uma queda entre 2 e 3 deixa a loja na lista sem cadastro — a
  /// exclusão da conta passa por ela sem erro. O contrário (cadastro fora da
  /// lista) nunca acontece, e é o que a exclusão não acharia.
  Future<ResultadoDeEntrar> entrar(String loja, ContaQueEntra conta) async {
    try {
      final perfil = await _aTempo(banco.lerPerfil(conta.uid));
      if (perfil?['blocked'] == true) return ResultadoDeEntrar.bloqueada;
      await _aTempo(
        banco.marcarLoja(
          conta.uid,
          loja,
          perfil:
              perfil == null
                  ? {
                    'name': conta.nome.trim(),
                    'email': conta.email.trim().toLowerCase(),
                  }
                  : const {},
        ),
      );
      final existente = await _aTempo(banco.lerCadastro(loja, conta.uid));
      final novo = existente == null;
      await _aTempo(
        banco.gravarCadastro(
          loja,
          conta.uid,
          dadosDoCadastro(
            nome: conta.nome,
            email: conta.email,
            emailVerificado: conta.emailVerificado,
            photoUrl: conta.photoUrl,
            agora: banco.agora,
            novo: novo,
          ),
          novo: novo,
        ),
      );
      return ResultadoDeEntrar.entrou;
    } catch (e) {
      return resultadoDaFalha(e);
    }
  }

  /// Atualiza um cadastro que já existe (visita, e-mail confirmado). Nunca
  /// cria: abrir a loja já logado não cadastra ninguém.
  Future<void> atualizar(String loja, ContaQueEntra conta) async {
    await _aTempo(
      banco.gravarCadastro(
        loja,
        conta.uid,
        dadosDoCadastro(
          nome: conta.nome,
          email: conta.email,
          emailVerificado: conta.emailVerificado,
          photoUrl: conta.photoUrl,
          agora: banco.agora,
        ),
        novo: false,
      ),
    );
  }
}

/// As lojas de `users/{uid}.lojas` (lidas como vierem) mais a aberta, sem
/// repetir e sem vazio.
List<String> lojasParaApagar(Object? lojas, String? lojaAberta) {
  final out = <String>[];
  if (lojas is List) {
    for (final l in lojas) {
      if (l is String && l.isNotEmpty && !out.contains(l)) out.add(l);
    }
  }
  if (lojaAberta != null &&
      lojaAberta.isNotEmpty &&
      !out.contains(lojaAberta)) {
    out.add(lojaAberta);
  }
  return out;
}

/// Qual conta (e em qual loja) os dados na tela são. Cada troca muda a
/// [vez]; resposta de rede que chega com uma vez velha é jogada fora — é o
/// que impede o carrinho da conta anterior de aparecer depois da troca.
class ContaDaVez {
  String? _chave;
  int _vez = 0;

  int get vez => _vez;
  String? get chave => _chave;

  /// Troca para [uid] em [loja]. `true` se mudou (aí recarrega).
  bool trocar(String? uid, String loja) {
    final nova = uid == null ? null : '$uid@$loja';
    if (nova == _chave) return false;
    _chave = nova;
    _vez++;
    return true;
  }

  bool valeAinda(int vez) => vez == _vez;
}

// ---------------------------------------------------------------------------
// Decisões da tela (revisão da L31): `null` quer dizer "não deu para saber".
// ---------------------------------------------------------------------------

/// Carrinho e favoritos perguntam "Entrar" sempre que não se sabe ao certo
/// que a pessoa já é cliente (inclusive quando a leitura falhou: `null`).
bool precisaPerguntar(bool? clienteDaLoja) => clienteDaLoja != true;

/// O cartão do Perfil só aparece quando se SABE que a pessoa não entrou
/// (leitura que falhou não mostra), ela não adiou e não é da equipe.
bool mostraCartaoNoPerfil({
  required bool? clienteDaLoja,
  required bool agoraNao,
  required bool daEquipe,
}) => clienteDaLoja == false && !agoraNao && !daEquipe;

/// O login pela tela da loja cadastra só quando se SABE que a pessoa não é
/// da equipe nem superadmin e ainda não é cliente. Na dúvida (`null`, falha
/// de leitura), não cadastra: a pergunta aparece depois, no carrinho.
bool cadastraNoLogin({
  required bool? daEquipe,
  required bool? superadmin,
  required bool? clienteDaLoja,
}) => daEquipe == false && superadmin == false && clienteDaLoja != true;

// ---------------------------------------------------------------------------
// Exclusão da conta (revisão da L31).
// ---------------------------------------------------------------------------

const String falhaDonoNaoExclui =
    'Donos da loja não excluem a conta por aqui. Use '
    '"Encerrar loja" — a plataforma cuida do encerramento.';

/// Parte pode já ter sido apagada: a frase não promete que nada se perdeu.
const String falhaAoExcluir =
    'Não deu para excluir a conta agora. Confira a internet e tente de novo.';

/// O que a exclusão precisa fazer, na ordem em que [excluirConta] chama.
abstract class PassosDaExclusao {
  /// A conta está em `masters` de alguma loja? Falha de rede lança.
  Future<bool> donoDeAlgumaLoja();

  /// `users/{uid}.lojas`, como estiver gravado.
  Future<Object?> lerLojas();

  /// Cadastro, carrinho e favoritos na [loja].
  Future<void> apagarCadastro(String loja);

  /// Sai da equipe da loja aberta (se for funcionário).
  Future<void> sairDaEquipe();

  /// `users/{uid}` e as subcoleções.
  Future<void> apagarPerfil();

  /// A conta no Auth (por último).
  Future<void> apagarConta();
}

enum ResultadoDaExclusao { excluida, donoDeLoja, falhou }

/// Dono de qualquer loja não se exclui (a loja ficaria sem dono); se não deu
/// para conferir, não exclui. Depois: cadastros em todas as lojas, equipe,
/// perfil (que guarda a lista, para tentar de novo) e a conta. Um passo que
/// falha para tudo.
Future<ResultadoDaExclusao> excluirConta(
  PassosDaExclusao passos, {
  String? lojaAberta,
}) async {
  try {
    if (await passos.donoDeAlgumaLoja()) return ResultadoDaExclusao.donoDeLoja;
    final lojas = lojasParaApagar(await passos.lerLojas(), lojaAberta);
    for (final loja in lojas) {
      await passos.apagarCadastro(loja);
    }
    await passos.sairDaEquipe();
    await passos.apagarPerfil();
    await passos.apagarConta();
    return ResultadoDaExclusao.excluida;
  } catch (_) {
    return ResultadoDaExclusao.falhou;
  }
}

/// Quem entra na loja, a partir da conta logada. O nome do perfil vale mais
/// que o do login (Google); o e-mail do login, mais que o do perfil. A loja
/// não guarda a foto do provedor (decisão do Head na revisão da L32: a
/// Política não fala dela): `photoUrl` vai sempre nulo.
ContaQueEntra contaQueEntraDoLogin({
  required String uid,
  required String nomeDoPerfil,
  String? nomeDoLogin,
  String? emailDoLogin,
  required String emailDoPerfil,
  required bool emailVerificado,
}) => ContaQueEntra(
  uid: uid,
  nome: nomeDoPerfil.isNotEmpty ? nomeDoPerfil : (nomeDoLogin ?? ''),
  email: emailDoLogin ?? emailDoPerfil,
  emailVerificado: emailVerificado,
);
