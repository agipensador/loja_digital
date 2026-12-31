// L23: "Receber por Pix" (lojista) e "Liberar recebimento" (painel-mestre).
// Sem Firebase: leitura e funções são trocadas por falsos.

import 'dart:async';

import 'package:app_loja_digital/admin/liberar_recebimento.dart';
import 'package:app_loja_digital/models/recebimento_pix.dart';
import 'package:app_loja_digital/models/staff_member.dart' show Perm;
import 'package:app_loja_digital/models/store_account.dart';
import 'package:app_loja_digital/models/tenant_manager.dart';
import 'package:app_loja_digital/models/user.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:app_loja_digital/screens/profile/profile_screen.dart';
import 'package:app_loja_digital/screens/recebimento/receber_por_pix_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

PixDaLojaGuardado _pix({
  bool liberado = false,
  String? por,
  DateTime? em,
  String chave = '12345678000195',
}) => PixDaLojaGuardado(
  tipo: 'cnpj',
  chave: chave,
  recebedor: 'ARMARINHOS DA JU',
  cidade: 'PORTO ALEGRE',
  whatsapp: '5551999998888',
  liberado: liberado,
  liberadoPor: por,
  liberadoEm: em,
);

class _Servico implements ServicoRecebimento {
  final guardados = <Map<String, String>>[];
  final liberados = <bool>[];
  final conferidos = <String?>[];
  Completer<void>? espera;
  Object? falha;
  bool segueLiberado = false;

  @override
  Future<bool> guardar(
    String storeId, {
    required String tipo,
    required String chave,
    required String recebedor,
    required String cidade,
    required String whatsapp,
  }) async {
    if (falha != null) throw falha!;
    guardados.add({
      'storeId': storeId,
      'tipo': tipo,
      'chave': chave,
      'recebedor': recebedor,
      'cidade': cidade,
      'whatsapp': whatsapp,
    });
    return segueLiberado;
  }

  @override
  Future<bool> liberar(
    String storeId, {
    required bool liberar,
    PixDaLojaGuardado? conferido,
  }) async {
    await espera?.future;
    if (falha != null) throw falha!;
    conferidos.add(conferido?.chave);
    liberados.add(liberar);
    return liberar;
  }
}

