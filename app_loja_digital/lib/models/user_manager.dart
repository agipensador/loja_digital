import 'dart:async';

import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/models/cadastro_na_loja.dart';
import 'package:app_loja_digital/models/entrar_com_google.dart';
import 'package:app_loja_digital/models/plan.dart';
import 'package:app_loja_digital/services/autenticacao_google.dart';
import 'package:app_loja_digital/services/banco_do_cadastro.dart';
import 'package:app_loja_digital/services/cartoes_antigos.dart';
import 'package:app_loja_digital/models/staff_member.dart';
import 'package:app_loja_digital/models/store.dart';
import 'package:app_loja_digital/models/stores_manager.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:app_loja_digital/models/user.dart' as app;
import 'package:firebase_auth/firebase_auth.dart' as fb;

class UserManager extends ChangeNotifier {
  UserManager() {
    _loadCurrentUser();
    _listenToStoreRoles();
  }

  final fb.FirebaseAuth auth = fb.FirebaseAuth.instance;
  final FirebaseFirestore firestore = FirebaseFirestore.instance;

  app.User? user;

  bool _loading = false;
  bool get loading => _loading;

  bool get isLoggedIn => user != null;

  fb.User? _firebaseUser;
  fb.User? get firebaseUser => _firebaseUser;

  final CadastroNaLoja _cadastro = CadastroNaLoja(BancoDoCadastroFirestore());

  /// L32: o Google pela janela do navegador (só no site).
  final AutenticacaoGoogle google = AutenticacaoGoogleFirebase();
  final PerfilDaConta _perfil = PerfilDaContaFirestore();

  /// Mostra o "Entrar com Google" (só no site).
  bool get googleDisponivel => google.disponivel;

  /// A conta logada é cliente da loja aberta (`customers/{uid}`)? `null`
  /// enquanto não se sabe. Só o toque em "Entrar" cadastra (L31).
  bool? _clienteDaLoja;
  bool? get clienteDaLoja => _clienteDaLoja;

  /// Cada troca de conta muda a vez: resposta atrasada da conta anterior não
  /// mexe no estado da nova.
  int _vezDoCadastro = 0;

  /// Cada login (senha, Google, cadastro) muda a vez: a restauração da
  /// sessão que começou antes não desfaz a sessão nova (revisão da L32).
  int _vezDoLogin = 0;

  /// A pessoa tocou em "Agora não" no Perfil (vale até trocar de conta).
  bool _agoraNao = false;
  bool get agoraNao => _agoraNao;
  void deixarParaDepois() {
    _agoraNao = true;
    notifyListeners();
  }

  void _esquecerCadastro() {
    _vezDoCadastro++;
    _clienteDaLoja = null;
    _agoraNao = false;
  }

  /// Donos da LOJA atual (stores/{storeId}.masters) — não globais.
  List<String> _masters = [];
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _rolesSub;

  /// Registro de funcionário do usuário logado (stores/{id}/staff/{uid}).
  StaffMember? _staff;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _staffSub;

  /// Admin-master (dono/sócio): tudo, inclui equipe e assinatura.
  bool get masterEnabled => user != null && _masters.contains(user!.id);

  /// Faz parte da equipe (dono ou funcionário): vê a área administrativa.
  bool get adminEnabled => masterEnabled || (user != null && _staff != null);

  /// O dono pode tudo; o funcionário, só o que foi ligado para ele.
  bool can(Perm perm) => masterEnabled || (_staff?.can(perm) ?? false);

  /// Unidades em que o usuário pode atuar (dono: todas).
  List<Store> allowedLocations(StoresManager stores) {
    if (masterEnabled) return stores.locations;
    final staff = _staff;
    if (staff == null) return [];
    return stores.locations.where((l) => staff.worksAt(l.id!)).toList();
  }

  bool worksAt(String locationId) =>
      masterEnabled || (_staff?.worksAt(locationId) ?? false);

