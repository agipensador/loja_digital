// L28: "Meus pedidos" mostra o pagamento e o cliente avisa "Já paguei".
// Telas puras, sem Firebase (a regra está em test_rules/regras.test.mjs).

import 'dart:async';

import 'package:app_loja_digital/models/pagamento_do_pedido.dart';
import 'package:app_loja_digital/screens/pagamento_pix/pagamento_no_pedido.dart';
import 'package:app_loja_digital/screens/pagamento_pix/pagamento_pix_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _venceEm = DateTime(2026, 12, 30, 15, 40);
final _antes = DateTime(2026, 12, 29, 10);
final _depois = DateTime(2026, 12, 31, 10);

PagamentoDoPedido _pagamento({
  String situacao = 'aguardando',
  DateTime? avisou,
}) => PagamentoDoPedido(
  forma: 'pix_loja',
  situacao: situacao,
  valor: 25,
  venceEm: _venceEm,
  identificador: 'AAL41',
  copiaECola: '000201010211',
  recebedor: 'ANA',
  whatsappDaLoja: '5551999998888',
  clienteAvisouEm: avisou,
);

void _alto(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _app(Widget filho) => MaterialApp(home: Scaffold(body: filho));

void main() {
  group('pagamento no cartão de Meus pedidos', () {
    Widget cartao(
      PagamentoDoPedido? p, {
      bool status4 = true,
      bool cancelado = false,
      DateTime? agora,
      VoidCallback? ver,
    }) => _app(
      PagamentoNoPedido(
        pagamento: p,
        aguardandoPagamento: status4,
        cancelado: cancelado,
        agora: agora ?? _antes,
        verComoPagar: ver ?? () {},
      ),
    );

    testWidgets('aguardando: situação, prazo e "Ver como pagar"', (
      tester,
    ) async {
      _alto(tester);
      var abriu = 0;
      await tester.pumpWidget(cartao(_pagamento(), ver: () => abriu++));
      expect(find.text(textoAguardandoPagamento), findsOneWidget);
      expect(find.text(textoPagueAteCurto(_venceEm)), findsOneWidget);
      await tester.tap(find.text(textoVerComoPagar));
      expect(abriu, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('vencido: "Prazo vencido" e ainda "Ver como pagar"', (
      tester,
    ) async {
      _alto(tester);
      await tester.pumpWidget(cartao(_pagamento(), agora: _depois));
      expect(find.text(textoPrazoVencido), findsOneWidget);
      expect(find.text(textoPagueAteCurto(_venceEm)), findsNothing);
      expect(find.text(textoVerComoPagar), findsOneWidget);
    });

    testWidgets('já avisou: mostra quando', (tester) async {
      _alto(tester);
      final em = DateTime(2026, 12, 29, 11, 5);
      await tester.pumpWidget(cartao(_pagamento(avisou: em)));
      expect(find.text(textoVoceAvisou(em)), findsOneWidget);
    });

    testWidgets('confirmado: "Pagamento confirmado", sem cobrar', (
      tester,
    ) async {
      _alto(tester);
      await tester.pumpWidget(
        cartao(_pagamento(situacao: 'confirmado'), status4: false),
      );
      expect(find.text(textoPagamentoConfirmado), findsOneWidget);
      expect(find.text(textoVerComoPagar), findsNothing);
    });

    testWidgets('cancelado ou pedido antigo sem pagamento: nada', (
      tester,
    ) async {
      _alto(tester);
      await tester.pumpWidget(cartao(_pagamento(), cancelado: true));
      expect(find.text(textoAguardandoPagamento), findsNothing);
      await tester.pumpWidget(cartao(null));
      expect(find.text(textoAguardandoPagamento), findsNothing);
      expect(find.text(textoVerComoPagar), findsNothing);
    });
  });

  group('"Já paguei" na tela de pagamento', () {
    Widget tela(
      PagamentoDoPedido p, {
      Future<void> Function()? avisar,
      bool cancelado = false,
    }) => _app(
      PagamentoPixView(
        numero: '41',
        pagamento: p,
        cancelado: cancelado,
        agora: _antes,
        abrir: (_) {},
        avisarQuePaguei: avisar,
      ),
    );

    testWidgets('aguardando: o botão grava o aviso uma vez por toque', (
      tester,
    ) async {
      _alto(tester);
      final indo = Completer<void>();
      var avisos = 0;
      await tester.pumpWidget(
        tela(
          _pagamento(),
          avisar: () {
            avisos++;
            return indo.future;
          },
        ),
      );
      await tester.tap(find.text(textoJaPaguei));
      await tester.pump();
      await tester.tap(find.text(textoJaPaguei));
      await tester.pump();
      expect(avisos, 1);
      indo.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('sem rede: o aviso fica na fila e o botão não repete', (
      tester,
    ) async {
      _alto(tester);
      var avisos = 0;
      await tester.pumpWidget(
        tela(
          _pagamento(),
          avisar: () async {
            avisos++;
            throw TimeoutException('x');
          },
        ),
      );
      await tester.tap(find.text(textoJaPaguei));
      await tester.pumpAndSettle();
      expect(find.text(textoAvisoNaFila), findsOneWidget);
      expect(find.text(textoAvisoNaoFoi), findsNothing);
      final b = tester.widget<ButtonStyleButton>(
        find.byKey(const ValueKey('ja-paguei')),
      );
      expect(b.onPressed, isNull);
      expect(avisos, 1);
    });

    testWidgets('recusado: diz que não foi e deixa tentar de novo', (
      tester,
    ) async {
      _alto(tester);
      await tester.pumpWidget(
        tela(_pagamento(), avisar: () async => throw StateError('negado')),
      );
      await tester.tap(find.text(textoJaPaguei));
      await tester.pumpAndSettle();
      expect(find.text(textoAvisoNaoFoi), findsOneWidget);
      final b = tester.widget<ButtonStyleButton>(
        find.byKey(const ValueKey('ja-paguei')),
      );
      expect(b.onPressed, isNotNull);
    });

    testWidgets('já avisou: "Você avisou a loja em…" no lugar do botão', (
      tester,
    ) async {
      _alto(tester);
      final em = DateTime(2026, 12, 29, 11, 5);
      await tester.pumpWidget(
        tela(_pagamento(avisou: em), avisar: () async {}),
      );
      expect(find.text(textoVoceAvisou(em)), findsOneWidget);
      expect(find.text(textoJaPaguei), findsNothing);
    });

    testWidgets('confirmado, cancelado ou fora do status 4: sem o botão', (
      tester,
    ) async {
      _alto(tester);
      await tester.pumpWidget(
        tela(_pagamento(situacao: 'confirmado'), avisar: () async {}),
      );
      expect(find.text(textoJaPaguei), findsNothing);
      await tester.pumpWidget(
        tela(_pagamento(), avisar: () async {}, cancelado: true),
      );
      expect(find.text(textoJaPaguei), findsNothing);
      await tester.pumpWidget(tela(_pagamento()));
      expect(find.text(textoJaPaguei), findsNothing);
    });

    testWidgets('a tela liga o botão só com o pedido no status 4', (
      tester,
    ) async {
      _alto(tester);
      final avisados = <String>[];
      Widget comStatus(bool status4) => MaterialApp(
        home: PagamentoPixScreen(
          orderId: '41',
          lerPedido:
              (_) => Stream.value(
                PedidoParaPagar(
                  numero: '41',
                  userId: 'ana',
                  pagamento: _pagamento(),
                  aguardandoPagamento: status4,
                ),
              ),
          abrir: (_) {},
          agora: () => _antes,
          contaDaVez: (_) => 'ana',
          avisar: (id) async => avisados.add(id),
        ),
      );
      await tester.pumpWidget(comStatus(true));
      await tester.pumpAndSettle();
      await tester.tap(find.text(textoJaPaguei));
      await tester.pumpAndSettle();
      expect(avisados, ['41']);
    });

    testWidgets('pedido fora do status 4: a tela não mostra o botão', (
      tester,
    ) async {
      _alto(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: PagamentoPixScreen(
            orderId: '41',
            lerPedido:
                (_) => Stream.value(
                  PedidoParaPagar(
                    numero: '41',
                    userId: 'ana',
                    pagamento: _pagamento(),
                    aguardandoPagamento: false,
                  ),
                ),
            abrir: (_) {},
            agora: () => _antes,
            contaDaVez: (_) => 'ana',
            avisar: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(textoJaPaguei), findsNothing);
    });
  });
}
