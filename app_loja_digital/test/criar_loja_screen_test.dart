// L8: "Criar minha loja" — conta, confirmação do e-mail, nome e endereço, e
// a resposta da `criarLoja`, com um serviço falso no lugar do Firebase.
import 'dart:async';

import 'package:app_loja_digital/common/botao_google.dart';
import 'package:app_loja_digital/l10n/app_localizations.dart';
import 'package:app_loja_digital/models/entrar_com_google.dart' as g;
import 'package:app_loja_digital/screens/start_store/criar_loja_screen.dart';
import 'package:app_loja_digital/screens/start_store/start_store_screen.dart';
import 'package:app_loja_digital/services/criacao_de_loja.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'falsos_google.dart';

class _Falso implements CriacaoDeLoja {
  _Falso({this.conta});

  ContaDoLojista? conta;
  bool confirmaAoConferir = false;
  FalhaNaCriacao? falhaNaConta;
  FalhaNaCriacao? falhaNaLoja;

  /// Segura a `criarLoja` para testar o toque duplo.
  Completer<void>? segurarLoja;

  final List<String> chamadas = [];
  final List<Map<String, String>> lojasPedidas = [];

  /// L32: o Google de verdade (a lógica), com autenticação e perfil falsos.
  bool google = false;
  final AuthGoogleFalsa authGoogle = AuthGoogleFalsa();
  final PerfilFalso perfilGoogle = PerfilFalso();

  @override
  bool get googleDisponivel => google;

  @override
  Future<ContaDoLojista?> entrarComGoogle({
    required Future<bool> Function() pedirAceite,
  }) async {
    chamadas.add('google');
    final d = await g.entrarComGoogle(
      auth: authGoogle,
      perfil: perfilGoogle,
      pedirAceite: pedirAceite,
    );
    switch (d.resultado) {
      case g.ResultadoDoGoogle.entrou:
        return conta = ContaDoLojista(
          email: d.conta!.email,
          emailConfirmado: true,
        );
      case g.ResultadoDoGoogle.cancelado:
      case g.ResultadoDoGoogle.recusouTermos:
        return null;
      case g.ResultadoDoGoogle.falhou:
        throw FalhaNaCriacao(MotivoDaFalha.google, fraseDoGoogle: d.frase);
    }
  }

  @override
  Future<ContaDoLojista?> contaAtual() async => conta;

  @override
  Future<ContaDoLojista> criarConta({
    required String nome,
    required String email,
    required String senha,
  }) async {
    chamadas.add('criarConta:$nome:$email');
    if (falhaNaConta != null) throw falhaNaConta!;
    return conta = ContaDoLojista(email: email, emailConfirmado: false);
  }

  @override
  Future<ContaDoLojista> entrar({
    required String email,
    required String senha,
  }) async {
    chamadas.add('entrar:$email');
    if (falhaNaConta != null) throw falhaNaConta!;
    return conta = ContaDoLojista(email: email, emailConfirmado: true);
  }

  @override
  Future<void> reenviarConfirmacao() async => chamadas.add('reenviar');

  @override
  Future<ContaDoLojista?> conferirConfirmacao() async {
    chamadas.add('conferir');
    if (confirmaAoConferir && conta != null) {
      conta = ContaDoLojista(email: conta!.email, emailConfirmado: true);
    }
    return conta;
  }

  @override
  Future<void> sair() async {
    chamadas.add('sair');
    conta = null;
  }

  @override
  Future<LojaCriada> criarLoja({
    required String nome,
    required String slug,
  }) async {
    lojasPedidas.add({'nome': nome, 'slug': slug});
    if (segurarLoja != null) await segurarLoja!.future;
    if (falhaNaLoja != null) throw falhaNaLoja!;
    return LojaCriada(slug: slug, nome: nome);
  }
}

const textoBotaoGoogleTela = g.textoBotaoGoogle;

const _confirmada = ContaDoLojista(email: 'ju@x.com', emailConfirmado: true);
const _naoConfirmada = ContaDoLojista(
  email: 'ju@x.com',
  emailConfirmado: false,
);