  /// "Gerente" / "Funcionário" (vazio para quem não é da equipe).
  String get staffRoleLabel => _staff?.role.label ?? '';

  /// Unidades a que o funcionário está restrito; null = todas (ou dono).
  List<String>? get restrictedLocationIds {
    if (masterEnabled) return null;
    final ids = _staff?.locationIds ?? const [];
    return ids.isEmpty ? null : ids;
  }

  set loading(bool value) {
    _loading = value;
    notifyListeners();
  }

  void _listenToStoreRoles() {
    _rolesSub = Tenant.storeRef.snapshots().listen(
      (snap) {
        final data = snap.data() ?? <String, dynamic>{};
        _masters = List<String>.from(data['masters'] as List<dynamic>? ?? []);
        user?.admin = adminEnabled;
        notifyListeners();
      },
      onError: (Object e) {
        debugPrint('Erro ao ouvir papéis da loja: $e');
      },
    );
  }

  void _listenToStaff(String? uid) {
    _staffSub?.cancel();
    _staff = null;
    if (uid == null) return;
    _staffSub = Tenant.col('staff')
        .doc(uid)
        .snapshots()
        .listen(
          (snap) {
            _staff = snap.exists ? StaffMember.fromDocument(snap) : null;
            user?.admin = adminEnabled;
            notifyListeners();
          },
          onError: (Object e) {
            debugPrint('Erro ao ouvir permissões: $e');
          },
        );
  }

  Future<void> signIn(
    app.User user, {
    required Function(String) onFail,
    required Function(String?) onSuccess,
  }) async {
    _vezDoLogin++;
    loading = true;
    try {
      final fb.UserCredential result = await auth.signInWithEmailAndPassword(
        email: user.email,
        password: user.password,
      );
      await _depoisDoLogin(result.user, onFail: onFail, onSuccess: onSuccess);
    } on fb.FirebaseAuthException catch (e) {
      onFail(e.message ?? e.code);
    } catch (e) {
      onFail(e.toString());
    }
    loading = false;
  }

  /// O que vale para todo login (e-mail e senha ou Google): carrega o perfil,
  /// barra a conta bloqueada e cadastra na loja aberta pela política da L31.
  Future<void> _depoisDoLogin(
    fb.User? conta, {
    required Function(String) onFail,
    required Function(String?) onSuccess,
  }) async {
    // Revisão da L32: entrou outra conta? A anterior sai da tela já, antes
    // de qualquer leitura (que pode falhar e deixar a tela na anterior).
    if (conta != null &&
        esqueceContaAnterior(anterior: _firebaseUser?.uid, nova: conta.uid)) {
      _esquecerConta();
    }
    // Carrega o perfil salvo (não sobrescreve o nome com o form de login).
    final app.User? loaded;
    try {
      loaded = await _loadCurrentUser(firebaseUser: conta);
    } catch (_) {
      if (!_telaConfere()) _esquecerConta();
      rethrow;
    }
    // A tela tem de ser da conta do Auth; senão o login falha inteiro.
    if (!_telaConfere()) {
      if (conta != null && auth.currentUser?.uid == conta.uid) {
        await auth.signOut();
      }
      _esquecerConta();
      onFail(falhaAoCarregarConta);
      return;
    }

    // Conta bloqueada pelo painel da plataforma.
    final blocked =
        conta != null &&
        (await firestore.doc('users/${conta.uid}').get()).data()?['blocked'] ==
            true;
    if (blocked) {
      await auth.signOut();
      user = null;
      _firebaseUser = null;
      _esquecerCadastro();
      _listenToStaff(null);
      onFail(falhaContaBloqueada);
      return;
    }
    // L31: entrar pela tela da loja é o toque em "Entrar": vira cliente
    // dela. A equipe da loja entra sem virar cliente (para comprar, toca
    // em "Entrar" como qualquer um). Se não der (sem rede, loja fora do
    // ar), a conta entra igual e a pergunta aparece no carrinho.
    // Na dúvida (leitura que falhou), não cadastra: a pergunta aparece
    // depois. O superadmin também não vira cliente sozinho.
    if (loaded != null &&
        cadastraNoLogin(
          daEquipe: await _daEquipeDaLoja(conta!.uid),
          superadmin: await _superadmin(conta.uid),
          clienteDaLoja: _clienteDaLoja,
        )) {
      final erro = await entrarNaLoja();
      if (erro != null) {
        debugPrint('Cadastro na loja ficou para depois: $erro');
      }
    }
    onSuccess(conta?.uid);
  }

