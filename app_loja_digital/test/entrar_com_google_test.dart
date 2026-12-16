// L32: entrar com Google no site, com autenticação e perfil falsos (sem
// Firebase). O aceite dos Termos vem antes de qualquer gravação.

import 'package:app_loja_digital/common/botao_google.dart';
import 'package:app_loja_digital/models/cadastro_na_loja.dart';
import 'package:app_loja_digital/models/entrar_com_google.dart';
import 'package:app_loja_digital/models/user.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'falsos_google.dart';

class _PassosFalsos implements PassosDaExclusao {
  bool dono = false;
  final List<String> chamadas = [];

  @override
  Future<bool> donoDeAlgumaLoja() async {
    chamadas.add('dono?');
    return dono;
  }

  @override
  Future<Object?> lerLojas() async {
    chamadas.add('lojas');
    return ['aal'];
  }

  @override
  Future<void> apagarCadastro(String loja) async =>
      chamadas.add('cadastro:$loja');

  @override
  Future<void> sairDaEquipe() async => chamadas.add('equipe');

  @override
  Future<void> apagarPerfil() async => chamadas.add('perfil');

  @override
  Future<void> apagarConta() async => chamadas.add('conta');
}

const _comAceiteAntigo = {
  'name': 'Gi',
  'email': 'gi@gmail.com',
  'acceptedTermsVersion': '2026-10',
};