class _Usuario extends ChangeNotifier implements UserManager {
  _Usuario({required this.masterEnabled});
  @override
  final bool masterEnabled;
  @override
  bool get isLoggedIn => true;
  @override
  bool get adminEnabled => true;
  @override
  bool get emailVerified => true;
  @override
  bool get clienteDaLoja => true;
  @override
  bool get agoraNao => false;
  @override
  String get staffRoleLabel => 'Funcionário';
  @override
  bool can(Perm perm) => false;
  @override
  User? get user => User(
    id: 'ana',
    name: 'Ana',
    email: 'ana@loja.com',
    password: '',
    confirmPassword: '',
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Loja extends ChangeNotifier implements TenantManager {
  @override
  StoreAccount? get store => null;
  @override
  bool get isOwner => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void _alto(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  group('leitura do documento', () {
    test('sem chave é sem chave; aguardando, suspenso e liberado', () {
      expect(PixDaLojaGuardado.deMapa(null), isNull);
      expect(PixDaLojaGuardado.deMapa({'chave': ''}), isNull);
      expect(situacaoDe(null), SituacaoDoPix.semChave);
      final em = DateTime(2026, 12, 20, 15);
      final lib =
          PixDaLojaGuardado.deMapa({
            'tipo': 'aleatoria',
            'chave': 'abc',
            'liberado': true,
            'liberadoPor': 'adm',
            'liberadoEm': Timestamp.fromDate(em),
          })!;
      expect(lib.situacao, SituacaoDoPix.liberado);
      expect(fraseDaSituacao(lib), 'Liberado em 20/12');
      expect(_pix().situacao, SituacaoDoPix.aguardando);
      expect(_pix(por: 'adm').situacao, SituacaoDoPix.suspenso);
      expect(rotuloNoPainel(SituacaoDoPix.semChave), 'sem chave');
      expect(rotuloNoPainel(SituacaoDoPix.aguardando), 'aguardando');
      expect(rotuloNoPainel(SituacaoDoPix.liberado), 'liberado');
    });

    test('recusa: frase do servidor só nos códigos com frase', () {
      expect(
        fraseDaRecusa('invalid-argument', 'Chave inválida.'),
        'Chave inválida.',
      );
      expect(fraseDaRecusa('permission-denied', 'Só o dono.'), 'Só o dono.');
      expect(
        fraseDaRecusa('internal', 'stack trace'),
        FirebaseRecebimento.frasePadrao,
      );
      expect(
        fraseDaRecusa('invalid-argument', null),
        FirebaseRecebimento.frasePadrao,
      );
    });
  });

  group('leitura só do servidor', () {
    test('ignora o cache (antigo ou vazio) e entrega o do servidor', () async {
      final vistos = <String?>[];
      await Stream.fromIterable([
        const LeituraDoPix(null, doCache: true),
        LeituraDoPix(_pix(chave: 'antiga'), doCache: true),
        LeituraDoPix(_pix(chave: 'nova'), doCache: false),
        LeituraDoPix(_pix(chave: 'nova'), doCache: true),
      ]).soDoServidor().forEach((p) => vistos.add(p?.chave));
      expect(vistos, ['nova']);
    });

    testWidgets('sem rede avisa; quando a rede volta, a tela se acerta', (
      tester,
    ) async {
      _alto(tester);
      final banco = StreamController<LeituraDoPix>();
      addTearDown(banco.close);
      await tester.pumpWidget(
        MaterialApp(
          home: ReceberPorPixScreen(
            storeId: 'loja_ju',
            ler: (_) => banco.stream.soDoServidor(),
            servico: _Servico(),
          ),
        ),
      );
      banco.add(const LeituraDoPix(null, doCache: true));
      await tester.pump();
      expect(find.text(textoSemChave), findsNothing);
      await tester.pump(const Duration(seconds: 13));
      await tester.pump();
      expect(find.text(FirebaseRecebimento.frasePadrao), findsOneWidget);
      expect(find.byKey(const ValueKey('salvar-pix')), findsNothing);
      banco.add(LeituraDoPix(_pix(), doCache: false));
      await tester.pumpAndSettle();
      expect(find.text(textoAguardandoLiberacao), findsOneWidget);
    });

    test('só a recusa da regra diz "só o dono"', () {
      expect(
        fraseDoErroDeLeitura(
          FirebaseException(plugin: 'x', code: 'permission-denied'),
        ),
        textoSoDonoVePix,
      );
      expect(
        fraseDoErroDeLeitura(FirebaseException(plugin: 'x', code: 'internal')),
        FirebaseRecebimento.frasePadrao,
      );
    });

    test('ao liberar vai o Pix conferido; ao suspender, não', () {
      expect(pedidoDeLiberacao('aal', liberar: true, conferido: _pix()), {
        'storeId': 'aal',
        'liberar': true,
        'conferido': {
          'tipo': 'cnpj',
          'chave': '12345678000195',
          'recebedor': 'ARMARINHOS DA JU',
        },
      });
      expect(pedidoDeLiberacao('aal', liberar: false), {
        'storeId': 'aal',
        'liberar': false,
      });
    });
  });

  group('item no perfil', () {
    for (final dono in [true, false]) {
      testWidgets(dono ? 'dono e sócio veem' : 'funcionário não vê', (
        tester,
      ) async {
        _alto(tester);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<UserManager>(
                create: (_) => _Usuario(masterEnabled: dono),
              ),
              ChangeNotifierProvider<TenantManager>(create: (_) => _Loja()),
            ],
            child: const MaterialApp(home: ProfileScreen()),
          ),
        );
        await tester.pump();
        expect(find.text('Administração'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('receber-por-pix')),
          dono ? findsOneWidget : findsNothing,
        );
      });
    }
  });