  bool _telaConfere() => contaDaTelaConfere(
    uidDoAuth: auth.currentUser?.uid,
    uidDaSessao: _firebaseUser?.uid,
    uidDoPerfil: user?.id,
  );

  /// L32: "Entrar com Google" (só no site). [pedirAceite] mostra o aceite
  /// dos Termos quando a conta ainda não tem perfil com ele; nada vai ao
  /// Firestore antes do "sim". Janela fechada e aceite recusado voltam
  /// calados (sem [onFail] nem [onSuccess]).
  Future<void> signInWithGoogle({
    required Future<bool> Function() pedirAceite,
    required Function(String) onFail,
    required Function(String?) onSuccess,
  }) async {
    if (_loading) return;
    // A restauração da sessão em andamento não desfaz este login.
    _vezDoLogin++;
    // `loading` avisa a tela na hora (trava os botões); a janela abre logo
    // em seguida, sem nada assíncrono no meio.
    loading = true;
    try {
      final d = await entrarComGoogle(
        auth: google,
        perfil: _perfil,
        pedirAceite: pedirAceite,
        aoAbrirConta: (c) {
          if (esqueceContaAnterior(anterior: _firebaseUser?.uid, nova: c.uid)) {
            _esquecerConta();
          }
        },
      );
      if (d.resultado != ResultadoDoGoogle.entrou) {
        // A sessão pode ter saído (recusa, falha depois da janela).
        if (auth.currentUser?.uid != _firebaseUser?.uid) _esquecerConta();
        if (d.resultado == ResultadoDoGoogle.falhou) {
          onFail(d.frase ?? googleErro);
        }
      } else {
        // A tela que não é da conta do Auth vira falha em _depoisDoLogin.
        await _depoisDoLogin(
          auth.currentUser,
          onFail: onFail,
          onSuccess: onSuccess,
        );
      }
    } catch (e) {
      debugPrint('Entrar com Google falhou: $e');
      // Não fica logado pela metade: Auth numa conta, tela em nenhuma.
      if (!_telaConfere()) {
        _esquecerConta();
        try {
          await auth.signOut();
        } catch (_) {}
      }
      onFail(googleErro);
    }
    loading = false;
  }

  void _esquecerConta() {
    user = null;
    _firebaseUser = null;
    _esquecerCadastro();
    _listenToStaff(null);
    notifyListeners();
  }

  Future<void> signUp({
    required app.User user,
    required Function(String) onFail,
    required Function() onSuccess,
  }) async {
    _vezDoLogin++;
    loading = true;
    try {
      final fb.UserCredential result = await auth
          .createUserWithEmailAndPassword(
            email: user.email,
            password: user.password,
          );

      user.id = result.user!.uid;
      this.user = user;
      _firebaseUser = result.user;
      _esquecerCadastro();
      _listenToStaff(user.id);

      // O perfil (users/{uid}) vem antes do cadastro na loja: a regra exige.
      await user.saveData();
      // Só existe cadastro pela tela com o aceite obrigatório dos termos.
      await user.recordTermsAcceptance();
      await _claimPendingOwnership(result.user!);
      // L31: criar conta pela tela da loja já é o "Entrar" nela.
      final erro = await entrarNaLoja();
      if (erro != null) {
        debugPrint('Cadastro na loja ficou para depois: $erro');
      }
      try {
        await result.user?.sendEmailVerification();
      } catch (e) {
        // A conta já foi criada; o reenvio fica disponível no Perfil.
        debugPrint('Falha ao enviar verificação de e-mail: $e');
      }

      onSuccess();
    } on fb.FirebaseAuthException catch (e) {
      onFail(e.message ?? e.code);
    } catch (e) {
      onFail(e.toString());
    }
    loading = false;
  }

