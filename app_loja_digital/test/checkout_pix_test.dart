// L24: loja com Pix liberado — o pedido nasce no servidor (`criarPedido`)
// e abre "Falta o pagamento". Sem Firebase: serviço falso e telas puras.

import 'dart:async';
import 'dart:math';

import 'package:app_loja_digital/models/address.dart';
import 'package:app_loja_digital/models/cart_manager.dart';
import 'package:app_loja_digital/models/cart_product.dart';
import 'package:app_loja_digital/models/delivery_option.dart';
import 'package:app_loja_digital/models/delivery_zone.dart';
import 'package:app_loja_digital/models/item_size.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/models/pagamento_do_pedido.dart';
import 'package:app_loja_digital/models/pedido_whatsapp.dart';
import 'package:app_loja_digital/screens/checkout/fim_da_compra.dart';
import 'package:app_loja_digital/screens/pagamento_pix/pagamento_pix_screen.dart';
import 'package:app_loja_digital/services/pedido_pelo_servidor.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

const _linha = ItemDoPedido(
  quantidade: 2,
  nome: 'Linha de costura',
  variante: 'Azul',
  preco: 12.5,
);

const _retirada = EntregaDoPedido(
  metodo: DeliveryMethods.pickup,
  titulo: 'Retirada: Centro',
  valor: 0,
);

PedidoDaUnidade _pedido({
  String id = 'centro',
  String nome = 'Centro',
  EntregaDoPedido? entrega = _retirada,
}) => PedidoDaUnidade(
  unidadeId: id,
  unidadeNome: nome,
  whatsapp: '5551999998888',
  itens: const [_linha],
  entrega: entrega,
);

CartProduct _item(String pid, String size, int qtd, String unidade) {
  final p = Product(
    id: pid,
    name: 'Linha',
    sizes: [
      ItemSize(name: size, price: 12.5, stockByLocation: {unidade: 10}),
    ],
  );
  p.selectedSize = p.findSize(size);
  return CartProduct.fromProduct(p, locationId: unidade)..quantity = qtd;
}