  group('tela "Receber por Pix"', () {
    String campo(WidgetTester tester, String nome) =>
        tester.widget<TextField>(find.byKey(ValueKey(nome))).controller!.text;

    Widget tela(Stream<PixDaLojaGuardado?> leitura, _Servico s) => MaterialApp(
      home: ReceberPorPixScreen(
        storeId: 'loja_ju',
        ler: (_) => leitura,
        servico: s,
      ),
    );

    testWidgets('sem chave: avisos fixos, salva pela função', (tester) async {
      _alto(tester);
      final s = _Servico();
      await tester.pumpWidget(tela(Stream.value(null), s));
      await tester.pumpAndSettle();
      expect(find.text(textoSemChave), findsOneWidget);
      expect(find.text(textoAvisoChavePublica), findsOneWidget);
      expect(find.text(textoAvisoTrocarChave), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('chave')), ' abc-123 ');
      await tester.enterText(find.byKey(const ValueKey('recebedor')), 'JU');
      await tester.enterText(find.byKey(const ValueKey('cidade')), 'POA');
      await tester.enterText(
        find.byKey(const ValueKey('whatsapp')),
        '(51) 99999-8888',
      );
      await tester.tap(find.byKey(const ValueKey('salvar-pix')));
      await tester.pumpAndSettle();
      expect(s.guardados.single, {
        'storeId': 'loja_ju',
        'tipo': 'aleatoria',
        'chave': 'abc-123',
        'recebedor': 'JU',
        'cidade': 'POA',
        'whatsapp': '(51) 99999-8888',
      });
      expect(find.text('Salvo. $textoAguardandoLiberacao.'), findsOneWidget);
    });

    testWidgets('aguardando e suspenso mostram a situação', (tester) async {
      _alto(tester);
      final leitura = StreamController<PixDaLojaGuardado?>();
      addTearDown(leitura.close);
      await tester.pumpWidget(tela(leitura.stream, _Servico()));
      leitura.add(_pix());
      await tester.pumpAndSettle();
      expect(find.text(textoAguardandoLiberacao), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('chave')))
            .controller!
            .text,
        '12345678000195',
      );

      // O painel suspende com a tela aberta: a situação acompanha.
      leitura.add(_pix(por: 'adm'));
      await tester.pumpAndSettle();
      expect(find.text(textoSuspenso), findsOneWidget);
    });

    testWidgets('o sócio troca a chave com a tela aberta: o campo não '
        'editado acompanha, o editado fica', (tester) async {
      _alto(tester);
      final leitura = StreamController<PixDaLojaGuardado?>();
      addTearDown(leitura.close);
      final s = _Servico()..segueLiberado = true;
      await tester.pumpWidget(tela(leitura.stream, s));
      leitura.add(_pix(liberado: true, por: 'adm', chave: 'A'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('cidade')), 'CANOAS');
      leitura.add(_pix(liberado: true, por: 'adm', chave: 'B'));
      await tester.pumpAndSettle();
      expect(campo(tester, 'chave'), 'B');
      expect(campo(tester, 'cidade'), 'CANOAS');
      expect(find.text(textoAvisoTrocarChave), findsNothing);
      await tester.tap(find.byKey(const ValueKey('salvar-pix')));
      await tester.pumpAndSettle();
      expect(s.guardados.single['chave'], 'B');
      expect(s.guardados.single['cidade'], 'CANOAS');
      expect(tester.takeException(), isNull);
    });

    testWidgets('chave digitada pela metade: tipo e chave não se separam', (
      tester,
    ) async {
      _alto(tester);
      final leitura = StreamController<PixDaLojaGuardado?>();
      addTearDown(leitura.close);
      final s = _Servico();
      await tester.pumpWidget(tela(leitura.stream, s));
      leitura.add(null);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('chave')), 'abc');
      leitura.add(_pix());
      await tester.pumpAndSettle();
      expect(campo(tester, 'chave'), 'abc');
      expect(campo(tester, 'recebedor'), 'ARMARINHOS DA JU');
      await tester.tap(find.byKey(const ValueKey('salvar-pix')));
      await tester.pumpAndSettle();
      expect(s.guardados.single['tipo'], 'aleatoria');
    });

    testWidgets('depois de salvar, o campo mostra o que o servidor gravou', (
      tester,
    ) async {
      _alto(tester);
      final leitura = StreamController<PixDaLojaGuardado?>();
      addTearDown(leitura.close);
      await tester.pumpWidget(tela(leitura.stream, _Servico()));
      leitura.add(_pix());
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('chave')), 'ABC');
      await tester.tap(find.byKey(const ValueKey('salvar-pix')));
      await tester.pumpAndSettle();
      leitura.add(_pix(chave: 'abc'));
      await tester.pumpAndSettle();
      expect(campo(tester, 'chave'), 'abc');
    });

    testWidgets('suspenso e salva sem trocar o Pix: diz que segue suspenso', (
      tester,
    ) async {
      _alto(tester);
      await tester.pumpWidget(tela(Stream.value(_pix(por: 'adm')), _Servico()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('salvar-pix')));
      await tester.pumpAndSettle();
      expect(find.text('Salvo. $textoSuspenso.'), findsOneWidget);
    });

    testWidgets('liberado: data; trocar a chave avisa que suspende', (
      tester,
    ) async {
      _alto(tester);
      await tester.pumpWidget(
        tela(
          Stream.value(
            _pix(liberado: true, por: 'adm', em: DateTime(2026, 12, 20, 15)),
          ),
          _Servico(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Liberado em 20/12'), findsOneWidget);
      expect(find.text(textoAvisoTrocarChave), findsNothing);

      // WhatsApp e cidade não suspendem.
      await tester.enterText(find.byKey(const ValueKey('cidade')), 'CANOAS');
      await tester.pump();
      expect(find.text(textoAvisoTrocarChave), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('chave')), 'outra');
      await tester.pump();
      expect(find.text(textoAvisoTrocarChave), findsOneWidget);
    });

    testWidgets('recusa da função vira frase; sem rede, frase padrão', (
      tester,
    ) async {
      _alto(tester);
      final s =
          _Servico()
            ..falha = const FalhaNoRecebimento(
              'Chave Pix inválida para o tipo escolhido. Confira os números.',
            );
      await tester.pumpWidget(tela(Stream.value(_pix()), s));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('salvar-pix')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Chave Pix inválida para o tipo escolhido. Confira os números.',
        ),
        findsOneWidget,
      );

      s.falha = TimeoutException('x');
      await tester.tap(find.byKey(const ValueKey('salvar-pix')));
      await tester.pumpAndSettle();
      expect(find.text(FirebaseRecebimento.frasePadrao), findsOneWidget);
    });

    testWidgets('quem não é dono nem sócio: a regra nega e a tela diz', (
      tester,
    ) async {
      _alto(tester);
      await tester.pumpWidget(
        tela(
          Stream.error(
            FirebaseException(plugin: 'x', code: 'permission-denied'),
          ),
          _Servico(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(textoSoDonoVePix), findsOneWidget);
      expect(find.byKey(const ValueKey('salvar-pix')), findsNothing);
    });
  });

  group('painel-mestre', () {
    Future<void> abrir(
      WidgetTester tester,
      Stream<PixDaLojaGuardado?> leitura,
      _Servico s,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed:
                        () => showDialog<void>(
                          context: context,
                          builder:
                              (_) => LiberarRecebimentoDialog(
                                storeId: 'loja_ju',
                                nome: 'AAL',
                                ler: (_) => leitura,
                                servico: s,
                              ),
                        ),
                    child: const Text('abrir'),
                  ),
                ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
    }

    testWidgets('liberar mostra chave, recebedor e WhatsApp e libera', (
      tester,
    ) async {
      _alto(tester);
      final s = _Servico();
      await abrir(tester, Stream.value(_pix()), s);
      expect(find.text('Chave: 12345678000195'), findsOneWidget);
      expect(find.text('Recebedor: ARMARINHOS DA JU'), findsOneWidget);
      expect(find.text('WhatsApp: 5551999998888'), findsOneWidget);
      expect(find.text('Tipo: CNPJ'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('liberar-pix')));
      await tester.pumpAndSettle();
      expect(s.liberados, [true]);
      expect(s.conferidos, ['12345678000195']);
      expect(find.text('AAL: recebimento liberado.'), findsOneWidget);
    });

    testWidgets('a loja troca a chave com o diálogo aberto: avisa e pede '
        'para conferir de novo', (tester) async {
      _alto(tester);
      final s = _Servico();
      final leitura = StreamController<PixDaLojaGuardado?>();
      addTearDown(leitura.close);
      leitura.add(_pix(chave: 'A'));
      await abrir(tester, leitura.stream, s);
      leitura.add(_pix(chave: 'B'));
      await tester.pumpAndSettle();
      expect(find.text(textoPixMudou), findsOneWidget);
      expect(find.byKey(const ValueKey('liberar-pix')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('conferi-pix-novo')));
      await tester.pumpAndSettle();
      expect(find.text(textoPixMudou), findsNothing);
      await tester.tap(find.byKey(const ValueKey('liberar-pix')));
      await tester.pumpAndSettle();
      expect(s.conferidos, ['B']);
    });

    testWidgets('tocar fora enquanto libera não fecha: a recusa aparece', (
      tester,
    ) async {
      _alto(tester);
      final s = _Servico()..espera = Completer<void>();
      await abrir(tester, Stream.value(_pix()), s);
      await tester.tap(find.byKey(const ValueKey('liberar-pix')));
      await tester.pump();
      await tester.tapAt(const Offset(5, 5));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Liberando...'), findsOneWidget);
      s.falha = const FalhaNoRecebimento('Recusado.');
      s.espera!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Recusado.'), findsOneWidget);
    });

    testWidgets('sem chave: não libera', (tester) async {
      _alto(tester);
      await abrir(tester, Stream.value(null), _Servico());
      expect(find.text(textoSemChave), findsOneWidget);
      expect(
        tester
            .widget<ElevatedButton>(find.byKey(const ValueKey('liberar-pix')))
            .onPressed,
        isNull,
      );
    });

    testWidgets('recusa ao liberar vira frase', (tester) async {
      _alto(tester);
      final s =
          _Servico()
            ..falha = const FalhaNoRecebimento(
              'Só o painel da plataforma libera o recebimento.',
            );
      await abrir(tester, Stream.value(_pix()), s);
      await tester.tap(find.byKey(const ValueKey('liberar-pix')));
      await tester.pumpAndSettle();
      expect(
        find.text('Só o painel da plataforma libera o recebimento.'),
        findsOneWidget,
      );
    });

    testWidgets('suspender pergunta antes e desliga', (tester) async {
      _alto(tester);
      final s = _Servico();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed:
                        () => suspenderRecebimento(
                          context,
                          storeId: 'loja_ju',
                          nome: 'AAL',
                          servico: s,
                        ),
                    child: const Text('abrir'),
                  ),
                ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Suspender o recebimento de AAL?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('suspender-pix-ok')));
      await tester.pumpAndSettle();
      expect(s.liberados, [false]);
      expect(find.text('AAL: recebimento suspenso.'), findsOneWidget);
    });

    testWidgets('coluna Pix: rótulo e data', (tester) async {
      _alto(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ColunaPix(
              storeId: 'loja_ju',
              ler:
                  (_) => Stream.value(
                    _pix(
                      liberado: true,
                      por: 'a',
                      em: DateTime(2026, 12, 20, 15),
                    ),
                  ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('liberado\n20/12'), findsOneWidget);
    });
  });
}
