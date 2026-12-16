import 'package:app_loja_digital/models/entrar_com_google.dart' as g;
import 'package:app_loja_digital/models/user.dart' as app;
import 'package:app_loja_digital/services/autenticacao_google.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter/foundation.dart';

/// A conta de quem está criando a loja.
@immutable
class ContaDoLojista {
  const ContaDoLojista({required this.email, required this.emailConfirmado});

  final String email;
  final bool emailConfirmado;
}

/// O que a `criarLoja` do servidor devolve.
@immutable
class LojaCriada {
  const LojaCriada({required this.slug, required this.nome});

  final String slug;
  final String nome;
}

/// Por que não deu certo. A tela escolhe o texto; [FalhaNaCriacao.fraseDoServidor]
/// vem pronta quando quem recusou foi a `criarLoja`.
enum MotivoDaFalha {
  semInternet,
  emailEmUso,
  senhaFraca,
  emailInvalido,
  loginInvalido,
  muitasTentativas,

  /// A `criarLoja` recusou: a frase dela vai para a tela.
  servidor,

  /// O login com Google não deu: a frase pronta vem em
  /// [FalhaNaCriacao.fraseDoGoogle] (L32).
  google,
  desconhecido,
}

class FalhaNaCriacao implements Exception {
  const FalhaNaCriacao(
    this.motivo, {
    this.fraseDoServidor,
    this.motivoDoServidor,
    this.slugDaMinhaLoja,
    this.fraseDoGoogle,
  });

  final MotivoDaFalha motivo;

  /// Frase em português da `criarLoja` (`regras.ts`, `ERROS`).
  final String? fraseDoServidor;

  /// `slug_ocupado`, `email_nao_confirmado`... (`regras.ts`, `MotivoErro`).
  final String? motivoDoServidor;

  /// `ja_tem_loja`: o endereço da loja que esta conta já criou (a tela
  /// oferece abrir).
  final String? slugDaMinhaLoja;

  /// Frase do login com Google (`fraseDoGoogle`).
  final String? fraseDoGoogle;

  /// A recusa é sobre o endereço (a tela mostra debaixo do campo).
  bool get doEndereco => motivoDoServidor?.startsWith('slug_') ?? false;

  @override
  String toString() =>
      'FalhaNaCriacao($motivo, ${motivoDoServidor ?? ''}, ${fraseDoServidor ?? ''})';
}

/// Tudo que a tela "Criar minha loja" precisa do Firebase. Funciona na raiz
/// do site único (sem os gerentes da loja) e dentro de uma loja.
abstract class CriacaoDeLoja {
  /// A sessão guardada no aparelho (no site, espera o Firebase restaurar).
  Future<ContaDoLojista?> contaAtual();

  /// Cria a conta, o perfil (com o aceite dos termos) e manda o link de
  /// confirmação do e-mail.
  Future<ContaDoLojista> criarConta({
    required String nome,
    required String email,
    required String senha,
  });

  Future<ContaDoLojista> entrar({required String email, required String senha});

  /// Mostra "Entrar com Google" (só no site). L32.
  bool get googleDisponivel;

  /// Abre a janela do Google na hora (chame direto do toque). Sem perfil com
  /// o aceite, [pedirAceite] pergunta antes de gravar qualquer coisa.
  /// `null`: a pessoa fechou a janela ou não aceitou (e saiu). Recusa vira
  /// [FalhaNaCriacao] com [MotivoDaFalha.google].
  Future<ContaDoLojista?> entrarComGoogle({
    required Future<bool> Function() pedirAceite,
  });

  Future<void> reenviarConfirmacao();

  /// Relê a conta no servidor (o "confirmado" fica guardado no aparelho) e,
  /// se confirmou, renova o token: a `criarLoja` lê o e-mail confirmado dele.
  Future<ContaDoLojista?> conferirConfirmacao();

  Future<void> sair();

  Future<LojaCriada> criarLoja({required String nome, required String slug});
}

/// Região das funções da Loja (`functions/src/index.ts`).
const String regiaoDasFuncoes = 'southamerica-east1';

class FirebaseCriacaoDeLoja implements CriacaoDeLoja {
  FirebaseCriacaoDeLoja({
    fb.FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  }) : _auth = auth ?? fb.FirebaseAuth.instance,
       _firestore = firestore ?? FirebaseFirestore.instance,
       _functions =
           functions ??
           FirebaseFunctions.instanceFor(region: regiaoDasFuncoes) {
    _google = AutenticacaoGoogleFirebase(auth: _auth);
    _perfil = PerfilDaContaFirestore(firestore: _firestore);
  }