void main() {
  group('frases (sem código técnico)', () {
    test('janela fechada pela pessoa: silêncio', () {
      expect(fraseDoGoogle('popup-closed-by-user'), isNull);
      expect(fraseDoGoogle('cancelled-popup-request'), isNull);
    });

    test('cada recusa tem a sua frase', () {
      expect(fraseDoGoogle('popup-blocked'), googleJanelaBloqueada);
      expect(
        fraseDoGoogle('account-exists-with-different-credential'),
        googleOutroJeito,
      );
      expect(fraseDoGoogle('user-disabled'), falhaContaBloqueada);
      expect(fraseDoGoogle('operation-not-allowed'), googleDesligado);
      expect(fraseDoGoogle('unauthorized-domain'), googleDominio);
      expect(fraseDoGoogle('network-request-failed'), googleSemRede);
      expect(fraseDoGoogle('user-mismatch'), googleOutraConta);
      expect(fraseDoGoogle('internal-error'), googleErro);
      expect(fraseDoGoogle('qualquer-coisa'), googleErro);
    });

    test('nenhuma frase mostra código', () {
      for (final c in [
        'popup-blocked',
        'account-exists-with-different-credential',
        'user-disabled',
        'operation-not-allowed',
        'unauthorized-domain',
        'network-request-failed',
        'too-many-requests',
        'user-mismatch',
        'internal-error',
      ]) {
        final f = fraseDoGoogle(c)!;
        expect(f.contains('auth/'), isFalse, reason: c);
        expect(f.contains(c), isFalse, reason: c);
      }
    });
  });

  group('primeira vez: aceite antes do perfil', () {
    test('aceitou: grava perfil com o aceite e renova o token', () async {
      final auth = AuthGoogleFalsa();
      final perfil = PerfilFalso();
      List<String>? gravadoAntesDoAceite;

      final d = await entrarComGoogle(
        auth: auth,
        perfil: perfil,
        pedirAceite: () async {
          gravadoAntesDoAceite = List.of(perfil.chamadas);
          return true;
        },
      );

      expect(d.resultado, ResultadoDoGoogle.entrou);
      // Na hora da pergunta, só tinha lido: nada gravado.
      expect(gravadoAntesDoAceite, ['ler:g1']);
      expect(perfil.perfis['g1'], {
        'name': 'Gi Rizz',
        'email': 'gi@gmail.com',
        'acceptedTermsVersion': app.User.currentTermsVersion,
        'acceptedTermsAt': 'AGORA',
      });
      // Token novo por último: traz o email_verified para as regras.
      expect(auth.chamadas, ['entrar', 'renovarToken']);
    });

    test('recusou (conta nova, sem perfil): apaga a conta e sai', () async {
      final auth = AuthGoogleFalsa();
      final perfil = PerfilFalso();

      final d = await entrarComGoogle(
        auth: auth,
        perfil: perfil,
        pedirAceite: () async => false,
      );

      expect(d.resultado, ResultadoDoGoogle.recusouTermos);
      expect(d.frase, isNull);
      expect(auth.chamadas, ['entrar', 'apagarConta:g1', 'sair']);
      expect(perfil.chamadas, ['ler:g1']);
      expect(perfil.perfis, isEmpty);
    });

    test('recusou numa conta que não nasceu agora: só sai', () async {
      final auth = AuthGoogleFalsa(
        conta: const ContaDoGoogle(
          uid: 'g1',
          nome: 'Gi',
          email: 'gi@gmail.com',
          novaConta: false,
        ),
      );
      final d = await entrarComGoogle(
        auth: auth,
        perfil: PerfilFalso(),
        pedirAceite: () async => false,
      );
      expect(d.resultado, ResultadoDoGoogle.recusouTermos);
      expect(auth.chamadas, ['entrar', 'sair']);
    });

    test('recusou com perfil sem aceite: não apaga a conta', () async {
      final auth = AuthGoogleFalsa();
      final perfil = PerfilFalso(
        perfis: {
          'g1': {'name': 'Gi', 'email': 'gi@gmail.com'},
        },
      );
      await entrarComGoogle(
        auth: auth,
        perfil: perfil,
        pedirAceite: () async => false,
      );
      expect(auth.chamadas, ['entrar', 'sair']);
      expect(perfil.perfis['g1'], {'name': 'Gi', 'email': 'gi@gmail.com'});
    });

    test('apagar falhou: sai do mesmo jeito', () async {
      final auth = AuthGoogleFalsa()..falhaAoApagar = true;
      final d = await entrarComGoogle(
        auth: auth,
        perfil: PerfilFalso(),
        pedirAceite: () async => false,
      );
      expect(d.resultado, ResultadoDoGoogle.recusouTermos);
      expect(auth.chamadas.last, 'sair');
    });

    test('a pergunta que dá erro conta como recusa', () async {
      final auth = AuthGoogleFalsa();
      final d = await entrarComGoogle(
        auth: auth,
        perfil: PerfilFalso(),
        pedirAceite: () async => throw StateError('tela fechou'),
      );
      expect(d.resultado, ResultadoDoGoogle.recusouTermos);
      expect(auth.chamadas, ['entrar', 'apagarConta:g1', 'sair']);
    });

    test('perfil antigo sem nome ganha o nome; com nome, fica o dele', () {
      expect(
        dadosDoAceite(
          perfil: {'name': 'Gi', 'email': 'gi@x.com'},
          nome: 'Outro Nome',
          email: 'gi@x.com',
          agora: 'T',
        ),
        {
          'acceptedTermsVersion': app.User.currentTermsVersion,
          'acceptedTermsAt': 'T',
        },
      );
      expect(
        dadosDoAceite(
          perfil: {'name': ' '},
          nome: '',
          email: 'gi@x.com',
          agora: 'T',
        )['name'],
        'gi@x.com',
      );
    });

    test('gravar o aceite falhou: sai com a frase de sem rede', () async {
      final auth = AuthGoogleFalsa();
      final perfil = PerfilFalso()..semRedeAoGravar = true;
      final d = await entrarComGoogle(
        auth: auth,
        perfil: perfil,
        pedirAceite: () async => true,
      );
      expect(d.resultado, ResultadoDoGoogle.falhou);
      expect(d.frase, googleSemRede);
      expect(auth.chamadas.last, 'sair');
    });
  });

  group('já tem perfil', () {
    test('aceite de versão anterior: entra sem perguntar nem gravar', () async {
      final auth = AuthGoogleFalsa(
        provedoresDaConta: const [provedorSenha, provedorGoogle],
      );
      final perfil = PerfilFalso(perfis: {'g1': Map.of(_comAceiteAntigo)});
      var perguntou = false;
      final d = await entrarComGoogle(
        auth: auth,
        perfil: perfil,
        pedirAceite: () async => perguntou = true,
      );
      expect(d.resultado, ResultadoDoGoogle.entrou);
      expect(perguntou, isFalse);
      expect(perfil.chamadas, ['ler:g1']);
      expect(perfil.perfis['g1'], _comAceiteAntigo);
    });

    test('conta bloqueada: sai com a frase, sem perguntar', () async {
      final auth = AuthGoogleFalsa();
      final perfil = PerfilFalso(
        perfis: {
          'g1': {..._comAceiteAntigo, 'blocked': true},
        },
      );
      var perguntou = false;
      final d = await entrarComGoogle(
        auth: auth,
        perfil: perfil,
        pedirAceite: () async => perguntou = true,
      );
      expect(d.resultado, ResultadoDoGoogle.falhou);
      expect(d.frase, falhaContaBloqueada);
      expect(perguntou, isFalse);
      expect(auth.chamadas, ['entrar', 'sair']);
    });
  });

  group('na dúvida, não pergunta nem apaga', () {
    test('sem rede ao ler o perfil: sai com a frase', () async {
      final auth = AuthGoogleFalsa();
      final perfil = PerfilFalso()..semRedeAoLer = true;
      var perguntou = false;
      final d = await entrarComGoogle(
        auth: auth,
        perfil: perfil,
        pedirAceite: () async => perguntou = true,
      );
      expect(d.resultado, ResultadoDoGoogle.falhou);
      expect(d.frase, googleSemRede);
      expect(perguntou, isFalse);
      expect(auth.chamadas, ['entrar', 'sair']);
    });
  });

  group('a janela', () {
    Future<DesfechoDoGoogle> comFalha(String codigo, AuthGoogleFalsa auth) =>
        entrarComGoogle(
          auth: auth..falhaAoEntrar = codigo,
          perfil: PerfilFalso(),
          pedirAceite: () async => true,
        );

    test('fechada pela pessoa: volta calado, sem ler nem sair', () async {
      final auth = AuthGoogleFalsa();
      final d = await comFalha('popup-closed-by-user', auth);
      expect(d.resultado, ResultadoDoGoogle.cancelado);
      expect(d.frase, isNull);
      expect(auth.chamadas, ['entrar']);
    });

    test('bloqueada, mesmo e-mail com senha, provedor desligado', () async {
      for (final (codigo, frase) in [
        ('popup-blocked', googleJanelaBloqueada),
        ('account-exists-with-different-credential', googleOutroJeito),
        ('operation-not-allowed', googleDesligado),
        ('unauthorized-domain', googleDominio),
        ('user-disabled', falhaContaBloqueada),
        ('network-request-failed', googleSemRede),
      ]) {
        final auth = AuthGoogleFalsa();
        final d = await comFalha(codigo, auth);
        expect(d.resultado, ResultadoDoGoogle.falhou, reason: codigo);
        expect(d.frase, frase, reason: codigo);
        expect(auth.chamadas, ['entrar'], reason: codigo);
      }
    });
  });

  group('página recarregada no meio do aceite', () {
    test('só Google e sem perfil: sai, sem gravar', () async {
      final perfil = PerfilFalso();
      final s = await conferirSessao(
        uid: 'g1',
        provedores: const [provedorGoogle],
        perfil: perfil,
      );
      expect(s, SituacaoDaSessao.sair);
      expect(perfil.chamadas, ['ler:g1']);
    });

    test('só Google com aceite: segue', () async {
      final s = await conferirSessao(
        uid: 'g1',
        provedores: const [provedorGoogle],
        perfil: PerfilFalso(perfis: {'g1': Map.of(_comAceiteAntigo)}),
      );
      expect(s, SituacaoDaSessao.segue);
    });

    test('conta com senha segue como sempre (nem lê)', () async {
      final perfil = PerfilFalso();
      final s = await conferirSessao(
        uid: 'e1',
        provedores: const [provedorSenha],
        perfil: perfil,
      );
      expect(s, SituacaoDaSessao.segue);
      expect(perfil.chamadas, isEmpty);
    });

    test('sem rede: não sabe (não sai nem apaga)', () async {
      final s = await conferirSessao(
        uid: 'g1',
        provedores: const [provedorGoogle],
        perfil: PerfilFalso()..semRedeAoLer = true,
      );
      expect(s, SituacaoDaSessao.naoSei);
    });
  });

  group('loja esperando o dono', () {
    test('Google (e-mail confirmado) com o e-mail pendente assume', () {
      expect(
        assumeALojaPendente(
          pendente: 'gi@gmail.com',
          donos: const [],
          email: 'Gi@Gmail.com',
          emailVerificado: true,
        ),
        isTrue,
      );
    });

    test('e-mail não confirmado, outro e-mail ou loja com dono: não', () {
      expect(
        assumeALojaPendente(
          pendente: 'gi@gmail.com',
          donos: const [],
          email: 'gi@gmail.com',
          emailVerificado: false,
        ),
        isFalse,
      );
      expect(
        assumeALojaPendente(
          pendente: 'gi@gmail.com',
          donos: const [],
          email: 'outro@gmail.com',
          emailVerificado: true,
        ),
        isFalse,
      );
      expect(
        assumeALojaPendente(
          pendente: 'gi@gmail.com',
          donos: const ['u1'],
          email: 'gi@gmail.com',
          emailVerificado: true,
        ),
        isFalse,
      );
      expect(
        assumeALojaPendente(
          pendente: '',
          donos: const [],
          email: 'gi@gmail.com',
          emailVerificado: true,
        ),
        isFalse,
      );
    });
  });

  group('excluir a conta', () {
    test('quem só tem Google confirma com o Google; com senha, a senha', () {
      expect(
        jeitoDeConfirmarExclusao(const [provedorGoogle]),
        JeitoDeConfirmar.google,
      );
      expect(
        jeitoDeConfirmarExclusao(const [provedorSenha]),
        JeitoDeConfirmar.senha,
      );
      expect(
        jeitoDeConfirmarExclusao(const [provedorGoogle, provedorSenha]),
        JeitoDeConfirmar.senha,
      );
    });

    test('Google de novo e depois a exclusão de sempre', () async {
      final auth = AuthGoogleFalsa();
      final passos = _PassosFalsos();
      final d = await excluirComGoogle(
        auth: auth,
        passos: passos,
        uidEsperado: 'g1',
        lojaAberta: 'armarinhosdaju',
      );
      expect(d.resultado, ResultadoDaExclusaoComGoogle.excluida);
      expect(auth.chamadas, ['reautenticar']);
      expect(passos.chamadas, [
        'dono?',
        'lojas',
        'cadastro:aal',
        'cadastro:armarinhosdaju',
        'equipe',
        'perfil',
        'conta',
      ]);
    });

    test('janela fechada: cancela calado, nada apagado', () async {
      final passos = _PassosFalsos();
      final d = await excluirComGoogle(
        auth: AuthGoogleFalsa()..falhaAoReautenticar = 'popup-closed-by-user',
        passos: passos,
        uidEsperado: 'g1',
      );
      expect(d.resultado, ResultadoDaExclusaoComGoogle.cancelada);
      expect(d.frase, isNull);
      expect(passos.chamadas, isEmpty);
    });

    test('outra conta escolhida: frase, nada apagado', () async {
      final passos = _PassosFalsos();
      final d = await excluirComGoogle(
        auth: AuthGoogleFalsa()..falhaAoReautenticar = 'user-mismatch',
        passos: passos,
        uidEsperado: 'g1',
      );
      expect(d.resultado, ResultadoDaExclusaoComGoogle.falhou);
      expect(d.frase, googleOutraConta);
      expect(passos.chamadas, isEmpty);
    });

    test('dono de alguma loja continua sem se excluir', () async {
      final passos = _PassosFalsos()..dono = true;
      final d = await excluirComGoogle(
        auth: AuthGoogleFalsa(),
        passos: passos,
        uidEsperado: 'g1',
      );
      expect(d.resultado, ResultadoDaExclusaoComGoogle.donoDeLoja);
      expect(d.frase, falhaDonoNaoExclui);
      expect(passos.chamadas, ['dono?']);
    });
  });

  group('o "G"', () {
    test('as quatro partes cabem no quadro de 48', () {
      final partes = [
        'M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 '
            '14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 '
            '9.5z',
        'M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19'
            'C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z',
      ];
      final vermelho = caminhoDoSvg(partes[0]).getBounds();
      expect(vermelho.top, closeTo(0, 0.01));
      expect(vermelho.right, closeTo(40.06, 0.01));
      final amarelo = caminhoDoSvg(partes[1]).getBounds();
      expect(amarelo.left, closeTo(0, 0.01));
      expect(amarelo.bottom, lessThanOrEqualTo(34.79));
    });
  });

  group('o botão', () {
    Future<void> montar(
      WidgetTester tester,
      Widget filho, {
      double largura = 360,
    }) async {
      tester.view.physicalSize = Size(largura, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(padding: const EdgeInsets.all(16), child: filho),
          ),
        ),
      );
    }

    testWidgets('fora do site não aparece', (tester) async {
      await montar(tester, BotaoEntrarComGoogle(aoTocar: () {}));
      expect(find.text(textoBotaoGoogle), findsNothing);
      expect(find.byType(LogoDoGoogle), findsNothing);
    });

    testWidgets('no site: "G" e texto, 44 px ou mais, cabe em 360 px', (
      tester,
    ) async {
      var toques = 0;
      await montar(
        tester,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BotaoEntrarComGoogle(visivel: true, aoTocar: () => toques++),
          ],
        ),
      );
      expect(find.text(textoBotaoGoogle), findsOneWidget);
      expect(find.byType(LogoDoGoogle), findsOneWidget);
      final tamanho = tester.getSize(find.byType(OutlinedButton));
      expect(tamanho.height, greaterThanOrEqualTo(44));
      expect(tamanho.width, lessThanOrEqualTo(328));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(textoBotaoGoogle));
      expect(toques, 1);
    });

    testWidgets('ocupado: travado', (tester) async {
      var toques = 0;
      await montar(
        tester,
        BotaoEntrarComGoogle(
          visivel: true,
          ocupado: true,
          aoTocar: () => toques++,
        ),
      );
      final b = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
      expect(b.onPressed, isNull);
      await tester.tap(find.text(textoBotaoGoogle), warnIfMissed: false);
      expect(toques, 0);
    });
  });

  group('o aceite na tela', () {
    late AuthGoogleFalsa auth;
    late PerfilFalso perfil;
    late List<DesfechoDoGoogle> desfechos;
    late List<String> abertos;

    setUp(() {
      auth = AuthGoogleFalsa();
      perfil = PerfilFalso();
      desfechos = [];
      abertos = [];
    });

    Widget tela() => MaterialApp(
      home: Scaffold(
        body: Builder(
          builder:
              (context) => Center(
                child: BotaoEntrarComGoogle(
                  visivel: true,
                  aoTocar: () async {
                    desfechos.add(
                      await entrarComGoogle(
                        auth: auth,
                        perfil: perfil,
                        pedirAceite:
                            () => pedirAceiteDosTermos(
                              context,
                              aoVerTermos: () => abertos.add('termos'),
                              aoVerPrivacidade:
                                  () => abertos.add('privacidade'),
                            ),
                      ),
                    );
                  },
                ),
              ),
        ),
      ),
    );

    testWidgets('aceitar: só com a caixa marcada; grava o perfil', (
      tester,
    ) async {
      await tester.pumpWidget(tela());
      await tester.tap(find.text(textoBotaoGoogle));
      await tester.pumpAndSettle();

      expect(find.text(aceiteTitulo), findsOneWidget);
      expect(perfil.perfis, isEmpty);
      await tester.tap(find.text(aceiteVerTermos));
      await tester.tap(find.text(aceiteVerPrivacidade));
      expect(abertos, ['termos', 'privacidade']);

      final continuar = find.widgetWithText(FilledButton, aceiteContinuar);
      expect(tester.widget<FilledButton>(continuar).onPressed, isNull);
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(continuar);
      await tester.pumpAndSettle();

      expect(find.text(aceiteTitulo), findsNothing);
      expect(desfechos.single.resultado, ResultadoDoGoogle.entrou);
      expect(
        perfil.perfis['g1']?['acceptedTermsVersion'],
        app.User.currentTermsVersion,
      );
    });

    testWidgets('recusar: apaga a conta nova, sai, nada gravado', (
      tester,
    ) async {
      await tester.pumpWidget(tela());
      await tester.tap(find.text(textoBotaoGoogle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(aceiteCancelar));
      await tester.pumpAndSettle();

      expect(desfechos.single.resultado, ResultadoDoGoogle.recusouTermos);
      expect(auth.chamadas, ['entrar', 'apagarConta:g1', 'sair']);
      expect(perfil.perfis, isEmpty);
    });

    testWidgets('fechar tocando fora também é recusa', (tester) async {
      await tester.pumpWidget(tela());
      await tester.tap(find.text(textoBotaoGoogle));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(desfechos.single.resultado, ResultadoDoGoogle.recusouTermos);
      expect(perfil.perfis, isEmpty);
    });

    testWidgets('recarregar no meio: a sessão que sobrou sai, sem perfil', (
      tester,
    ) async {
      await tester.pumpWidget(tela());
      await tester.tap(find.text(textoBotaoGoogle));
      await tester.pumpAndSettle();
      expect(find.text(aceiteTitulo), findsOneWidget);
      expect(auth.logada, isTrue);

      // "Recarregar": a tela some com a pergunta aberta.
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pumpAndSettle();
      expect(desfechos, isEmpty);

      // Ao abrir de novo, o app confere a sessão guardada.
      final s = await conferirSessao(
        uid: 'g1',
        provedores: auth.provedores,
        perfil: perfil,
      );
      expect(s, SituacaoDaSessao.sair);
      expect(perfil.perfis, isEmpty);
      expect(perfil.chamadas.where((c) => c.startsWith('gravar')), isEmpty);
    });
  });

  group('revisão da L32', () {
    test('o cadastro de conta Google sai sem foto', () {
      final conta = contaQueEntraDoLogin(
        uid: 'g1',
        nomeDoPerfil: '',
        nomeDoLogin: 'Gi Rizz',
        emailDoLogin: 'Gi@Gmail.com',
        emailDoPerfil: '',
        emailVerificado: true,
      );
      expect(conta.photoUrl, isNull);
      expect(conta.nome, 'Gi Rizz');
      final dados = dadosDoCadastro(
        nome: conta.nome,
        email: conta.email,
        emailVerificado: conta.emailVerificado,
        photoUrl: conta.photoUrl,
        agora: 'T',
        novo: true,
      );
      // A regra aceita o campo nulo; ele vai, mas sem a foto do provedor.
      expect(dados.containsKey('photoUrl'), isTrue);
      expect(dados['photoUrl'], isNull);
      expect(dados['email'], 'gi@gmail.com');
    });

    test('o nome do perfil vale mais que o do Google', () {
      final conta = contaQueEntraDoLogin(
        uid: 'g1',
        nomeDoPerfil: 'Giovanni',
        nomeDoLogin: 'Gi Rizz',
        emailDoLogin: null,
        emailDoPerfil: 'gi@gmail.com',
        emailVerificado: false,
      );
      expect(conta.nome, 'Giovanni');
      expect(conta.email, 'gi@gmail.com');
      expect(conta.photoUrl, isNull);
    });

    test('a janela devolveu outra conta: a anterior sai da tela', () {
      expect(esqueceContaAnterior(anterior: 'a', nova: 'b'), isTrue);
      expect(esqueceContaAnterior(anterior: 'b', nova: 'b'), isFalse);
      expect(esqueceContaAnterior(anterior: null, nova: 'b'), isFalse);
    });

    test('a conta é avisada logo que a janela volta, antes de ler', () async {
      final auth = AuthGoogleFalsa();
      final perfil = PerfilFalso();
      List<String>? lidoNaHora;
      await entrarComGoogle(
        auth: auth,
        perfil: perfil,
        pedirAceite: () async => true,
        aoAbrirConta: (c) {
          expect(c.uid, 'g1');
          lidoNaHora = List.of(perfil.chamadas);
        },
      );
      expect(lidoNaHora, isEmpty);
    });

    test('a janela fechada não avisa conta nenhuma', () async {
      var avisou = false;
      await entrarComGoogle(
        auth: AuthGoogleFalsa()..falhaAoEntrar = 'popup-closed-by-user',
        perfil: PerfilFalso(),
        pedirAceite: () async => true,
        aoAbrirConta: (_) => avisou = true,
      );
      expect(avisou, isFalse);
    });

    test('no fim do login, a tela tem de ser da conta do Auth', () {
      expect(
        contaDaTelaConfere(uidDoAuth: 'b', uidDaSessao: 'b', uidDoPerfil: 'b'),
        isTrue,
      );
      // A logado, entrou B e a leitura de B falhou: falha.
      expect(
        contaDaTelaConfere(uidDoAuth: 'b', uidDaSessao: 'a', uidDoPerfil: 'a'),
        isFalse,
      );
      expect(
        contaDaTelaConfere(
          uidDoAuth: 'b',
          uidDaSessao: null,
          uidDoPerfil: null,
        ),
        isFalse,
      );
      expect(
        contaDaTelaConfere(uidDoAuth: 'b', uidDaSessao: 'b', uidDoPerfil: null),
        isFalse,
      );
      expect(
        contaDaTelaConfere(
          uidDoAuth: null,
          uidDaSessao: null,
          uidDoPerfil: null,
        ),
        isFalse,
      );
    });

    test('a restauração não desfaz um login que começou no meio', () {
      expect(
        restauracaoPodeSair(
          vezNoInicio: 0,
          vezAgora: 0,
          loginEmAndamento: false,
        ),
        isTrue,
      );
      expect(
        restauracaoPodeSair(
          vezNoInicio: 0,
          vezAgora: 1,
          loginEmAndamento: false,
        ),
        isFalse,
      );
      expect(
        restauracaoPodeSair(
          vezNoInicio: 1,
          vezAgora: 1,
          loginEmAndamento: true,
        ),
        isFalse,
      );
    });

    test('excluir: Auth em outra conta para antes de abrir a janela', () async {
      final auth = AuthGoogleFalsa()..uidNoAuth = 'outra';
      final passos = _PassosFalsos();
      final d = await excluirComGoogle(
        auth: auth,
        passos: passos,
        uidEsperado: 'g1',
      );
      expect(d.resultado, ResultadoDaExclusaoComGoogle.falhou);
      expect(d.frase, googleOutraConta);
      expect(auth.chamadas, isEmpty);
      expect(passos.chamadas, isEmpty);
    });
  });
}
