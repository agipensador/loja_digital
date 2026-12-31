// L25: painel de pedidos — "Aguardando pagamento" primeiro, confirmar o Pix
// e cancelar devolvendo o estoque. Lógica pura e telas, sem Firebase.

import 'package:app_loja_digital/helpers/br_format.dart';
import 'package:app_loja_digital/models/acoes_do_pedido.dart';
import 'package:app_loja_digital/models/clientes_da_loja.dart';
import 'package:app_loja_digital/models/order.dart';
import 'package:app_loja_digital/models/pagamento_do_pedido.dart';
import 'package:app_loja_digital/screens/admin_orders/pagamento_no_painel.dart';
import 'package:app_loja_digital/screens/clientes/cliente_pedidos_screen.dart';
import 'package:app_loja_digital/screens/orders/components/order_tile.dart';
import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _agora = DateTime(2026, 12, 29, 10);

PagamentoDoPedido _pix({DateTime? venceEm, DateTime? avisou}) =>
    PagamentoDoPedido(
      forma: 'pix_loja',
      situacao: 'aguardando',
      valor: 25,
      venceEm: venceEm ?? DateTime(2026, 12, 29, 13),
      identificador: 'AAL41',
      copiaECola: '000201',
      recebedor: 'ANA',
      whatsappDaLoja: '5551999998888',
      clienteAvisouEm: avisou,
    );

Map<String, dynamic> _pedido({
  int status = 4,
  String situacao = 'aguardando',
}) => <String, dynamic>{
  'status': status,
  'pagamento': <String, dynamic>{'situacao': situacao, 'valor': 25},
};

// ignore: subtype_of_sealed_class
class _Doc implements DocumentSnapshot<Map<String, dynamic>> {
  _Doc(this.id, this._data);
  @override
  final String id;
  final Map<String, dynamic> _data;
  @override
  Map<String, dynamic> data() => _data;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Order _order(Status status, {String id = '41'}) => Order.fromDocument(
  _Doc(id, <String, dynamic>{
    'status': status.index,
    'user': 'bia',
    'price': 25,
    'shipping': <String, dynamic>{'method': 'retirada'},
  }),
);

/// O banco de mentira: guarda o status e recusa como a transação recusaria.
class _Banco extends AcoesDoPedido {
  _Banco(this.status);
  Status status;
  int gravacoes = 0;