  final fb.FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;
  late final g.AutenticacaoGoogle _google;
  late final g.PerfilDaConta _perfil;

  /// Cada login muda a vez; [contaAtual] só desfaz a sessão se nenhum login
  /// começou enquanto conferia (revisão da L32).
  int _vezDoLogin = 0;
  int _loginsEmAndamento = 0;

  ContaDoLojista? _conta(fb.User? u) =>
      u == null
          ? null
          : ContaDoLojista(
            email: u.email ?? '',
            emailConfirmado: u.emailVerified,
          );

  @override
  Future<ContaDoLojista?> contaAtual() async {
    final vez = _vezDoLogin;
    final u = await _auth.authStateChanges().first;
    if (u == null) return null;
    // L32: conta só Google sem o aceite (página recarregada no meio dele)
    // não cria loja: sai. Sem dar para ler o perfil, pede a conta de novo
    // sem sair nem apagar nada.
    final situacao = await g.conferirSessao(
      uid: u.uid,
      provedores: provedoresDe(u),
      perfil: _perfil,
    );
    if (situacao == g.SituacaoDaSessao.sair) {
      if (g.restauracaoPodeSair(
        vezNoInicio: vez,
        vezAgora: _vezDoLogin,
        loginEmAndamento: _loginsEmAndamento > 0,
      )) {
        await _auth.signOut();
      }
      return null;
    }
    if (situacao == g.SituacaoDaSessao.naoSei) return null;
    return _conta(u);
  }

  @override
  bool get googleDisponivel => _google.disponivel;

  @override
  Future<ContaDoLojista?> entrarComGoogle({
    required Future<bool> Function() pedirAceite,
  }) async {
    _vezDoLogin++;
    _loginsEmAndamento++;
    final g.DesfechoDoGoogle d;
    try {
      d = await g.entrarComGoogle(
        auth: _google,
        perfil: _perfil,
        pedirAceite: pedirAceite,
      );
    } finally {
      _loginsEmAndamento--;
    }
    switch (d.resultado) {
      case g.ResultadoDoGoogle.entrou:
        return _conta(_auth.currentUser);
      case g.ResultadoDoGoogle.cancelado:
      case g.ResultadoDoGoogle.recusouTermos:
        return null;
      case g.ResultadoDoGoogle.falhou:
        throw FalhaNaCriacao(
          MotivoDaFalha.google,
          fraseDoGoogle: d.frase ?? g.googleErro,
        );
    }
  }

  @override
  Future<ContaDoLojista> criarConta({
    required String nome,
    required String email,
    required String senha,
  }) => _comFalhaDoLogin(() async {
    _vezDoLogin++;
    final r = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: senha,
    );
    final u = r.user!;
    // Mesmo perfil do cadastro da loja (`UserManager.signUp`), sem loja: quem
    // cria a loja entra nela como dono (`masters`), não como cliente.
    try {
      await _firestore.doc('users/${u.uid}').set({
        'name': nome.trim(),
        'email': email.trim().toLowerCase(),
        'storeId': '',
        'acceptedTermsVersion': app.User.currentTermsVersion,
        'acceptedTermsAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      // A conta existe; o perfil é refeito no primeiro login numa loja.
      debugPrint('criarConta: perfil não gravado: $e');
    }
    try {
      await u.sendEmailVerification();
    } catch (e) {
      // A tela de confirmar tem "Reenviar o link".
      debugPrint('criarConta: link de confirmação não saiu: $e');
    }
    return _conta(u)!;
  });

  @override
  Future<ContaDoLojista> entrar({
    required String email,
    required String senha,
  }) => _comFalhaDoLogin(() async {
    _vezDoLogin++;
    final r = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: senha,
    );
    return _conta(r.user)!;
  });

  @override
  Future<void> reenviarConfirmacao() =>
      _comFalhaDoLogin(() async => _auth.currentUser?.sendEmailVerification());

  @override
  Future<ContaDoLojista?> conferirConfirmacao() => _comFalhaDoLogin(() async {
    final u = _auth.currentUser;
    if (u == null) return null;
    await u.reload();
    final relida = _auth.currentUser;
    if (relida != null && relida.emailVerified) {
      await relida.getIdToken(true);
    }
    return _conta(relida);
  });

  @override
  Future<void> sair() => _auth.signOut();

