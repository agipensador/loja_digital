// L23: "Receber por Pix" (lojista) e "Liberar recebimento" (painel-mestre).
// Sem Firebase: leitura e funções são trocadas por falsos.

import 'dart:async';

import 'package:app_loja_digital/admin/liberar_recebimento.dart';
import 'package:app_loja_digital/models/recebimento_pix.dart';
import 'package:app_loja_digital/screens/recebimento/receber_por_pix_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
  Future<bool> liberar(String storeId, {required bool liberar}) async {
    if (falha != null) throw falha!;
    liberados.add(liberar);
    return liberar;
  }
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

  group('tela "Receber por Pix"', () {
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
        tela(Stream.error(Exception('permission-denied')), _Servico()),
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
      expect(find.text('AAL: recebimento liberado.'), findsOneWidget);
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
