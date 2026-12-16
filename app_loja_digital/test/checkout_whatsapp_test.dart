// L34: a tela "Entrega" termina no WhatsApp da unidade, sem pagamento no
// site. Monta a tela de verdade (CheckoutView + FimDaCompra), sem Firebase.

import 'dart:async';

import 'package:app_loja_digital/models/delivery_option.dart';
import 'package:app_loja_digital/models/pedido_whatsapp.dart';
import 'package:app_loja_digital/models/store.dart';
import 'package:app_loja_digital/screens/checkout/checkout_screen.dart';
import 'package:app_loja_digital/screens/checkout/fim_da_compra.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _linha = ItemDoPedido(
  quantidade: 2,
  nome: 'Linha de costura',
  variante: 'Azul',
  preco: 12.5,
);
const _agulha = ItemDoPedido(
  quantidade: 1,
  nome: 'Agulha',
  variante: '',
  preco: 3.9,
);

const _retirada = EntregaDoPedido(
  metodo: DeliveryMethods.pickup,
  titulo: 'Retirada: Centro',
  valor: 0,
);

PedidoDaUnidade _pedido({
  String id = 'centro',
  String nome = 'Centro',
  String? whatsapp = '5551999998888',
  List<ItemDoPedido> itens = const [_linha],
  EntregaDoPedido? entrega = _retirada,
}) => PedidoDaUnidade(
  unidadeId: id,
  unidadeNome: nome,
  whatsapp: whatsapp,
  itens: itens,
  entrega: entrega,
);

final _enviar = find.text(textoEnviarPeloWhatsapp);