  @override
  Future<LojaCriada> criarLoja({
    required String nome,
    required String slug,
  }) async {
    try {
      final r = await _functions.httpsCallable('criarLoja').call<Object?>({
        'nome': nome,
        'slug': slug,
      });
      final dados = Map<String, dynamic>.from(r.data! as Map);
      return LojaCriada(
        slug: dados['slug'] as String,
        nome: dados['nome'] as String,
      );
    } on FirebaseFunctionsException catch (e) {
      final falha = falhaDaFuncao(e.code, e.message, e.details);
      final minha = await _lojaQueEuCriei(falha.motivoDoServidor, slug);
      if (minha != null && minha.slug == slug) return minha;
      if (minha != null) {
        throw FalhaNaCriacao(
          falha.motivo,
          fraseDoServidor: falha.fraseDoServidor,
          motivoDoServidor: falha.motivoDoServidor,
          slugDaMinhaLoja: minha.slug,
        );
      }
      throw falha;
    }
  }

  /// A resposta da `criarLoja` pode se perder depois de a loja ser gravada
  /// (rede caiu). Na nova tentativa o servidor diz `slug_ocupado` (o endereço
  /// é o da loja que esta conta acabou de criar) ou `ja_tem_loja`. Aqui se
  /// confere de quem é: `stores/{id}` é de leitura pública (vitrine).
  Future<LojaCriada?> _lojaQueEuCriei(String? motivo, String slug) async {
    if (motivo != 'slug_ocupado' && motivo != 'ja_tem_loja') return null;
    final uid = _auth.currentUser?.uid;
    if (uid == null) return null;
    try {
      if (motivo == 'slug_ocupado') {
        final doc = await _firestore.doc('stores/$slug').get();
        if (doc.data()?['createdBy'] != uid) return null;
        return LojaCriada(
          slug: slug,
          nome: (doc.data()?['name'] ?? '') as String,
        );
      }
      final q =
          await _firestore
              .collection('stores')
              .where('createdBy', isEqualTo: uid)
              .limit(1)
              .get();
      if (q.docs.isEmpty) return null;
      final d = q.docs.first;
      return LojaCriada(slug: d.id, nome: (d.data()['name'] ?? '') as String);
    } catch (e) {
      debugPrint('criarLoja: não deu para conferir a loja: $e');
      return null;
    }
  }

  Future<T> _comFalhaDoLogin<T>(Future<T> Function() acao) async {
    try {
      return await acao();
    } on fb.FirebaseAuthException catch (e) {
      throw falhaDoLogin(e.code);
    }
  }
}

/// `FirebaseAuthException.code` → motivo (público para teste).
FalhaNaCriacao falhaDoLogin(String codigo) => FalhaNaCriacao(switch (codigo) {
  'network-request-failed' => MotivoDaFalha.semInternet,
  'email-already-in-use' => MotivoDaFalha.emailEmUso,
  'weak-password' => MotivoDaFalha.senhaFraca,
  'invalid-email' => MotivoDaFalha.emailInvalido,
  'wrong-password' ||
  'user-not-found' ||
  'invalid-credential' ||
  'user-disabled' => MotivoDaFalha.loginInvalido,
  'too-many-requests' => MotivoDaFalha.muitasTentativas,
  _ => MotivoDaFalha.desconhecido,
});

/// Erro da `criarLoja` → falha. Só a recusa com motivo (`details.motivo`,
/// `erros_http.ts`) traz frase do servidor; o resto (sem rede, função fora
/// do ar) vira "sem internet" ou "tente de novo" (público para teste).
FalhaNaCriacao falhaDaFuncao(String codigo, String? frase, Object? detalhes) {
  final motivo = detalhes is Map ? detalhes['motivo'] : null;
  if (motivo is String && frase != null && frase.isNotEmpty) {
    return FalhaNaCriacao(
      MotivoDaFalha.servidor,
      fraseDoServidor: frase,
      motivoDoServidor: motivo,
    );
  }
  // Toda recusa do servidor vem com motivo (`erros_http.ts`). Sem motivo,
  // a chamada não chegou ou não voltou: no web, sem rede, o SDK devolve
  // `internal` com a mensagem "internal" (status 0).
  const semResposta = {
    'internal',
    'unavailable',
    'deadline-exceeded',
    'unknown',
  };
  return FalhaNaCriacao(
    semResposta.contains(codigo)
        ? MotivoDaFalha.semInternet
        : MotivoDaFalha.desconhecido,
  );
}