void _alto(WidgetTester tester, {double largura = 800}) {
  tester.view.physicalSize = Size(largura, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<Conferencia> Function() _semAvisos(List<int> vezes) => () async {
  vezes.add(vezes.length);
  return const Conferencia([]);
};

Widget _fim({
  required Future<void> Function(PedidoDaUnidade) pedir,
  List<PedidoDaUnidade>? pedidos,
  bool entregaEscolhida = true,
  List<int>? conferencias,
  List<String>? abertos,
}) {
  final lista = pedidos ?? [_pedido()];
  return MaterialApp(
    home: Scaffold(
      body: ListView(
        children: [
          ResumoDoPedido(
            loja: 'Armarinhos da Ju',
            pedidos: lista,
            entregaEscolhida: entregaEscolhida,
            pix: true,
          ),
          FimDaCompra(
            loja: 'Armarinhos da Ju',
            pedidos: lista,
            variasUnidades: lista.length > 1,
            podeVender: true,
            entregaEscolhida: entregaEscolhida,
            chave: 'a',
            conferir: _semAvisos(conferencias ?? []),
            abrir: (abertos ?? []).add,
            fazerPedidoPix: pedir,
          ),
        ],
      ),
    ),
  );
}

final _venceEm = DateTime(2026, 12, 30, 15, 40);

PagamentoDoPedido _pagamento({
  String situacao = 'aguardando',
  DateTime? venceEm,
}) => PagamentoDoPedido(
  forma: 'pix_loja',
  situacao: situacao,
  valor: 25,
  venceEm: venceEm ?? _venceEm,
  identificador: 'AAL41',
  copiaECola:
      '00020126330014br.gov.bcb.pix0111123456789015204000053039865802BR',
  recebedor: 'ANA PAULA',
  whatsappDaLoja: '5551999998888',
);

class _Linhas implements LinhasDoCarrinho {
  int criadas = 0;
  bool falharApagar = false;
  final List<String> apagadas = [];

  @override
  Future<List<CartProduct>> ler(String loja, String uid) async => [];

  @override
  Future<String> criar(String loja, String uid, Map<String, dynamic> l) async =>
      'id${++criadas}';

  @override
  Future<void> mudarQuantidade(
    String loja,
    String uid,
    String id,
    int q,
  ) async {}

  @override
  Future<void> apagar(String loja, String uid, String id) async {
    if (falharApagar) throw Exception('sem rede');
    apagadas.add(id);
  }
}

class _Criador implements CriadorDePedido {
  int falharVezes = 0;
  Completer<void>? segurar;
  final List<Map<String, Object?>> enviados = [];

  @override
  Future<PedidoCriado> criar(Map<String, Object?> dados) async {
    enviados.add(dados);
    if (segurar != null) await segurar!.future;
    if (falharVezes > 0) {
      falharVezes--;
      throw recusaDaFuncao('internal', 'internal', null);
    }
    return const PedidoCriado(orderId: '41', total: 5);
  }
}

void main() {
  group('dadosDoPedido (o que vai para a criarPedido)', () {
    final endereco = Address(
      street: 'Rua A',
      number: '10',
      district: 'Centro',
      zipCode: '93010000',
      city: 'Novo Hamburgo',
      state: 'RS',
    );
    final itens = [_item('p1', 'Azul', 2, 'centro')];

    test('retirada: sem endereço, total em reais, item com unidade', () {
      final d = dadosDoPedido(
        storeId: 'aal',
        itens: itens,
        entrega: const DeliveryOption(
          method: DeliveryMethods.pickup,
          fee: 0,
          title: 'Retirada',
          detail: '',
        ),
        endereco: endereco,
        diaPreferido: DateTime(2026, 12, 31),
        totalEmCentavos: 2500,
        chaveDaTentativa: 'abcdefgh12',
      );
      expect(d['storeId'], 'aal');
      expect(d.containsKey('endereco'), isFalse);
      expect(d['totalEsperado'], 25.0);
      expect(d['chaveDaTentativa'], 'abcdefgh12');
      expect(d['itens'], [
        {'pid': 'p1', 'size': 'Azul', 'quantity': 2, 'locationId': 'centro'},
      ]);
      expect(d['entrega'], {'method': 'retirada'});
    });

    test('entrega da loja: endereço, área e o dia preferido em UTC', () {
      final zona = DeliveryZone(id: 'z1', name: 'Centro', fee: 8);
      final dia = DateTime(2026, 12, 31);
      final d = dadosDoPedido(
        storeId: 'aal',
        itens: itens,
        entrega: DeliveryOption(
          method: DeliveryMethods.ownDelivery,
          fee: 8,
          title: 'Entrega',
          detail: '',
          zone: zona,
        ),
        endereco: endereco,
        diaPreferido: dia,
        totalEmCentavos: 3300,
        chaveDaTentativa: 'abcdefgh12',
      );
      expect(d['endereco'], endereco.toMap());
      expect(d['entrega'], {
        'method': 'entrega_propria',
        'zoneId': 'z1',
        'preferredDate': dia.toUtc().toIso8601String(),
      });
      expect(d['totalEsperado'], 33.0);
    });

    test('Correios: sem dia preferido mesmo que a tela tenha um', () {
      final d = dadosDoPedido(
        storeId: 'aal',
        itens: itens,
        entrega: const DeliveryOption(
          method: DeliveryMethods.correios,
          fee: 20,
          title: 'Correios',
          detail: '',
        ),
        endereco: endereco,
        diaPreferido: DateTime(2026, 12, 31),
        totalEmCentavos: 4500,
        chaveDaTentativa: 'abcdefgh12',
      );
      expect(d['entrega'], {'method': 'correios'});
    });
  });

  group('recusaDaFuncao', () {
    test('total_mudou vira "O valor mudou, confira."', () {
      final r = recusaDaFuncao('aborted', 'O total mudou', {
        'motivo': 'total_mudou',
        'total': 30,
      });
      expect(r.totalMudou, isTrue);
      expect(r.frase, textoValorMudou);
    });

    test('recusa com motivo usa a frase do servidor', () {
      final r = recusaDaFuncao('failed-precondition', 'Acabou: Agulha.', {
        'motivo': 'sem_estoque',
        'item': 'Agulha',
      });
      expect(r.motivo, 'sem_estoque');
      expect(r.frase, 'Acabou: Agulha.');
    });

    test('sem motivo e "internal" (web sem rede) é sem resposta', () {
      final r = recusaDaFuncao('internal', 'internal', null);
      expect(r.motivo, RecusaDoPedido.semResposta);
      expect(r.frase, textoSemRespostaDoPedido);
    });

    test('sem motivo e outro código: frase padrão, nunca a crua', () {
      final r = recusaDaFuncao('permission-denied', 'PERMISSION_DENIED', null);
      expect(r.frase, textoPedidoNaoFeito);
    });
  });

  test('chave da tentativa: aceita pelo servidor e diferente a cada vez', () {
    final a = novaChaveDaTentativa();
    final b = novaChaveDaTentativa();
    expect(RegExp(r'^[A-Za-z0-9_-]{8,100}$').hasMatch(a), isTrue);
    expect(a, isNot(b));
    expect(novaChaveDaTentativa(Random(1)), novaChaveDaTentativa(Random(1)));
  });

  group('carrinho depois do pedido criado', () {
    Product prod(String id) => Product(
      id: id,
      name: id,
      sizes: [
        ItemSize(
          name: 'U',
          price: 5,
          stockByLocation: {'centro': 9, 'bairro': 9},
        ),
      ],
    )..selectedSize = ItemSize(name: 'U', price: 5, stockByLocation: {});

    Future<CartManager> carrinho(_Linhas linhas) async {
      final c = CartManager(linhas: linhas)..trocarConta('ana');
      await Future<void>.delayed(Duration.zero);
      await c.addToCart(prod('a'), locationId: 'centro');
      await c.addToCart(prod('b'), locationId: 'bairro');
      return c;
    }

    test('saem só os itens da unidade do pedido, também do banco', () async {
      final linhas = _Linhas();
      final c = await carrinho(linhas);
      expect(await c.tirarDaUnidade('centro'), isTrue);
      expect(c.items.map((i) => i.productId), ['b']);
      expect(linhas.apagadas, ['id1']);
    });

    test('apagar falhou: não é erro do pedido, a tela já limpou', () async {
      final linhas = _Linhas();
      final c = await carrinho(linhas);
      linhas.falharApagar = true;
      expect(await c.tirarDaUnidade('centro'), isFalse);
      expect(c.items.map((i) => i.productId), ['b']);
    });
  });

  group('fazerPedidoPix', () {
    const retirada = DeliveryOption(
      method: DeliveryMethods.pickup,
      fee: 0,
      title: 'Retirada',
      detail: '',
    );
    final zona = DeliveryZone(id: 'z1', name: 'Centro', fee: 8);
    final daLoja = DeliveryOption(
      method: DeliveryMethods.ownDelivery,
      fee: 8,
      title: 'Entrega',
      detail: '',
      zone: zona,
    );

    Product prod(String id) => Product(
      id: id,
      name: id,
      sizes: [
        ItemSize(name: 'U', price: 5, stockByLocation: {'centro': 9}),
      ],
    )..selectedSize = ItemSize(name: 'U', price: 5, stockByLocation: {});

    Future<CartManager> carrinho(_Linhas linhas, DeliveryOption entrega) async {
      final c = CartManager(linhas: linhas)..trocarConta('ana');
      await Future<void>.delayed(Duration.zero);
      await c.addToCart(prod('a'), locationId: 'centro');
      c.setAddress(
        Address(
          street: 'Rua A',
          number: '1',
          district: 'Centro',
          city: 'NH',
          state: 'RS',
        ),
      );
      c.selectDeliveryOption(entrega);
      return c;
    }

    PedidoDaUnidade pedidoDe(int centavosEntrega) => PedidoDaUnidade(
      unidadeId: 'centro',
      unidadeNome: 'Centro',
      whatsapp: null,
      itens: const [
        ItemDoPedido(quantidade: 1, nome: 'a', variante: 'U', preco: 5),
      ],
      entrega: EntregaDoPedido(
        metodo: 'x',
        titulo: '',
        valor: centavosEntrega / 100,
      ),
    );

    test('deu certo: devolve o número e tira os itens da unidade', () async {
      final linhas = _Linhas();
      final c = await carrinho(linhas, retirada);
      final criador = _Criador();
      final id = await fazerPedidoPix(
        cart: c,
        criador: criador,
        pedido: pedidoDe(0),
        opcoesAtuais: const [retirada],
        storeId: 'aal',
      );
      await Future<void>.delayed(Duration.zero);
      expect(id, '41');
      expect(criador.enviados.single['totalEsperado'], 5.0);
      expect(c.items, isEmpty);
      expect(linhas.apagadas, ['id1']);
    });

    test('sem resposta e repete (até saindo da tela): mesma chave', () async {
      final c = await carrinho(_Linhas(), retirada);
      final criador = _Criador()..falharVezes = 1;
      Future<String?> pedir() => fazerPedidoPix(
        cart: c,
        criador: criador,
        pedido: pedidoDe(0),
        opcoesAtuais: const [retirada],
        storeId: 'aal',
      );
      await expectLater(pedir(), throwsA(isA<RecusaDoPedido>()));
      // A tela Entrega fechou e abriu de novo: a chave está no carrinho.
      expect(await pedir(), '41');
      expect(
        criador.enviados[0]['chaveDaTentativa'],
        criador.enviados[1]['chaveDaTentativa'],
      );
    });

    test(
      'trocou só o dia preferido depois da resposta perdida: mesma chave',
      () async {
        final c = await carrinho(_Linhas(), daLoja);
        final criador = _Criador()..falharVezes = 1;
        Future<String?> pedir() => fazerPedidoPix(
          cart: c,
          criador: criador,
          pedido: pedidoDe(800),
          opcoesAtuais: [daLoja],
          storeId: 'aal',
        );
        await expectLater(pedir(), throwsA(isA<RecusaDoPedido>()));
        c.setSelectedDeliveryDate(DateTime(2027, 1, 8));
        await pedir();
        expect(
          criador.enviados[0]['chaveDaTentativa'],
          criador.enviados[1]['chaveDaTentativa'],
        );
      },
    );

    test(
      'a loja mudou a taxa: o carrinho passa a usar a nova e avisa, sem chamar o servidor',
      () async {
        final c = await carrinho(_Linhas(), daLoja);
        final criador = _Criador();
        final nova = DeliveryOption(
          method: DeliveryMethods.ownDelivery,
          fee: 10,
          title: 'Entrega',
          detail: '',
          zone: zona,
        );
        await expectLater(
          fazerPedidoPix(
            cart: c,
            criador: criador,
            pedido: pedidoDe(800),
            opcoesAtuais: [nova],
            storeId: 'aal',
          ),
          throwsA(
            isA<RecusaDoPedido>().having(
              (r) => r.totalMudou,
              'totalMudou',
              isTrue,
            ),
          ),
        );
        expect(criador.enviados, isEmpty);
        expect(c.deliveryOption!.fee, 10);
      },
    );

    test(
      'a forma de entrega saiu da lista: pede para escolher de novo',
      () async {
        final c = await carrinho(_Linhas(), daLoja);
        await expectLater(
          fazerPedidoPix(
            cart: c,
            criador: _Criador(),
            pedido: pedidoDe(800),
            opcoesAtuais: const [retirada],
            storeId: 'aal',
          ),
          throwsA(isA<RecusaDoPedido>()),
        );
        expect(c.deliveryOption, isNull);
      },
    );

    test(
      'trocou de conta enquanto o pedido ia: não mexe no carrinho de quem entrou',
      () async {
        final linhas = _Linhas();
        final c = await carrinho(linhas, retirada);
        final criador = _Criador()..segurar = Completer<void>();
        final indo = fazerPedidoPix(
          cart: c,
          criador: criador,
          pedido: pedidoDe(0),
          opcoesAtuais: const [retirada],
          storeId: 'aal',
        );
        c.trocarConta('bia');
        await Future<void>.delayed(Duration.zero);
        await c.addToCart(prod('a'), locationId: 'centro');
        criador.segurar!.complete();
        expect(await indo, isNull);
        await Future<void>.delayed(Duration.zero);
        expect(c.items, hasLength(1));
        expect(linhas.apagadas, isEmpty);
      },
    );
  });

  test('Pix: motoboy pela taxa da loja; sem taxa, não aparece', () {
    const uber = DeliveryOption(
      method: DeliveryMethods.uber,
      fee: 15,
      title: 'Motoboy (Uber)',
      detail: 'Estimativa pela distância; a loja confirma o valor.',
    );
    const uberZero = DeliveryOption(
      method: DeliveryMethods.uber,
      fee: 0,
      title: 'Motoboy (Uber)',
      detail: '',
    );
    const correios = DeliveryOption(
      method: DeliveryMethods.correios,
      fee: 20,
      title: 'Correios',
      detail: '',
    );
    final pix = opcoesNoPix(const [uber, correios]);
    expect(pix.map((o) => o.method), ['uber', 'correios']);
    expect(pix.first.fee, 15);
    expect(pix.first.detail, 'Valor da loja para o motoboy.');
    expect(opcoesNoPix(const [uberZero, correios]).map((o) => o.method), [
      'correios',
    ]);
  });

  group('TentativaDeCompra (repetir não duplica)', () {
    test('mesma compra repetida: mesma chave', () {
      var n = 0;
      final t = TentativaDeCompra(sortear: () => 'chave${n++}xyz');
      expect(t.chavePara('carrinho#retirada#2500'), 'chave0xyz');
      expect(t.chavePara('carrinho#retirada#2500'), 'chave0xyz');
    });

    test('mudou carrinho, entrega ou total: chave nova', () {
      var n = 0;
      final t = TentativaDeCompra(sortear: () => 'chave${n++}xyz');
      t.chavePara('a#retirada#2500');
      expect(t.chavePara('a#correios#4500'), 'chave1xyz');
    });

    test('o pedido saiu: a próxima compra é outra tentativa', () {
      var n = 0;
      final t = TentativaDeCompra(sortear: () => 'chave${n++}xyz');
      t.chavePara('a');
      t.concluir();
      expect(t.chavePara('a'), 'chave1xyz');
    });
  });

  group('PagamentoDoPedido', () {
    test('pedido antigo, sem o mapa: null', () {
      expect(PagamentoDoPedido.deMapa(null), isNull);
      expect(PagamentoDoPedido.deMapa('x'), isNull);
    });

    test('lê o mapa da criarPedido e sabe se venceu', () {
      final p =
          PagamentoDoPedido.deMapa({
            'forma': 'pix_loja',
            'situacao': 'aguardando',
            'valor': 25.5,
            'venceEm': Timestamp.fromDate(_venceEm),
            'identificador': 'AAL41',
            'copiaECola': '000201',
            'recebedor': 'ANA',
            'whatsappDaLoja': '5551999998888',
            'chaveDaTentativa': 'abcdefgh12',
          })!;
      expect(p.valor, 25.5);
      expect(p.venceEm, _venceEm);
      expect(p.aguardando, isTrue);
      expect(p.vencido(_venceEm.subtract(const Duration(minutes: 1))), isFalse);
      expect(p.vencido(_venceEm), isTrue);
      expect(p.clienteAvisouEm, isNull);
    });

    test('confirmado não vence', () {
      final p = _pagamento(situacao: 'confirmado');
      expect(p.vencido(_venceEm.add(const Duration(days: 3))), isFalse);
    });
  });

  test('link do comprovante: wa.me com o número do pedido', () {
    expect(
      linkDoComprovante('5551999998888', '41'),
      'https://wa.me/5551999998888?text='
      '${Uri.encodeComponent('Pedido nº 41 — segue o comprovante')}',
    );
  });

  group('fim da compra com Pix', () {
    testWidgets('mostra a forma Pix e um botão com o total; sem WhatsApp', (
      tester,
    ) async {
      _alto(tester);
      final pedidos = <PedidoDaUnidade>[];
      await tester.pumpWidget(_fim(pedir: (p) async => pedidos.add(p)));
      await tester.pumpAndSettle();

      expect(find.text(textoFormaPix), findsOneWidget);
      expect(find.text(textoFormaPixDetalhe), findsOneWidget);
      expect(find.text(textoEnviarPeloWhatsapp), findsNothing);
      expect(find.text(textoPagamentoDesligado), findsNothing);
      expect(find.text('Fazer o pedido · ${dinheiro(2500)}'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pedir-pix')));
      await tester.pumpAndSettle();
      expect(pedidos.single.unidadeId, 'centro');
    });

    testWidgets('sem entrega escolhida o botão fica desligado', (tester) async {
      _alto(tester);
      await tester.pumpWidget(
        _fim(pedir: (_) async {}, entregaEscolhida: false),
      );
      await tester.pumpAndSettle();
      expect(find.text(textoEscolhaAEntrega), findsOneWidget);
      final b = tester.widget<ButtonStyleButton>(
        find.byKey(const ValueKey('pedir-pix')),
      );
      expect(b.onPressed, isNull);
    });

    testWidgets('dois toques enquanto vai ao servidor: um pedido só', (
      tester,
    ) async {
      _alto(tester);
      final indo = Completer<void>();
      var chamadas = 0;
      await tester.pumpWidget(
        _fim(
          pedir: (_) {
            chamadas++;
            return indo.future;
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pedir-pix')));
      await tester.pump();
      expect(find.text('Fazendo o pedido...'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pedir-pix')));
      await tester.pump();
      expect(chamadas, 1);
      indo.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('recusa do servidor vira a frase e deixa tentar de novo', (
      tester,
    ) async {
      _alto(tester);
      await tester.pumpWidget(
        _fim(
          pedir:
              (_) async =>
                  throw const RecusaDoPedido('sem_estoque', 'Acabou: Agulha.'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pedir-pix')));
      await tester.pumpAndSettle();
      expect(find.text('Acabou: Agulha.'), findsOneWidget);
      final b = tester.widget<ButtonStyleButton>(
        find.byKey(const ValueKey('pedir-pix')),
      );
      expect(b.onPressed, isNotNull);
    });

    testWidgets('total mudou: avisa e confere o carrinho de novo', (
      tester,
    ) async {
      _alto(tester);
      final conferencias = <int>[];
      await tester.pumpWidget(
        _fim(
          conferencias: conferencias,
          pedir:
              (_) async =>
                  throw const RecusaDoPedido('total_mudou', textoValorMudou),
        ),
      );
      await tester.pumpAndSettle();
      expect(conferencias, hasLength(1));
      await tester.tap(find.byKey(const ValueKey('pedir-pix')));
      await tester.pumpAndSettle();
      expect(find.text(textoValorMudou), findsOneWidget);
      expect(conferencias, hasLength(2));
    });

    testWidgets('sem resposta: diz que repetir não duplica', (tester) async {
      _alto(tester);
      await tester.pumpWidget(
        _fim(
          pedir:
              (_) async => throw recusaDaFuncao('internal', 'internal', null),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pedir-pix')));
      await tester.pumpAndSettle();
      expect(find.text(textoSemRespostaDoPedido), findsOneWidget);
    });

    testWidgets('duas unidades: um pedido por vez, o resto fica no carrinho', (
      tester,
    ) async {
      _alto(tester);
      final pedidos = <PedidoDaUnidade>[];
      await tester.pumpWidget(
        _fim(
          pedidos: [
            _pedido(),
            _pedido(id: 'bairro', nome: 'Bairro', entrega: null),
          ],
          pedir: (p) async => pedidos.add(p),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(textoOutrasUnidadesDepois(['Armarinhos da Ju (Bairro)'])),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('pedir-pix')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pedir-pix')));
      await tester.pumpAndSettle();
      expect(pedidos.single.unidadeId, 'centro');
    });
  });

  group('Falta o pagamento', () {
    Widget view(
      PagamentoDoPedido? p, {
      bool cancelado = false,
      DateTime? agora,
      List<String>? abertos,
    }) => MaterialApp(
      home: Scaffold(
        body: PagamentoPixView(
          numero: '41',
          pagamento: p,
          cancelado: cancelado,
          agora: agora ?? DateTime(2026, 12, 29, 15, 40),
          abrir: (abertos ?? []).add,
        ),
      ),
    );

    testWidgets(
      'aguardando: valor, prazo, QR, copiar, recebedor e comprovante',
      (tester) async {
        _alto(tester, largura: 360);
        final abertos = <String>[];
        await tester.pumpWidget(view(_pagamento(), abertos: abertos));
        await tester.pumpAndSettle();

        expect(find.text(tituloFaltaOPagamento('41')), findsOneWidget);
        expect(find.text(textoPagueAte(25, _venceEm)), findsOneWidget);
        expect(find.byKey(const ValueKey('copiar-pix')), findsOneWidget);
        expect(find.text(textoRecebedor('ANA PAULA')), findsOneWidget);
        expect(find.text(textoDepoisDePagar), findsOneWidget);
        expect(find.text(textoSemPagamentoNoPrazo), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('comprovante')));
        expect(abertos.single, linkDoComprovante('5551999998888', '41'));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('copiar põe o código na área de transferência', (tester) async {
      _alto(tester);
      String? copiado;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiado = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(view(_pagamento()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('copiar-pix')));
      await tester.pumpAndSettle();
      expect(copiado, _pagamento().copiaECola);
      expect(find.text('Código Pix copiado.'), findsOneWidget);
    });

    testWidgets('vencido: diz o prazo e esconde o QR', (tester) async {
      _alto(tester);
      await tester.pumpWidget(
        view(_pagamento(), agora: _venceEm.add(const Duration(hours: 1))),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Prazo vencido em 30/12 às 15:40. Fale com a loja antes de pagar.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('copiar-pix')), findsNothing);
      expect(find.byKey(const ValueKey('comprovante')), findsOneWidget);
    });

    testWidgets('confirmado: "Pagamento confirmado", sem cobrar', (
      tester,
    ) async {
      _alto(tester);
      await tester.pumpWidget(view(_pagamento(situacao: 'confirmado')));
      await tester.pumpAndSettle();
      expect(find.text(textoPagamentoConfirmado), findsOneWidget);
      expect(find.text(tituloFaltaOPagamento('41')), findsNothing);
      expect(find.byKey(const ValueKey('copiar-pix')), findsNothing);
      expect(find.byKey(const ValueKey('comprovante')), findsNothing);
    });

    testWidgets('cancelado: só o aviso', (tester) async {
      _alto(tester);
      await tester.pumpWidget(view(_pagamento(), cancelado: true));
      await tester.pumpAndSettle();
      expect(find.text('Pedido cancelado.'), findsOneWidget);
      expect(find.byKey(const ValueKey('copiar-pix')), findsNothing);
    });

    testWidgets('pedido antigo, sem pagamento: não quebra', (tester) async {
      _alto(tester);
      await tester.pumpWidget(view(null));
      await tester.pumpAndSettle();
      expect(
        find.text('Este pedido não tem pagamento por Pix. Fale com a loja.'),
        findsOneWidget,
      );
    });

    testWidgets('trocou de conta com a tela aberta: volta ao início', (
      tester,
    ) async {
      _alto(tester);
      final conta = ValueNotifier<String?>('ana');
      final pedido = StreamController<PedidoParaPagar?>();
      addTearDown(pedido.close);
      await tester.pumpWidget(
        ChangeNotifierProvider<ValueNotifier<String?>>.value(
          value: conta,
          child: MaterialApp(
            home: Builder(
              builder:
                  (context) => Scaffold(
                    body: TextButton(
                      onPressed:
                          () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => PagamentoPixScreen(
                                    orderId: '41',
                                    lerPedido: (_) => pedido.stream,
                                    abrir: (_) {},
                                    agora: () => DateTime(2026, 12, 29),
                                    contaDaVez:
                                        (c) =>
                                            c
                                                .watch<ValueNotifier<String?>>()
                                                .value,
                                  ),
                            ),
                          ),
                      child: const Text('início'),
                    ),
                  ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('início'));
      // Esperando o pedido: o indicador gira sem parar (sem pumpAndSettle).
      await tester.pump(const Duration(seconds: 1));
      pedido.add(
        PedidoParaPagar(numero: '41', userId: 'ana', pagamento: _pagamento()),
      );
      await tester.pumpAndSettle();
      expect(find.text(tituloFaltaOPagamento('41')), findsOneWidget);

      conta.value = 'bia';
      await tester.pumpAndSettle();
      expect(find.text(tituloFaltaOPagamento('41')), findsNothing);
      expect(find.text('início'), findsOneWidget);
    });

    testWidgets('pedido de outra conta não aparece', (tester) async {
      _alto(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: PagamentoPixScreen(
            orderId: '41',
            lerPedido:
                (_) => Stream.value(
                  PedidoParaPagar(
                    numero: '41',
                    userId: 'bia',
                    pagamento: _pagamento(),
                  ),
                ),
            abrir: (_) {},
            contaDaVez: (_) => 'ana',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pedido não encontrado.'), findsOneWidget);
    });
  });
}