  @override
  Future<void> mudarStatus(
    String orderId, {
    required Status de,
    required Status para,
    OrderShipping? envio,
  }) async {
    gravacaoDoStatus({'status': status.index}, de: de, para: para);
    status = para;
    gravacoes++;
  }
}

void main() {
  group('ordem no painel', () {
    test('aguardando com aviso, aguardando, depois o resto', () {
      expect(grupoNoPainel(Status.pendingPayment, clienteAvisou: true), 0);
      expect(grupoNoPainel(Status.pendingPayment, clienteAvisou: false), 1);
      for (final s in Status.values.where((s) => s != Status.pendingPayment)) {
        expect(grupoNoPainel(s, clienteAvisou: true), 2);
      }
    });
  });

  group('soma do mês', () {
    test('não conta aguardando pagamento nem cancelado', () {
      expect(contaNaSoma(Status.pendingPayment), isFalse);
      expect(contaNaSoma(Status.canceled), isFalse);
      expect(contaNaSoma(Status.preparing), isTrue);
      expect(contaNaSoma(Status.delivered), isTrue);
      expect(contaNaSoma(Status.readyForPickup), isTrue);
    });
  });

  group('confirmar pagamento', () {
    test('status 4 aguardando: vira status 1, confirmado, quem e quando', () {
      final g = gravacaoDaConfirmacao(_pedido(), 'func1');
      expect(g['status'], Status.preparing.index);
      expect(g['pagamento.situacao'], 'confirmado');
      expect(g['pagamento.confirmadoPor'], 'func1');
      expect(g['pagamento.confirmadoEm'], isA<FieldValue>());
      expect(g.keys, hasLength(4));
    });

    test('o segundo funcionário vê "já confirmado"', () {
      expect(
        () => gravacaoDaConfirmacao(
          _pedido(status: 1, situacao: 'confirmado'),
          'func2',
        ),
        throwsA(
          isA<PedidoJaMudou>().having(
            (e) => e.frase,
            'frase',
            textoJaConfirmado,
          ),
        ),
      );
    });

    test('cancelado, fora do status 4, sem pagamento ou sumido: recusa', () {
      expect(
        () => gravacaoDaConfirmacao(_pedido(status: 0), 'f'),
        throwsA(
          isA<PedidoJaMudou>().having(
            (e) => e.frase,
            'frase',
            textoJaCancelado,
          ),
        ),
      );
      expect(
        () => gravacaoDaConfirmacao(_pedido(status: 1), 'f'),
        throwsA(isA<PedidoJaMudou>()),
      );
      expect(
        () => gravacaoDaConfirmacao(<String, dynamic>{'status': 4}, 'f'),
        throwsA(isA<PedidoJaMudou>()),
      );
      expect(
        () => gravacaoDaConfirmacao(null, 'f'),
        throwsA(isA<PedidoJaMudou>()),
      );
    });
  });

  group('avançar e recuar', () {
    test('só com o pedido como a tela mostrava; envio na mesma gravação', () {
      final g = gravacaoDoStatus(
        {'status': Status.preparing.index},
        de: Status.preparing,
        para: Status.transporting,
        envio: OrderShipping(method: 'correios', trackingCode: 'BR1'),
      );
      expect(g['status'], Status.transporting.index);
      expect((g['shipping'] as Map)['trackingCode'], 'BR1');
      expect(
        gravacaoDoStatus(
          {'status': Status.delivered.index},
          de: Status.delivered,
          para: Status.transporting,
        ).keys,
        ['status'],
      );
    });

    test('cancelado não volta; pedido mudado ou sumido recusa', () {
      String frase(Map<String, dynamic>? pedido) {
        try {
          gravacaoDoStatus(
            pedido,
            de: Status.preparing,
            para: Status.transporting,
          );
        } on PedidoJaMudou catch (e) {
          return e.frase;
        }
        return 'gravou';
      }

      expect(frase({'status': Status.canceled.index}), textoJaCancelado);
      expect(frase({'status': Status.delivered.index}), textoPedidoMudou);
      expect(frase(null), 'Pedido não encontrado.');
      expect(frase({'status': Status.preparing.index}), 'gravou');
    });
  });

  group('cancelar devolvendo o estoque', () {
    test('agrupa por produto, unidade padrão e pula item quebrado', () {
      final g = itensPorProduto(<Map<String, dynamic>>[
        {'pid': 'p1', 'size': 'M', 'quantity': 2, 'locationId': 'loja2'},
        {'pid': 'p1', 'size': 'G', 'quantity': 1},
        {'pid': 'p2', 'size': 'U', 'quantity': 3, 'locationId': ''},
        {'pid': null, 'size': 'U', 'quantity': 1},
        {'pid': 'p3', 'size': 'U', 'quantity': 0},
      ]);
      expect(g.keys, unorderedEquals(<String>['p1', 'p2']));
      expect(g['p1'], hasLength(2));
      expect(g['p1']![0].locationId, 'loja2');
      expect(g['p1']![1].locationId, 'principal');
      expect(g['p2']![0].locationId, 'principal');
    });

    test('devolve cada tamanho na unidade certa; tamanho sumido é pulado', () {
      final produto = <String, dynamic>{
        'sizes': <Map<String, dynamic>>[
          {
            'name': 'M',
            'price': 10,
            'stockByLocation': {'principal': 1, 'loja2': 0},
          },
          {
            'name': 'G',
            'price': 10,
            'stockByLocation': {'principal': 5},
          },
        ],
      };
      final sizes = sizesComDevolucao(produto, const <ItemDevolvido>[
        ItemDevolvido('M', 2, 'loja2'),
        ItemDevolvido('G', 1, 'principal'),
        ItemDevolvido('XG', 4, 'principal'),
      ]);
      expect(sizes, hasLength(2));
      expect((sizes[0]['stockByLocation'] as Map)['loja2'], 2);
      expect((sizes[0]['stockByLocation'] as Map)['principal'], 1);
      expect((sizes[1]['stockByLocation'] as Map)['principal'], 6);
    });

    test('produto sem tamanhos não quebra', () {
      expect(
        sizesComDevolucao(<String, dynamic>{}, const <ItemDevolvido>[
          ItemDevolvido('M', 1, 'principal'),
        ]),
        isEmpty,
      );
    });
  });

  group('prazo no cartão', () {
    test('horas, minutos e vencido', () {
      expect(textoDoPrazo(DateTime(2026, 12, 29, 13), _agora), 'vence em 3 h');
      expect(
        textoDoPrazo(DateTime(2026, 12, 29, 10, 40), _agora),
        'vence em 40 min',
      );
      expect(
        textoDoPrazo(DateTime(2026, 12, 29, 10, 0, 20), _agora),
        'vence em 1 min',
      );
      expect(textoDoPrazo(_agora, _agora), 'prazo vencido');
    });
  });

  group('telas', () {
    void alto(WidgetTester tester) {
      tester.view.physicalSize = const Size(360, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    testWidgets('cartão: cliente, valor, identificador, prazo e aviso', (
      tester,
    ) async {
      alto(tester);
      final avisou = DateTime(2026, 12, 29, 9, 30);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PagamentoNoPainel(
              pagamento: _pix(avisou: avisou),
              cliente: 'Ana Souza',
              agora: () => _agora,
            ),
          ),
        ),
      );
      expect(
        find.text('$textoAguardandoPagamento · ${Br.money(25)}'),
        findsOneWidget,
      );
      expect(find.text('Cliente: Ana Souza'), findsOneWidget);
      expect(find.text('Identificador: AAL41'), findsOneWidget);
      expect(find.text('vence em 3 h'), findsOneWidget);
      expect(
        find.text('Cliente avisou que pagou em ${diaHora(avisou)}'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('o prazo se refaz a cada minuto, sem a lista mudar', (
      tester,
    ) async {
      alto(tester);
      var agora = DateTime(2026, 12, 29, 12, 58);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PagamentoNoPainel(
              pagamento: _pix(),
              cliente: '',
              agora: () => agora,
            ),
          ),
        ),
      );
      expect(find.text('vence em 2 min'), findsOneWidget);
      agora = DateTime(2026, 12, 29, 13, 1);
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('prazo vencido'), findsOneWidget);
    });

    testWidgets('cartão vencido diz "prazo vencido"', (tester) async {
      alto(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PagamentoNoPainel(
              pagamento: _pix(venceEm: DateTime(2026, 12, 29, 9)),
              cliente: '',
              agora: () => _agora,
            ),
          ),
        ),
      );
      expect(find.text('prazo vencido'), findsOneWidget);
      expect(find.textContaining('Cliente:'), findsNothing);
    });