  Future<void> signOut() async {
    await auth.signOut();
    user = null;
    _firebaseUser = null;
    _esquecerCadastro();
    _listenToStaff(null);
    notifyListeners();
  }

  bool get emailVerified => _firebaseUser?.emailVerified ?? false;

  /// L32: quem só tem Google confirma a exclusão com o Google, não a senha.
  JeitoDeConfirmar get confirmaExclusaoCom =>
      jeitoDeConfirmarExclusao(provedoresDe(_firebaseUser));

  /// A sessão do Firebase mudou fora do login da loja ("Criar minha loja",
  /// L8): esquece a conta anterior e carrega a que está no aparelho, sem
  /// cadastrar na loja (só o toque em "Entrar" cadastra).
  Future<void> recarregarDaSessao() async {
    user = null;
    _firebaseUser = null;
    _esquecerCadastro();
    _listenToStaff(null);
    if (auth.currentUser == null) {
      notifyListeners();
      return;
    }
    try {
      await _loadCurrentUser();
    } catch (e) {
      debugPrint('Não deu para reler a sessão: $e');
      notifyListeners();
    }
  }

  Future<void> sendPasswordReset(
    String email, {
    required Function() onSuccess,
    required Function(String) onFail,
  }) async {
    try {
      await auth.sendPasswordResetEmail(email: email);
      onSuccess();
    } on fb.FirebaseAuthException catch (e) {
      onFail(e.message ?? e.code);
    } catch (e) {
      onFail(e.toString());
    }
  }

  Future<void> sendEmailVerification() async {
    await _firebaseUser?.sendEmailVerification();
  }

  /// O status de verificação fica em cache no token — recarrega do servidor.
  Future<void> reloadEmailVerification() async {
    await _firebaseUser?.reload();
    _firebaseUser = auth.currentUser;
    // Confirmou agora: o token precisa trazer email_verified para as rules,
    // e quem tem loja esperando por este e-mail assume.
    if (_firebaseUser?.emailVerified ?? false) {
      await _firebaseUser!.getIdToken(true);
      await _claimPendingOwnership(_firebaseUser!);
      // O cadastro nesta loja passa a dizer que o e-mail é confirmado (é o
      // que deixa a pessoa entrar na equipe). A regra compara com o token:
      // por isso o getIdToken(true) vem antes.
      if (_clienteDaLoja == true) {
        try {
          await _cadastro.atualizar(
            Tenant.storeId,
            _contaQueEntra(_firebaseUser!, emailVerificado: true),
          );
        } catch (e) {
          debugPrint('Cadastro na loja não atualizado: $e');
        }
      }
    }
    notifyListeners();
  }

  /// O `email_verified` que a regra enxerga (o do token, não o do User).
  Future<bool> _verificadoNoToken(fb.User u) async {
    final r = await u.getIdTokenResult();
    return r.claims?['email_verified'] == true;
  }

  ContaQueEntra _contaQueEntra(fb.User u, {required bool emailVerificado}) =>
      contaQueEntraDoLogin(
        uid: u.uid,
        nomeDoPerfil: user?.name ?? '',
        nomeDoLogin: u.displayName,
        emailDoLogin: u.email,
        emailDoPerfil: user?.email ?? '',
        emailVerificado: emailVerificado,
      );