/// Tela alta: a lista monta tudo (o ListView só constrói o que aparece).
void _alto(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

class _Conferencia {
  int vezes = 0;
  final List<Completer<List<AvisoDoItem>>> pendentes = [];

  /// Qual conferência (pela ordem, a partir de 0) trocou os produtos.
  final List<int> aplicadas = [];

  Future<Conferencia> Function() responde(List<AvisoDoItem> avisos) =>
      () async {
        final n = vezes++;
        return Conferencia(avisos, aplicar: () => aplicadas.add(n));
      };
  Future<Conferencia> espera() {
    final n = vezes++;
    final c = Completer<List<AvisoDoItem>>();
    pendentes.add(c);
    return c.future.then(
      (avisos) => Conferencia(avisos, aplicar: () => aplicadas.add(n)),
    );
  }
}

Widget _fim({
  List<PedidoDaUnidade>? pedidos,
  bool podeVender = true,
  bool entregaEscolhida = true,
  bool variasUnidades = false,
  String chave = 'a',
  required Future<Conferencia> Function() conferir,
  required List<String> abertos,
}) {
  final lista = pedidos ?? [_pedido()];
  return MaterialApp(
    home: CheckoutView(
      endereco: 'Rua A, 10 - Centro, Novo Hamburgo/RS - 93010-000',
      opcoes: DeliveryOption.forLocation(
        Store(
          id: 'centro',
          name: 'Centro',
          offersShipping: true,
          shippingFee: 20,
          offersUber: true,
          uberFee: 15,
        ),
        null,
      ),
      escolhida: null,
      onEscolher: (_) {},
      diaEscolhido: null,
      onDia: (_) {},
      resumo: ResumoDoPedido(
        loja: 'Armarinhos da Ju',
        pedidos: lista,
        entregaEscolhida: entregaEscolhida,
      ),
      fim: FimDaCompra(
        loja: 'Armarinhos da Ju',
        pedidos: lista,
        variasUnidades: variasUnidades,
        podeVender: podeVender,
        entregaEscolhida: entregaEscolhida,
        chave: chave,
        conferir: conferir,
        abrir: abertos.add,
      ),
    ),
  );
}

void main() {
  testWidgets('tela "Entrega": endereço, entrega, total; sem pagamento', (
    tester,
  ) async {
    _alto(tester);
    final abertos = <String>[];
    await tester.pumpWidget(
      _fim(conferir: _Conferencia().responde(const []), abertos: abertos),
    );
    await tester.pumpAndSettle();
    expect(find.text('Entrega'), findsWidgets);
    expect(find.text('Pagamento'), findsNothing);
    expect(find.text('Forma de pagamento'), findsNothing);
    expect(find.text('Finalizar Pedido'), findsNothing);
    expect(find.textContaining('Taxa'), findsNothing);
    expect(find.text('Seu endereço'), findsOneWidget);
    expect(find.text('Como você quer receber?'), findsOneWidget);
    expect(find.text('Itens'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    // 2 × 12,50 + retirada grátis.
    expect(find.text(dinheiro(2500)), findsNWidgets(2));
  });

  testWidgets('com número: os textos da ficha e o botão abre no toque', (
    tester,
  ) async {
    _alto(tester);
    final abertos = <String>[];
    await tester.pumpWidget(
      _fim(conferir: _Conferencia().responde(const []), abertos: abertos),
    );
    await tester.pumpAndSettle();
    expect(find.text(textoPagamentoDesligado), findsOneWidget);
    expect(find.text(textoCarrinhoGuardado), findsOneWidget);
    expect(_enviar, findsOneWidget);

    await tester.tap(_enviar);
    // Sem pump: o link abre no próprio toque, sem espera assíncrona.
    expect(abertos, hasLength(1));
    expect(abertos.single, startsWith('https://wa.me/5551999998888?text='));
    expect(
      Uri.decodeComponent(abertos.single.split('?text=').last),
      montarMensagem(loja: 'Armarinhos da Ju', pedido: _pedido()),
    );
  });

  testWidgets('sem número: só o aviso da ficha, sem botão', (tester) async {
    _alto(tester);
    final abertos = <String>[];
    await tester.pumpWidget(
      _fim(
        pedidos: [_pedido(whatsapp: null)],
        conferir: _Conferencia().responde(const []),
        abertos: abertos,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(textoPagamentoDesligado), findsOneWidget);
    expect(find.text(textoCarrinhoGuardado), findsOneWidget);
    expect(_enviar, findsNothing);
    expect(find.textContaining('WhatsApp'), findsNothing);
  });

  testWidgets('loja suspensa: o aviso de sempre, sem botão nem conferência', (
    tester,
  ) async {
    _alto(tester);
    final conferencia = _Conferencia();
    await tester.pumpWidget(
      _fim(
        podeVender: false,
        conferir: conferencia.responde(const []),
        abertos: [],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(textoLojaIndisponivel), findsOneWidget);
    expect(_enviar, findsNothing);
    expect(conferencia.vezes, 0);
  });

  testWidgets('item sem estoque: avisa qual e segura o envio', (tester) async {
    _alto(tester);
    await tester.pumpWidget(
      _fim(
        conferir: _Conferencia().responde(const [
          AvisoDoItem(
            nome: 'Linha de costura',
            variante: 'Azul',
            problema: ProblemaDoItem.semEstoque,
            pedido: 2,
          ),
        ]),
        abertos: [],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Linha de costura (Azul): sem estoque.'), findsOneWidget);
    expect(find.text(textoAjusteNoCarrinho), findsOneWidget);
    expect(_enviar, findsNothing);
  });

  testWidgets('preço mudou: avisa e deixa enviar', (tester) async {
    _alto(tester);
    await tester.pumpWidget(
      _fim(
        conferir: _Conferencia().responde(const [
          AvisoDoItem(
            nome: 'Agulha',
            variante: '',
            problema: ProblemaDoItem.precoMudou,
            precoAntes: 3,
            precoAgora: 3.9,
          ),
        ]),
        abertos: [],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Agulha: o preço mudou'), findsOneWidget);
    expect(_enviar, findsOneWidget);
  });

  testWidgets('enquanto confere, ainda não há botão', (tester) async {
    _alto(tester);
    final conferencia = _Conferencia();
    await tester.pumpWidget(_fim(conferir: conferencia.espera, abertos: []));
    await tester.pump();
    expect(find.text(textoConferindo), findsOneWidget);
    expect(_enviar, findsNothing);
    conferencia.pendentes.single.complete(const []);
    await tester.pumpAndSettle();
    expect(_enviar, findsOneWidget);
  });

  testWidgets('sem rede na releitura: avisa e deixa tentar de novo', (
    tester,
  ) async {
    _alto(tester);
    var vezes = 0;
    Future<Conferencia> conferir() async {
      vezes++;
      if (vezes == 1) throw TimeoutException('sem rede');
      return const Conferencia([]);
    }

    await tester.pumpWidget(_fim(conferir: conferir, abertos: []));
    await tester.pumpAndSettle();
    expect(find.text(textoSemRede), findsOneWidget);
    expect(_enviar, findsNothing);

    await tester.tap(find.text(textoTentarDeNovo));
    await tester.pumpAndSettle();
    expect(vezes, 2);
    expect(find.text(textoSemRede), findsNothing);
    expect(_enviar, findsOneWidget);
  });

  testWidgets('sem entrega escolhida: botão apagado e o pedido para escolher', (
    tester,
  ) async {
    _alto(tester);
    final abertos = <String>[];
    await tester.pumpWidget(
      _fim(
        pedidos: [_pedido(entrega: null)],
        entregaEscolhida: false,
        conferir: _Conferencia().responde(const []),
        abertos: abertos,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(textoEscolhaAEntrega), findsOneWidget);
    expect(find.text('Escolha acima'), findsOneWidget);
    await tester.tap(_enviar);
    expect(abertos, isEmpty);
  });

  testWidgets('duas unidades: uma mensagem e um botão por unidade', (
    tester,
  ) async {
    _alto(tester);
    final abertos = <String>[];
    final pedidos = [
      _pedido(),
      _pedido(
        id: 'bairro',
        nome: 'Bairro',
        whatsapp: '555133334444',
        itens: const [_agulha],
        entrega: null,
      ),
    ];
    await tester.pumpWidget(
      _fim(
        pedidos: pedidos,
        variasUnidades: true,
        conferir: _Conferencia().responde(const []),
        abertos: abertos,
      ),
    );
    await tester.pumpAndSettle();
    expect(_enviar, findsNWidgets(2));
    expect(
      find.text('Armarinhos da Ju (Centro): ${dinheiro(2500)}'),
      findsOneWidget,
    );
    expect(
      find.text('Armarinhos da Ju (Bairro): ${dinheiro(390)}'),
      findsOneWidget,
    );
    expect(
      find.text('Nas outras unidades, a entrega é combinada com a loja.'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.byKey(const ValueKey('enviar-bairro')));
    await tester.tap(find.byKey(const ValueKey('enviar-bairro')));
    final texto = Uri.decodeComponent(abertos.single.split('?text=').last);
    expect(abertos.single, startsWith('https://wa.me/555133334444?text='));
    expect(texto, contains('(Bairro)'));
    expect(texto, contains(textoEntregaACombinar));
    expect(texto, isNot(contains('Linha de costura')));
  });

  testWidgets('carrinho mudou: confere de novo e ignora a resposta antiga', (
    tester,
  ) async {
    _alto(tester);
    final conferencia = _Conferencia();
    await tester.pumpWidget(
      _fim(chave: 'a', conferir: conferencia.espera, abertos: []),
    );
    await tester.pumpWidget(
      _fim(chave: 'b', conferir: conferencia.espera, abertos: []),
    );
    expect(conferencia.vezes, 2);
    // A nova termina primeiro; a antiga (com item sem estoque) chega depois.
    conferencia.pendentes[1].complete(const []);
    await tester.pumpAndSettle();
    conferencia.pendentes[0].complete(const [
      AvisoDoItem(
        nome: 'Linha de costura',
        variante: 'Azul',
        problema: ProblemaDoItem.semEstoque,
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.textContaining('sem estoque'), findsNothing);
    expect(_enviar, findsOneWidget);
    // Só a conferência da vez troca os produtos do carrinho.
    expect(conferencia.aplicadas, [1]);
  });

  testWidgets('cabe em 360 px de largura, com duas unidades e avisos', (
    tester,
  ) async {
    _alto(tester);
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _fim(
        pedidos: [
          _pedido(itens: const [_linha, _agulha]),
          _pedido(id: 'b', nome: 'Unidade do Bairro Rio Branco', entrega: null),
        ],
        variasUnidades: true,
        conferir: _Conferencia().responde(const [
          AvisoDoItem(
            nome: 'Linha de costura com nome bem comprido',
            variante: 'Azul-céu clarinho',
            problema: ProblemaDoItem.precoMudou,
            precoAntes: 10,
            precoAgora: 12.5,
          ),
        ]),
        abertos: [],
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('enviar-b')),
      200,
    );
    expect(tester.takeException(), isNull);
    expect(_enviar, findsWidgets);
  });

  testWidgets(
    'duas unidades, uma sem número: o aviso do Head e o total que sai',
    (tester) async {
      _alto(tester);
      final abertos = <String>[];
      final pedidos = [
        _pedido(),
        _pedido(
          id: 'bairro',
          nome: 'Bairro',
          whatsapp: null,
          itens: const [_agulha],
          entrega: null,
        ),
      ];
      await tester.pumpWidget(
        _fim(
          pedidos: pedidos,
          variasUnidades: true,
          conferir: _Conferencia().responde(const []),
          abertos: abertos,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Armarinhos da Ju (Bairro): esta unidade ainda não tem WhatsApp. '
          'Estes itens não vão no pedido.',
        ),
        findsOneWidget,
      );
      expect(_enviar, findsOneWidget);
      expect(find.text('Pedido Armarinhos da Ju (Bairro)'), findsOneWidget);
      expect(find.text(ResumoDoPedido.textoNaoVai), findsOneWidget);
      expect(find.text('Total que vai pelo WhatsApp'), findsOneWidget);
      // O total é só o do pedido do Centro (2 × 12,50), sem a agulha.
      expect(find.text(dinheiro(2500)), findsWidgets);
      expect(find.text(dinheiro(2890)), findsNothing);
    },
  );

  testWidgets(
    'uma unidade só, sem número: só o aviso da ficha, sem o do Head',
    (tester) async {
      _alto(tester);
      await tester.pumpWidget(
        _fim(
          pedidos: [_pedido(whatsapp: null)],
          conferir: _Conferencia().responde(const []),
          abertos: [],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('ainda não tem WhatsApp'), findsNothing);
      expect(find.text(textoPagamentoDesligado), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
    },
  );

  testWidgets('conferência certa troca os produtos uma vez', (tester) async {
    _alto(tester);
    final conferencia = _Conferencia();
    await tester.pumpWidget(
      _fim(conferir: conferencia.responde(const []), abertos: []),
    );
    await tester.pumpAndSettle();
    expect(conferencia.aplicadas, [0]);
  });

  testWidgets('motoboy sem estimativa: "a calcular", e o total não soma', (
    tester,
  ) async {
    _alto(tester);
    const motoboy = EntregaDoPedido(
      metodo: DeliveryMethods.uber,
      titulo: 'Motoboy (Uber)',
      valor: 0,
      endereco: 'Rua A, 10',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CheckoutView(
          endereco: 'Rua A, 10',
          opcoes: DeliveryOption.forLocation(
            Store(
              id: 'centro',
              name: 'Centro',
              offersUber: true,
              offersPickup: false,
              offersShipping: false,
            ),
            null,
          ),
          escolhida: null,
          onEscolher: (_) {},
          diaEscolhido: null,
          onDia: (_) {},
          resumo: ResumoDoPedido(
            loja: 'Ju',
            pedidos: [_pedido(entrega: motoboy)],
            entregaEscolhida: true,
          ),
          fim: const SizedBox(),
        ),
      ),
    );
    // Opção na lista e linha "Entrega" do resumo.
    expect(find.text(textoACalcular), findsNWidgets(2));
    expect(find.text('Grátis'), findsNothing);
    expect(find.text(dinheiro(2500)), findsNWidgets(2));
  });
}