    Future<bool?> abrir(
      WidgetTester tester,
      Future<bool> Function(BuildContext) mostrar,
    ) async {
      bool? resultado;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async => resultado = await mostrar(context),
                    child: const Text('abrir'),
                  ),
                ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      return resultado;
    }

    testWidgets('confirmar só com "Conferi que o valor caiu" marcado', (
      tester,
    ) async {
      alto(tester);
      bool? resultado;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed:
                        () async =>
                            resultado = await ConfirmarPagamentoDialog.show(
                              context,
                              valor: 25,
                              identificador: 'AAL41',
                              cliente: 'Ana',
                            ),
                    child: const Text('abrir'),
                  ),
                ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(
        find.text('Confira no seu banco: ${Br.money(25)} · AAL41 · Ana'),
        findsOneWidget,
      );
      final ok = find.byKey(const ValueKey('confirmar-pagamento-ok'));
      expect(tester.widget<ElevatedButton>(ok).onPressed, isNull);
      await tester.tap(find.text('Conferi que o valor caiu'));
      await tester.pump();
      expect(tester.widget<ElevatedButton>(ok).onPressed, isNotNull);
      await tester.tap(ok);
      await tester.pumpAndSettle();
      expect(resultado, isTrue);
    });

    testWidgets('confirmar: "Voltar" não confirma', (tester) async {
      alto(tester);
      bool? resultado;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed:
                        () async =>
                            resultado = await ConfirmarPagamentoDialog.show(
                              context,
                              valor: 25,
                              identificador: '',
                              cliente: '',
                            ),
                    child: const Text('abrir'),
                  ),
                ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Voltar'));
      await tester.pumpAndSettle();
      expect(resultado, isFalse);
    });

    Future<void> pedidosDoCliente(
      WidgetTester tester,
      _Banco banco,
      Future<List<Order>> Function() carregar,
    ) async {
      alto(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: ClientePedidosScreen(
            cliente: const ClienteDaLoja(uid: 'bia', nome: 'Bia'),
            carregar: (_) => carregar(),
            acoes: banco,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('pedidos do cliente: depois de avançar, o cartão atualiza', (
      tester,
    ) async {
      final banco = _Banco(Status.preparing);
      await pedidosDoCliente(
        tester,
        banco,
        () async => [_order(banco.status)],
      );
      expect(find.text('Em separação'), findsWidgets);
      await tester.tap(find.text('Avançar'));
      await tester.pumpAndSettle();
      expect(banco.status, Status.readyForPickup);
      expect(find.text('Pronto para retirada'), findsWidgets);
      await tester.tap(find.text('Recuar'));
      await tester.pumpAndSettle();
      expect(banco.status, Status.preparing);
      expect(banco.gravacoes, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cancelado em outra tela: avançar não revive e diz por quê', (
      tester,
    ) async {
      final banco = _Banco(Status.preparing);
      await pedidosDoCliente(
        tester,
        banco,
        () async => [_order(banco.status)],
      );
      banco.status = Status.canceled; // outro funcionário cancelou
      await tester.tap(find.text('Avançar'));
      await tester.pumpAndSettle();
      expect(find.text(textoJaCancelado), findsOneWidget);
      expect(banco.gravacoes, 0);
      expect(find.text('Avançar'), findsNothing);
      expect(find.text('Cancelado'), findsWidgets);
    });

    testWidgets('o cartão sai da lista com o diálogo aberto: grava assim '
        'mesmo', (tester) async {
      alto(tester);
      final banco = _Banco(Status.preparing);
      final pedido = Order.fromDocument(
        _Doc('41', <String, dynamic>{
          'status': Status.preparing.index,
          'shipping': <String, dynamic>{'method': 'correios'},
        }),
      );
      final lista = ValueNotifier<List<Order>>([pedido]);
      addTearDown(lista.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<List<Order>>(
              valueListenable: lista,
              builder:
                  (_, pedidos, _) => ListView(
                    children: [
                      for (final p in pedidos)
                        OrderTile(p, showControls: true, acoes: banco),
                    ],
                  ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Avançar'));
      await tester.pumpAndSettle();
      lista.value = const [];
      await tester.pump();
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
      expect(banco.status, Status.transporting);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cancelar pede confirmação', (tester) async {
      alto(tester);
      await abrir(tester, (c) => confirmarCancelamento(c, '#000041'));
      expect(find.text('Cancelar o pedido nº #000041?'), findsOneWidget);
      expect(
        find.textContaining('O estoque de todos os itens volta'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('cancelar-pedido-ok')));
      await tester.pumpAndSettle();
      expect(find.text('Cancelar o pedido nº #000041?'), findsNothing);
    });
  });
}