void main() {
  late List<String> abertos;

  late int trocasDeConta;

  setUp(() {
    abertos = [];
    trocasDeConta = 0;
  });

  Future<void> abrirTela(WidgetTester tester, _Falso falso) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('pt'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: CriarLojaScreen(
          servico: falso,
          abrir: abertos.add,
          aoTrocarConta: () => trocasDeConta++,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder campo(String rotulo) => find.widgetWithText(TextField, rotulo);

  FilledButton botao(WidgetTester tester, String texto) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, texto));

  group('sem login', () {
    testWidgets('cria a conta só com o aceite e vai confirmar o e-mail', (
      tester,
    ) async {
      final falso = _Falso();
      await abrirTela(tester, falso);

      expect(find.text('Primeiro, a sua conta'), findsOneWidget);
      await tester.enterText(campo('Seu nome'), 'Ju');
      await tester.enterText(campo('E-mail'), 'ju@x.com');
      await tester.enterText(campo('Senha'), '123456');
      expect(botao(tester, 'Criar conta').onPressed, isNull);

      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.text('Criar conta'));
      await tester.pumpAndSettle();

      expect(falso.chamadas, ['criarConta:Ju:ju@x.com']);
      expect(find.text('Confirme o seu e-mail'), findsOneWidget);
      expect(find.textContaining('ju@x.com'), findsOneWidget);
    });

    testWidgets('já tem conta: entra e, confirmada, vai aos dados da loja', (
      tester,
    ) async {
      final falso = _Falso();
      await abrirTela(tester, falso);

      await tester.tap(find.text('Já tenho conta'));
      await tester.pump();
      expect(campo('Seu nome'), findsNothing);
      await tester.enterText(campo('E-mail'), 'ju@x.com');
      await tester.enterText(campo('Senha'), '123456');
      await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
      await tester.pumpAndSettle();

      expect(falso.chamadas, ['entrar:ju@x.com']);
      expect(find.text('Sua loja'), findsOneWidget);
    });

    testWidgets('e-mail já usado: diz para entrar', (tester) async {
      final falso =
          _Falso()
            ..falhaNaConta = const FalhaNaCriacao(MotivoDaFalha.emailEmUso);
      await abrirTela(tester, falso);

      await tester.enterText(campo('Seu nome'), 'Ju');
      await tester.enterText(campo('E-mail'), 'ju@x.com');
      await tester.enterText(campo('Senha'), '123456');
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.text('Criar conta'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Já existe conta com este e-mail'), findsOne);
      expect(find.text('Primeiro, a sua conta'), findsOneWidget);
    });
  });

  group('e-mail não confirmado', () {
    testWidgets('"Já confirmei" sem ter confirmado avisa e fica', (
      tester,
    ) async {
      final falso = _Falso(conta: _naoConfirmada);
      await abrirTela(tester, falso);

      await tester.tap(find.text('Já confirmei'));
      await tester.pumpAndSettle();

      expect(falso.chamadas, ['conferir']);
      expect(find.textContaining('ainda não foi confirmado'), findsOneWidget);
      expect(find.text('Confirme o seu e-mail'), findsOneWidget);
    });

    testWidgets('"Já confirmei" depois de confirmar vai aos dados', (
      tester,
    ) async {
      final falso = _Falso(conta: _naoConfirmada)..confirmaAoConferir = true;
      await abrirTela(tester, falso);

      await tester.tap(find.text('Já confirmei'));
      await tester.pumpAndSettle();

      expect(find.text('Sua loja'), findsOneWidget);
    });

    testWidgets('"Reenviar o link" manda de novo e avisa', (tester) async {
      final falso = _Falso(conta: _naoConfirmada);
      await abrirTela(tester, falso);

      await tester.tap(find.text('Reenviar o link'));
      await tester.pump();

      expect(falso.chamadas, ['reenviar']);
      expect(find.text('Mandamos o link de novo.'), findsOneWidget);
    });

    testWidgets('"Usar outra conta" sai e volta à conta', (tester) async {
      final falso = _Falso(conta: _naoConfirmada);
      await abrirTela(tester, falso);

      await tester.tap(find.text('Usar outra conta'));
      await tester.pumpAndSettle();

      expect(falso.chamadas, ['sair']);
      expect(find.text('Primeiro, a sua conta'), findsOneWidget);
    });
  });

  group('nome e endereço', () {
    testWidgets('o endereço acompanha o nome; criou: abre a loja', (
      tester,
    ) async {
      final falso = _Falso(conta: _confirmada);
      await abrirTela(tester, falso);

      await tester.enterText(campo('Nome da loja'), 'Doces da Jú');
      await tester.pump();
      expect(find.text('doces_da_ju'), findsOneWidget);
      expect(
        find.text('Sua loja vai ficar em lojas.inforizz.com/doces_da_ju'),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Criar minha loja'));
      await tester.pumpAndSettle();

      expect(falso.lojasPedidas, [
        {'nome': 'Doces da Jú', 'slug': 'doces_da_ju'},
      ]);
      expect(abertos, ['/doces_da_ju#/primeiros_passos']);
      expect(find.text('Sua loja está pronta'), findsOneWidget);
    });

    testWidgets('endereço mexido à mão não muda mais com o nome', (
      tester,
    ) async {
      final falso = _Falso(conta: _confirmada);
      await abrirTela(tester, falso);

      await tester.enterText(campo('Nome da loja'), 'Doces');
      await tester.enterText(campo('Endereço da loja'), 'meus_doces');
      await tester.enterText(campo('Nome da loja'), 'Doces da Jú');
      await tester.pump();

      expect(find.text('meus_doces'), findsOneWidget);
    });

    testWidgets('endereço fora do formato não chama o servidor', (
      tester,
    ) async {
      final falso = _Falso(conta: _confirmada);
      await abrirTela(tester, falso);

      await tester.enterText(campo('Nome da loja'), 'Doces');
      await tester.enterText(campo('Endereço da loja'), 'Doces-Ju');
      await tester.tap(find.widgetWithText(FilledButton, 'Criar minha loja'));
      await tester.pumpAndSettle();

      expect(falso.lojasPedidas, isEmpty);
      expect(find.textContaining('Comece com letra'), findsOneWidget);
    });

    testWidgets('sem nome não chama o servidor', (tester) async {
      final falso = _Falso(conta: _confirmada);
      await abrirTela(tester, falso);

      await tester.tap(find.widgetWithText(FilledButton, 'Criar minha loja'));
      await tester.pumpAndSettle();

      expect(falso.lojasPedidas, isEmpty);
      expect(find.text('Dê um nome para a loja.'), findsOneWidget);
    });

    testWidgets('endereço ocupado: a frase do servidor sob o campo', (
      tester,
    ) async {
      final falso = _Falso(conta: _confirmada)
        ..falhaNaLoja = const FalhaNaCriacao(
          MotivoDaFalha.servidor,
          fraseDoServidor: 'Este endereço já é de outra loja. Escolha outro.',
          motivoDoServidor: 'slug_ocupado',
        );
      await abrirTela(tester, falso);

      await tester.enterText(campo('Nome da loja'), 'Doces da Jú');
      await tester.tap(find.widgetWithText(FilledButton, 'Criar minha loja'));
      await tester.pumpAndSettle();

      final decoracao =
          tester.widget<TextField>(campo('Endereço da loja')).decoration!;
      expect(
        decoracao.errorText,
        'Este endereço já é de outra loja. Escolha outro.',
      );
      expect(abertos, isEmpty);
    });

    testWidgets('servidor recusa a conta: mostra a frase dele', (tester) async {
      final falso = _Falso(conta: _confirmada)
        ..falhaNaLoja = const FalhaNaCriacao(
          MotivoDaFalha.servidor,
          fraseDoServidor: 'Esta conta já criou uma loja.',
          motivoDoServidor: 'ja_tem_loja',
        );
      await abrirTela(tester, falso);

      await tester.enterText(campo('Nome da loja'), 'Doces');
      await tester.tap(find.widgetWithText(FilledButton, 'Criar minha loja'));
      await tester.pumpAndSettle();

      expect(find.text('Esta conta já criou uma loja.'), findsOneWidget);
    });

    testWidgets('servidor diz que o e-mail não está confirmado: volta lá', (
      tester,
    ) async {
      final falso = _Falso(conta: _confirmada)
        ..falhaNaLoja = const FalhaNaCriacao(
          MotivoDaFalha.servidor,
          fraseDoServidor: 'Confirme o seu e-mail antes de criar a loja.',
          motivoDoServidor: 'email_nao_confirmado',
        );
      await abrirTela(tester, falso);

      await tester.enterText(campo('Nome da loja'), 'Doces');
      await tester.tap(find.widgetWithText(FilledButton, 'Criar minha loja'));
      await tester.pumpAndSettle();

      expect(find.text('Confirme o seu e-mail'), findsOneWidget);
      expect(
        find.text('Confirme o seu e-mail antes de criar a loja.'),
        findsOneWidget,
      );
    });

    testWidgets('sem internet: avisa e deixa tentar de novo', (tester) async {
      final falso = _Falso(conta: _confirmada)
        ..falhaNaLoja = const FalhaNaCriacao(MotivoDaFalha.semInternet);
      await abrirTela(tester, falso);

      await tester.enterText(campo('Nome da loja'), 'Doces');
      await tester.tap(find.widgetWithText(FilledButton, 'Criar minha loja'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Sem conexão'), findsOneWidget);
      expect(botao(tester, 'Criar minha loja').onPressed, isNotNull);
    });

    testWidgets('toque duplo em "Criar" chama o servidor uma vez só', (
      tester,
    ) async {
      final falso = _Falso(conta: _confirmada)..segurarLoja = Completer();
      await abrirTela(tester, falso);

      await tester.enterText(campo('Nome da loja'), 'Doces');
      final criar = find.widgetWithText(FilledButton, 'Criar minha loja');
      await tester.tap(criar);
      await tester.pump();
      // Travado: o botão mostra o carregando e não aceita outro toque.
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(FilledButton));
      await tester.pump();

      falso.segurarLoja!.complete();
      await tester.pumpAndSettle();
      expect(falso.lojasPedidas, hasLength(1));
    });
  });

  testWidgets('campo vazio não chama o servidor', (tester) async {
    final falso = _Falso();
    await abrirTela(tester, falso);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();

    await tester.tap(find.text('Criar conta'));
    await tester.pump();
    expect(find.text('Preencha o e-mail e a senha.'), findsOneWidget);

    await tester.enterText(campo('E-mail'), 'ju@x.com');
    await tester.enterText(campo('Senha'), '123456');
    await tester.tap(find.text('Criar conta'));
    await tester.pump();
    expect(find.text('Diga o seu nome.'), findsOneWidget);
    expect(falso.chamadas, isEmpty);
  });

  testWidgets('entrar e sair avisam a loja que a conta mudou', (tester) async {
    final falso = _Falso();
    await abrirTela(tester, falso);

    await tester.tap(find.text('Já tenho conta'));
    await tester.pump();
    await tester.enterText(campo('E-mail'), 'ju@x.com');
    await tester.enterText(campo('Senha'), '123456');
    await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
    await tester.pumpAndSettle();
    expect(trocasDeConta, 1);

    await tester.tap(find.text('Usar outra conta'));
    await tester.pumpAndSettle();
    expect(trocasDeConta, 2);
  });

  testWidgets('conta que já tem loja: a frase e o botão de abrir a dela', (
    tester,
  ) async {
    final falso = _Falso(conta: _confirmada)
      ..falhaNaLoja = const FalhaNaCriacao(
        MotivoDaFalha.servidor,
        fraseDoServidor: 'Esta conta já criou uma loja.',
        motivoDoServidor: 'ja_tem_loja',
        slugDaMinhaLoja: 'doces_da_ju',
      );
    await abrirTela(tester, falso);

    await tester.enterText(campo('Nome da loja'), 'Outra');
    await tester.tap(find.widgetWithText(FilledButton, 'Criar minha loja'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Abrir minha loja'));

    expect(abertos, ['/doces_da_ju#/primeiros_passos']);
  });

  testWidgets('"Prefiro que a InfoRizz monte" abre o pedido pelo WhatsApp', (
    tester,
  ) async {
    await abrirTela(tester, _Falso());

    await tester.tap(find.text('Prefiro que a InfoRizz monte'));
    await tester.pumpAndSettle();

    expect(find.byType(StartStoreScreen), findsOneWidget);
  });

  group('erros do Firebase viram motivo', () {
    test('login', () {
      expect(
        falhaDoLogin('network-request-failed').motivo,
        MotivoDaFalha.semInternet,
      );
      expect(
        falhaDoLogin('email-already-in-use').motivo,
        MotivoDaFalha.emailEmUso,
      );
      expect(falhaDoLogin('weak-password').motivo, MotivoDaFalha.senhaFraca);
      expect(
        falhaDoLogin('invalid-credential').motivo,
        MotivoDaFalha.loginInvalido,
      );
      expect(falhaDoLogin('qualquer').motivo, MotivoDaFalha.desconhecido);
    });

    test('criarLoja: com motivo, a frase do servidor', () {
      final f = falhaDaFuncao(
        'already-exists',
        'Este endereço já é de outra.',
        {'motivo': 'slug_ocupado'},
      );
      expect(f.motivo, MotivoDaFalha.servidor);
      expect(f.fraseDoServidor, 'Este endereço já é de outra.');
      expect(f.doEndereco, isTrue);
    });

    test('criarLoja: sem motivo, sem frase técnica na tela', () {
      expect(
        falhaDaFuncao('unavailable', 'XMLHttpRequest error', null).motivo,
        MotivoDaFalha.semInternet,
      );
      // No web, sem rede, o SDK devolve `internal` / "internal" sem detalhe.
      final f = falhaDaFuncao('internal', 'internal', null);
      expect(f.motivo, MotivoDaFalha.semInternet);
      expect(f.fraseDoServidor, isNull);
      final outro = falhaDaFuncao('permission-denied', 'x', null);
      expect(outro.motivo, MotivoDaFalha.desconhecido);
      expect(outro.fraseDoServidor, isNull);
    });
  });

  group('entrar com Google (L32)', () {
    testWidgets('fora do site o botão não aparece', (tester) async {
      await abrirTela(tester, _Falso());
      expect(find.text(textoBotaoGoogleTela), findsNothing);
    });

    testWidgets('conta nova: aceite, perfil gravado e vai para a loja', (
      tester,
    ) async {
      final falso = _Falso()..google = true;
      await abrirTela(tester, falso);

      await tester.tap(find.text(textoBotaoGoogleTela));
      // O botão de baixo gira enquanto a pergunta está aberta.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(aceiteTitulo), findsOneWidget);
      expect(falso.perfilGoogle.perfis, isEmpty);

      await tester.tap(find.byType(Checkbox).last);
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, aceiteContinuar));
      await tester.pumpAndSettle();

      expect(find.text('Sua loja'), findsOneWidget);
      expect(trocasDeConta, 1);
      expect(
        falso.perfilGoogle.perfis['g1']?['acceptedTermsVersion'],
        isNotNull,
      );
    });

    testWidgets('caixa do aceite já marcada: não pergunta de novo', (
      tester,
    ) async {
      final falso = _Falso()..google = true;
      await abrirTela(tester, falso);
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.text(textoBotaoGoogleTela));
      await tester.pumpAndSettle();
      expect(find.text(aceiteTitulo), findsNothing);
      expect(find.text('Sua loja'), findsOneWidget);
    });

    testWidgets('recusou o aceite: fica na conta, conta nova apagada', (
      tester,
    ) async {
      final falso = _Falso()..google = true;
      await abrirTela(tester, falso);
      await tester.tap(find.text(textoBotaoGoogleTela));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text(aceiteCancelar));
      await tester.pumpAndSettle();

      expect(find.text('Primeiro, a sua conta'), findsOneWidget);
      expect(falso.authGoogle.chamadas, ['entrar', 'apagarConta:g1', 'sair']);
      expect(falso.perfilGoogle.perfis, isEmpty);
      expect(trocasDeConta, 0);
    });

    testWidgets('janela fechada: nada muda e nada aparece', (tester) async {
      final falso = _Falso()..google = true;
      falso.authGoogle.falhaAoEntrar = 'popup-closed-by-user';
      await abrirTela(tester, falso);
      await tester.tap(find.text(textoBotaoGoogleTela));
      await tester.pumpAndSettle();
      expect(find.text('Primeiro, a sua conta'), findsOneWidget);
      expect(find.text(g.googleErro), findsNothing);
      expect(find.text(g.googleJanelaBloqueada), findsNothing);
    });

    testWidgets('janela bloqueada: a frase em português', (tester) async {
      final falso = _Falso()..google = true;
      falso.authGoogle.falhaAoEntrar = 'popup-blocked';
      await abrirTela(tester, falso);
      await tester.tap(find.text(textoBotaoGoogleTela));
      await tester.pumpAndSettle();
      expect(find.text(g.googleJanelaBloqueada), findsOneWidget);
    });

    testWidgets('janela aberta: os botões travam (sem toque duplo)', (
      tester,
    ) async {
      final falso = _Falso()..google = true;
      falso.authGoogle.segurarJanela = Completer<void>();
      await abrirTela(tester, falso);
      await tester.tap(find.text(textoBotaoGoogleTela));
      await tester.pump();
      await tester.tap(find.text(textoBotaoGoogleTela), warnIfMissed: false);
      await tester.pump();
      final b = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, textoBotaoGoogleTela),
      );
      expect(b.onPressed, isNull);
      expect(falso.chamadas.where((c) => c == 'google'), hasLength(1));
      falso.authGoogle.falhaAoEntrar = 'popup-closed-by-user';
      falso.authGoogle.segurarJanela!.complete();
      await tester.pumpAndSettle();
    });
  });
}