  /// O toque em "Entrar" na loja aberta: cria (ou renova) o cadastro dela.
  /// `null` quando deu certo; senão, a frase para a pessoa.
  Future<String?> entrarNaLoja() async {
    final u = _firebaseUser;
    if (u == null || user == null) return 'Entre na sua conta primeiro.';
    final vez = _vezDoCadastro;
    final bool verificado;
    try {
      verificado = await _verificadoNoToken(u).timeout(_cadastro.prazo);
    } catch (e) {
      return falhaSemRede;
    }
    final r = await _cadastro.entrar(
      Tenant.storeId,
      _contaQueEntra(u, emailVerificado: verificado),
    );
    // Trocou de conta enquanto gravava: não marca a conta nova.
    if (vez != _vezDoCadastro) return 'A conta mudou. Tente de novo.';
    if (r == ResultadoDeEntrar.entrou) {
      _clienteDaLoja = true;
      notifyListeners();
      return null;
    }
    return fraseDoResultado(r);
  }

  /// Lê se a conta já é cliente da loja aberta. Nunca cadastra: abrir a loja
  /// já logado só olha. Se já é, renova a visita (e o e-mail confirmado).
  Future<void> _carregarCadastro(fb.User u) async {
    final vez = ++_vezDoCadastro;
    _clienteDaLoja = null;
    Map<String, dynamic>? dados;
    try {
      dados = await _cadastro.banco
          .lerCadastro(Tenant.storeId, u.uid)
          .timeout(_cadastro.prazo);
    } catch (e) {
      // Não deu para saber: fica null. O carrinho e os favoritos ainda
      // perguntam "Entrar"; o Perfil não mostra o cartão.
      debugPrint('Cadastro na loja não lido: $e');
      return;
    }
    if (vez != _vezDoCadastro) return;
    _clienteDaLoja = dados != null;
    if (dados != null) unawaited(_renovarVisita(u, vez));
  }

  Future<void> _renovarVisita(fb.User u, int vez) async {
    try {
      var verificado = await _verificadoNoToken(u);
      if (!verificado) {
        // O token guarda o email_verified em cache: quem confirmou o e-mail
        // depois de entrar só aparece confirmado com o token novo.
        await u.reload();
        final atual = auth.currentUser;
        if (atual != null && atual.uid == u.uid && atual.emailVerified) {
          await atual.getIdToken(true);
          verificado = await _verificadoNoToken(atual);
        }
      }
      if (vez != _vezDoCadastro) return;
      await _cadastro.atualizar(
        Tenant.storeId,
        _contaQueEntra(u, emailVerificado: verificado),
      );
    } catch (e) {
      debugPrint('Visita na loja não registrada: $e');
    }
  }

  /// Apaga a conta de CLIENTE ou FUNCIONÁRIO: reautentica com a senha (o
  /// Firebase exige login recente), apaga o cadastro (com carrinho e
  /// favoritos) em cada loja de `users/{uid}.lojas` (L31), os dados pessoais
  /// (`users/{uid}` + subcoleções) e por último a conta no Auth. Pedidos NÃO
  /// são apagados — são histórico da loja. Dono/sócio não se exclui: pede o
  /// encerramento da loja à plataforma (ver TenantManager.requestStoreClosure).
  ///
  /// L32: quem só entra com Google confirma com a janela do Google (a mesma
  /// conta); fechar a janela cancela calado e não apaga nada.
  Future<void> deleteAccount({
    String password = '',
    required Function() onSuccess,
    required Function(String) onFail,
  }) async {
    final fb.User? current = _firebaseUser;
    if (current == null || current.email == null) return;
    if (masterEnabled) {
      onFail(falhaDonoNaoExclui);
      return;
    }
    if (jeitoDeConfirmarExclusao(provedoresDe(current)) ==
        JeitoDeConfirmar.google) {
      final d = await excluirComGoogle(
        auth: google,
        passos: PassosDaExclusaoFirestore(
          conta: current,
          staffRef: _staff?.ref,
        ),
        // A conta que vai ser apagada é a da tela: Auth em outra, para antes
        // de abrir a janela (revisão da L32).
        uidEsperado: current.uid,
        lojaAberta: Tenant.storeId,
      );
      switch (d.resultado) {
        case ResultadoDaExclusaoComGoogle.cancelada:
          return;
        case ResultadoDaExclusaoComGoogle.excluida:
          _esquecerConta();
          onSuccess();
        case ResultadoDaExclusaoComGoogle.donoDeLoja:
        case ResultadoDaExclusaoComGoogle.falhou:
          onFail(d.frase ?? falhaAoExcluir);
      }
      return;
    }
    try {
      await current.reauthenticateWithCredential(
        fb.EmailAuthProvider.credential(
          email: current.email!,
          password: password,
        ),
      );
      // Com o login único, o dono de OUTRA loja também chega aqui como
      // cliente: excluir deixaria aquela loja sem dono. A ordem e as travas
      // estão em excluirConta (models/cadastro_na_loja.dart).
      final r = await excluirConta(
        PassosDaExclusaoFirestore(conta: current, staffRef: _staff?.ref),
        lojaAberta: Tenant.storeId,
      );
      if (r == ResultadoDaExclusao.donoDeLoja) {
        onFail(falhaDonoNaoExclui);
        return;
      }
      if (r == ResultadoDaExclusao.falhou) {
        onFail(falhaAoExcluir);
        return;
      }
      user = null;
      _firebaseUser = null;
      _esquecerCadastro();
      _listenToStaff(null);
      notifyListeners();
      onSuccess();
    } on fb.FirebaseAuthException catch (e) {
      if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        onFail('Senha incorreta.');
      } else {
        onFail(e.message ?? e.code);
      }
    } catch (e) {
      debugPrint('Exclusão da conta falhou: $e');
      onFail(falhaAoExcluir);
    }
  }

  /// Dono (`masters`) ou funcionário (`staff/{uid}`) da loja aberta.
  /// `null` quando não deu para ler (aí o login não cadastra).
  Future<bool?> _daEquipeDaLoja(String uid) async {
    try {
      final loja = await Tenant.storeRef.get();
      final masters = (loja.data()?['masters'] as List<dynamic>?) ?? const [];
      if (masters.contains(uid)) return true;
      return (await Tenant.col('staff').doc(uid).get()).exists;
    } catch (e) {
      debugPrint('Erro ao conferir a equipe da loja: $e');
      return null;
    }
  }

  /// Superadmin da plataforma? `null` quando não deu para ler.
  Future<bool?> _superadmin(String uid) async {
    try {
      final doc = await firestore.doc('platform/superadmins/items/$uid').get();
      return doc.exists;
    } catch (e) {
      debugPrint('Erro ao conferir o superadmin: $e');
      return null;
    }
  }

  /// Carrega a conta [firebaseUser] (ou a sessão salva no navegador). Site
  /// único (L7): a sessão vale para todas as lojas do endereço, e a conta
  /// entra em qualquer uma; ser cliente desta é outra coisa (L31), e abrir a
  /// loja só olha se já é ([_carregarCadastro]).
  Future<app.User?> _loadCurrentUser({fb.User? firebaseUser}) async {
    final fb.User? currentUser = firebaseUser ?? auth.currentUser;
    if (currentUser == null) return null;
    final restaurando = firebaseUser == null;
    final vez = _vezDoLogin;

    // L32: conta só Google sem o aceite (página recarregada no meio dele)
    // sai antes de qualquer gravação (assumir loja, visita, cadastro). Se não
    // deu para ler o perfil, não carrega agora, mas também não sai.
    final situacao = await conferirSessao(
      uid: currentUser.uid,
      provedores: provedoresDe(currentUser),
      perfil: _perfil,
    );
    if (auth.currentUser?.uid != currentUser.uid) return null;
    if (situacao == SituacaoDaSessao.sair) {
      // Só a restauração desfaz a sessão, e só se nenhum login começou
      // enquanto ela conferia (o login com Google em andamento tem o mesmo
      // uid e ainda não gravou o aceite). No login, quem decide é
      // _depoisDoLogin.
      if (restaurando &&
          restauracaoPodeSair(
            vezNoInicio: vez,
            vezAgora: _vezDoLogin,
            loginEmAndamento: _loading,
          )) {
        await auth.signOut();
      }
      return null;
    }
    if (situacao == SituacaoDaSessao.naoSei) return null;

    final DocumentSnapshot<Map<String, dynamic>> docUser = await firestore
        .collection('users')
        .doc(currentUser.uid)
        .get();
    // Trocou de conta enquanto lia: a resposta é da anterior.
    if (auth.currentUser?.uid != currentUser.uid) return null;
    final loaded = app.User.fromDocument(docUser);
    if (loaded.email.isEmpty) loaded.email = currentUser.email ?? '';
    user = loaded;
    _firebaseUser = currentUser;
    _listenToStaff(currentUser.uid);
    // L27: sem esperar — não atrasa a entrada.
    unawaited(apagarCartoesAntigos(firestore, currentUser.uid));
    await _claimPendingOwnership(currentUser);
    await _carregarCadastro(currentUser);
    if (auth.currentUser?.uid != currentUser.uid) return null;
    user!.admin = adminEnabled;

    notifyListeners();
    return user;
  }

  /// Loja criada pelo tool/new_flavor.sh nasce sem dono e com o e-mail
  /// esperado (`pendingOwnerEmail`): quem entrar com esse e-mail assume.
  Future<void> _claimPendingOwnership(fb.User current) async {
    try {
      final snap = await Tenant.storeRef.get();
      final data = snap.data();
      final pending = (data?['pendingOwnerEmail'] ?? '') as String;
      final masters = (data?['masters'] as List<dynamic>?) ?? const [];
      // Só com o e-mail confirmado: sem isso, qualquer pessoa poderia criar
      // uma conta com o e-mail do dono e assumir a loja. O Google já traz o
      // e-mail confirmado (L32): assume no primeiro login.
      if (!assumeALojaPendente(
        pendente: pending,
        donos: masters,
        email: current.email,
        emailVerificado: current.emailVerified,
      )) {
        return;
      }
      await Tenant.storeRef.update({
        'masters': [current.uid],
        'ownerUid': current.uid,
        'pendingOwnerEmail': FieldValue.delete(),
      });
    } catch (e) {
      debugPrint('Não foi possível assumir a loja: $e');
    }
  }

  /// BOOTSTRAP (dev/demo): torna o usuário atual admin-master da loja.
  /// Se a loja ainda não existe, cria com ele como dono (período grátis)
  /// — é o "quem cria o cadastro vira admin-master".
  Future<void> makeCurrentUserAdmin() async {
    if (user == null) return;
    final snap = await Tenant.storeRef.get();
    final data = snap.data();
    final masters = List<String>.from(data?['masters'] as List<dynamic>? ?? []);

    if (!snap.exists || masters.isEmpty) {
      await Tenant.storeRef.set({
        'name': Tenant.storeId,
        'slug': Tenant.storeId,
        'active': true,
        'ownerUid': user!.id,
        'masters': [user!.id],
        'plan': PlanCatalog.unica.id,
        'subscription': {
          'startedAt': Timestamp.now(),
          'trialEndsAt': Timestamp.fromDate(
            DateTime.now().add(const Duration(days: PlatformBilling.trialDays)),
          ),
          'paidUntil': null,
          'lastPaymentAt': null,
          'lastPaymentMethod': '',
        },
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } else if (!masters.contains(user!.id) && masters.length < 3) {
      await Tenant.storeRef.update({
        'masters': FieldValue.arrayUnion([user!.id]),
      });
    }
  }

  @override
  void dispose() {
    _rolesSub?.cancel();
    _staffSub?.cancel();
    super.dispose();
  }
}
