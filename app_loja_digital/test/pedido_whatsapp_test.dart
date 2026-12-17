// L34: a compra termina no WhatsApp da unidade. Divisão por unidade,
// mensagem e conferência do estoque são funções puras (sem Firebase).

import 'dart:async';

import 'package:app_loja_digital/core/platform_contact.dart';
import 'package:app_loja_digital/models/address.dart';
import 'package:app_loja_digital/models/cart_manager.dart';
import 'package:app_loja_digital/models/cart_product.dart';
import 'package:app_loja_digital/models/delivery_option.dart';
import 'package:app_loja_digital/models/delivery_zone.dart';
import 'package:app_loja_digital/models/item_size.dart';
import 'package:app_loja_digital/models/payment_manager.dart';
import 'package:app_loja_digital/models/pedido_whatsapp.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/models/store.dart';
import 'package:flutter_test/flutter_test.dart';

/// O intl separa "R$" do valor com espaço inquebrável; aqui vira espaço.
String plano(String s) => s.replaceAll('\u00a0', ' ');

Product produto(String id, String nome, List<ItemSize> opcoes) =>
    Product(id: id, name: nome, sizes: opcoes);

ItemSize opcao(String nome, num preco, Map<String, int> estoque) =>
    ItemSize(name: nome, price: preco, stockByLocation: estoque);

CartProduct item(
  Product p,
  String opcao, {
  int qtd = 1,
  String loc = 'centro',
}) {
  p.selectedSize = p.findSize(opcao);
  return CartProduct.fromProduct(p, locationId: loc)..quantity = qtd;
}

final centro = Store(
  id: 'centro',
  name: 'Centro',
  phone: '(51) 99999-8888',
  offersPickup: true,
);
final bairro = Store(id: 'bairro', name: 'Bairro', phone: '51 3333-4444');
final semNumero = Store(id: 'sem', name: 'Sem número', phone: '');

final endereco = Address(
  street: 'Rua Ângelo São João',
  number: '10',
  complement: 'ap 2',
  district: 'Centro',
  city: 'Novo Hamburgo',
  state: 'RS',
  zipCode: '93010000',
);

DeliveryOption retirada(Store u) => DeliveryOption.forLocation(
  u,
  null,
).firstWhere((o) => o.method == DeliveryMethods.pickup);

final linha = produto('linha', 'Linha de costura', [
  opcao('Azul-céu', 12.5, {'centro': 10, 'bairro': 3}),
]);
final agulha = produto('agulha', 'Agulha nº 9', [
  opcao('', 3.9, {'centro': 5, 'bairro': 5}),
]);

void main() {
  group('número do WhatsApp da unidade', () {
    test('celular com e sem 55 dá o mesmo número do wa.me', () {
      expect(numeroDoWhatsapp('(51) 99999-8888'), '5551999998888');
      expect(numeroDoWhatsapp('+55 (51) 99999-8888'), '5551999998888');
      expect(numeroDoWhatsapp('5551999998888'), '5551999998888');
    });

    test('fixo com DDD vale; curto ou vazio é sem número', () {
      expect(numeroDoWhatsapp('51 3333-4444'), '555133334444');
      expect(numeroDoWhatsapp('9999-8888'), isNull);
      expect(numeroDoWhatsapp(''), isNull);
      expect(numeroDoWhatsapp('sem telefone'), isNull);
    });
  });

  group('mensagem', () {
    test(
      'uma unidade, retirada: acentos, quebra de linha, variante e real',
      () {
        final pedidos = dividirPorUnidade(
          itens: [item(linha, 'Azul-céu', qtd: 2), item(agulha, '')],
          unidades: [centro],
          entrega: retirada(centro),
          endereco: endereco,
        );
        expect(pedidos, hasLength(1));
        final texto = montarMensagem(
          loja: 'Armarinhos da Ju',
          pedido: pedidos.single,
        );
        expect(
          plano(texto),
          'Olá! Quero este pedido da Armarinhos da Ju:\n'
          '\n'
          '2x Linha de costura (Azul-céu) — R\$ 25,00 (R\$ 12,50 cada)\n'
          '1x Agulha nº 9 — R\$ 3,90\n'
          '\n'
          'Entrega: Retirada na loja (Centro) — Grátis\n'
          'Total: R\$ 28,90\n'
          '\n'
          'Valores a confirmar pela loja.',
        );
      },
    );

    test('retirada não leva o endereço do cliente', () {
      final pedido =
          dividirPorUnidade(
            itens: [item(linha, 'Azul-céu')],
            unidades: [centro],
            entrega: retirada(centro),
            endereco: endereco,
            diaPreferido: DateTime(2026, 12, 18),
          ).single;
      final texto = montarMensagem(loja: 'Loja', pedido: pedido);
      expect(texto, isNot(contains('Endereço')));
      expect(texto, isNot(contains('Ângelo')));
      expect(texto, isNot(contains('Dia preferido')));
    });

    test('entrega da loja: valor, endereço e dia preferido', () {
      final zona = DeliveryZone(
        id: 'z',
        name: 'São Leopoldo',
        fee: 10,
        weekdays: [5],
      );
      final opcaoDaLoja = DeliveryOption.forLocation(
        Store(id: 'centro', name: 'Centro', offersOwnDelivery: true),
        zona,
      ).firstWhere((o) => o.method == DeliveryMethods.ownDelivery);
      final pedido =
          dividirPorUnidade(
            itens: [item(linha, 'Azul-céu')],
            unidades: [centro],
            entrega: opcaoDaLoja,
            endereco: endereco,
            diaPreferido: DateTime(2026, 12, 18),
          ).single;
      final texto = plano(montarMensagem(loja: 'Loja', pedido: pedido));
      expect(
        texto,
        contains(
          'Entrega: Entrega da loja (São Leopoldo) — R\$ 10,00\n'
          'Endereço: Rua Ângelo São João, 10 - ap 2 - Centro, '
          'Novo Hamburgo/RS - 93010-000\n'
          'Dia preferido: Sex, 18/12\n'
          'Total: R\$ 22,50',
        ),
      );
    });

    test('Correios e motoboy levam o endereço, sem dia preferido', () {
      final u = Store(
        id: 'centro',
        name: 'Centro',
        offersShipping: true,
        shippingFee: 20,
        offersUber: true,
        uberFee: 15,
      );
      for (final metodo in [DeliveryMethods.correios, DeliveryMethods.uber]) {
        final escolha = DeliveryOption.forLocation(
          u,
          null,
        ).firstWhere((o) => o.method == metodo);
        final pedido =
            dividirPorUnidade(
              itens: [item(linha, 'Azul-céu')],
              unidades: [centro],
              entrega: escolha,
              endereco: endereco,
              diaPreferido: DateTime(2026, 12, 18),
            ).single;
        final texto = montarMensagem(loja: 'Loja', pedido: pedido);
        expect(texto, contains('Endereço: Rua Ângelo São João'));
        expect(texto, isNot(contains('Dia preferido')));
        expect(texto, contains(escolha.title));
      }
    });

    test('sem entrega escolhida, sai "a combinar" e o total só dos itens', () {
      final pedido =
          dividirPorUnidade(
            itens: [item(linha, 'Azul-céu')],
            unidades: [centro],
          ).single;
      final texto = plano(montarMensagem(loja: 'Loja', pedido: pedido));
      expect(
        texto,
        contains('Entrega: a combinar com a loja\nTotal: R\$ 12,50'),
      );
    });

    test('a conta bate em centavos: itens + entrega = total', () {
      final bala = produto('bala', 'Bala', [
        opcao('Menta', 0.1, {'centro': 99}),
      ]);
      final u = Store(id: 'centro', name: 'Centro', shippingFee: 0.2);
      final correios = DeliveryOption.forLocation(
        u,
        null,
      ).firstWhere((o) => o.method == DeliveryMethods.correios);
      final pedido =
          dividirPorUnidade(
            itens: [item(bala, 'Menta', qtd: 3)],
            unidades: [centro],
            entrega: correios,
            endereco: endereco,
          ).single;
      expect(pedido.centavosDosItens, 30);
      expect(pedido.centavosDaEntrega, 20);
      expect(pedido.centavosTotal, 50);
      final texto = plano(montarMensagem(loja: 'Loja', pedido: pedido));
      expect(texto, contains('3x Bala (Menta) — R\$ 0,30 (R\$ 0,10 cada)'));
      expect(texto, contains('Total: R\$ 0,50'));
    });

    test('não leva taxa da plataforma nem dado além do pedido', () {
      final pedido =
          dividirPorUnidade(
            itens: [item(linha, 'Azul-céu')],
            unidades: [centro],
            entrega: retirada(centro),
          ).single;
      final texto = montarMensagem(loja: 'Loja', pedido: pedido).toLowerCase();
      for (final proibido in ['taxa', 'cpf', '@', 'serviço']) {
        expect(texto, isNot(contains(proibido)));
      }
    });
  });

  group('duas unidades', () {
    final pedidos = dividirPorUnidade(
      itens: [
        item(linha, 'Azul-céu', loc: 'centro'),
        item(agulha, '', qtd: 2, loc: 'bairro'),
        item(linha, 'Azul-céu', qtd: 3, loc: 'bairro'),
      ],
      unidades: [centro, bairro],
      entrega: retirada(centro),
      endereco: endereco,
    );

    test('um pedido por unidade, na ordem do carrinho', () {
      expect(pedidos.map((p) => p.unidadeId), ['centro', 'bairro']);
      expect(pedidos[0].itens, hasLength(1));
      expect(pedidos[1].itens, hasLength(2));
      expect(pedidos[0].whatsapp, '5551999998888');
      expect(pedidos[1].whatsapp, '555133334444');
    });

    test('a entrega vale para a primeira; a outra combina com a loja', () {
      expect(pedidos[0].entrega?.metodo, DeliveryMethods.pickup);
      expect(pedidos[1].entrega, isNull);
      final segunda = plano(
        montarMensagem(
          loja: 'Armarinhos da Ju',
          pedido: pedidos[1],
          variasUnidades: true,
        ),
      );
      expect(
        segunda,
        startsWith('Olá! Quero este pedido da Armarinhos da Ju (Bairro):'),
      );
      expect(segunda, contains('Entrega: a combinar com a loja'));
      // Só os itens dela: 2 × 3,90 + 3 × 12,50 = 45,30.
      expect(segunda, contains('Total: R\$ 45,30'));
      expect(
        segunda,
        isNot(contains('Linha de costura (Azul-céu) — R\$ 12,50')),
      );
    });

    test('cada link vai para o número da própria unidade', () {
      final l0 =
          linkDoPedido(loja: 'L', pedido: pedidos[0], variasUnidades: true)!;
      final l1 =
          linkDoPedido(loja: 'L', pedido: pedidos[1], variasUnidades: true)!;
      expect(l0, startsWith('https://wa.me/5551999998888?text='));
      expect(l1, startsWith('https://wa.me/555133334444?text='));
    });

    test('loja de uma unidade só não põe o nome da unidade no título', () {
      expect(nomeParaOPedido('Loja', pedidos[0], false), 'Loja');
      expect(nomeParaOPedido('Loja', pedidos[0], true), 'Loja (Centro)');
    });
  });

  group('link', () {
    test('a mensagem vai codificada (acentos e quebras) e volta igual', () {
      final pedido =
          dividirPorUnidade(
            itens: [item(linha, 'Azul-céu')],
            unidades: [centro],
            entrega: retirada(centro),
          ).single;
      final link = linkDoPedido(loja: 'Ju', pedido: pedido)!;
      expect(link, isNot(contains('\n')));
      expect(link, contains('%0A'));
      final texto = Uri.decodeComponent(link.split('?text=').last);
      expect(texto, montarMensagem(loja: 'Ju', pedido: pedido));
    });

    test('sem número na unidade: sem link, e nunca o da InfoRizz', () {
      final pedido =
          dividirPorUnidade(
            itens: [item(linha, 'Azul-céu', loc: 'sem')],
            unidades: [semNumero],
            entrega: retirada(semNumero),
          ).single;
      expect(pedido.whatsapp, isNull);
      expect(linkDoPedido(loja: 'Ju', pedido: pedido), isNull);
    });

    test('unidade que não existe mais: sem nome e sem número', () {
      final pedido =
          dividirPorUnidade(
            itens: [item(linha, 'Azul-céu', loc: 'apagada')],
            unidades: [centro],
          ).single;
      expect(pedido.unidadeNome, '');
      expect(linkDoPedido(loja: 'Ju', pedido: pedido), isNull);
    });

    test('com número, o link nunca é o da plataforma', () {
      final pedido =
          dividirPorUnidade(
            itens: [item(linha, 'Azul-céu')],
            unidades: [centro],
          ).single;
      expect(
        linkDoPedido(loja: 'Ju', pedido: pedido),
        isNot(contains(PlatformContact.whatsapp)),
      );
    });
  });

  group('conferência do estoque', () {
    Product relido(
      Product p, {
      num? preco,
      int? estoque,
      bool apagado = false,
    }) {
      final o = p.sizes.first;
      return Product(
        id: p.id,
        name: p.name,
        deleted: apagado,
        sizes: [
          ItemSize(
            name: o.name,
            price: preco ?? o.price,
            stockByLocation: {'centro': estoque ?? o.stockAt('centro')},
          ),
        ],
      );
    }

    test('tudo igual: sem aviso', () {
      final itens = [item(linha, 'Azul-céu', qtd: 2)];
      expect(conferirEstoque(itens, {'linha': relido(linha)}), isEmpty);
    });

    test('sem estoque e estoque menor que o pedido seguram o envio', () {
      final itens = [item(linha, 'Azul-céu', qtd: 4)];
      final zero = conferirEstoque(itens, {'linha': relido(linha, estoque: 0)});
      expect(zero.single.problema, ProblemaDoItem.semEstoque);
      expect(zero.single.seguraOEnvio, isTrue);
      expect(zero.single.texto, 'Linha de costura (Azul-céu): sem estoque.');
      final pouco = conferirEstoque(itens, {
        'linha': relido(linha, estoque: 3),
      });
      expect(
        pouco.single.texto,
        'Linha de costura (Azul-céu): só há 3 (você pediu 4).',
      );
    });

    test('estoque é o da unidade do item', () {
      final itens = [item(linha, 'Azul-céu', qtd: 2, loc: 'bairro')];
      // O relido só tem estoque no centro.
      final avisos = conferirEstoque(itens, {'linha': relido(linha)});
      expect(avisos.single.problema, ProblemaDoItem.semEstoque);
    });

    test('produto apagado ou que sumiu, e opção que sumiu', () {
      final itens = [item(linha, 'Azul-céu')];
      expect(
        conferirEstoque(itens, {'linha': null}).single.problema,
        ProblemaDoItem.saiuDaLoja,
      );
      expect(
        conferirEstoque(itens, {
          'linha': relido(linha, apagado: true),
        }).single.texto,
        'Linha de costura (Azul-céu): não está mais à venda.',
      );
      final outra = Product(
        id: 'linha',
        name: 'Linha de costura',
        sizes: [
          opcao('Vermelha', 12.5, {'centro': 9}),
        ],
      );
      expect(
        conferirEstoque(itens, {'linha': outra}).single.problema,
        ProblemaDoItem.opcaoSumiu,
      );
    });

    test('preço mudou: avisa sem segurar, e a mensagem sai com o atual', () {
      final cart = CartManager();
      final p = produto('fita', 'Fita', [
        opcao('Rosa', 5, {'centro': 9}),
      ]);
      cart.items.add(item(p, 'Rosa', qtd: 2));
      final novo = relido(p, preco: 6.5);
      final avisos = conferirEstoque(cart.items, {'fita': novo});
      expect(avisos.single.problema, ProblemaDoItem.precoMudou);
      expect(avisos.single.seguraOEnvio, isFalse);
      expect(
        plano(avisos.single.texto),
        'Fita (Rosa): o preço mudou de R\$ 5,00 para R\$ 6,50.',
      );

      cart.atualizarProdutos({'fita': novo});
      final pedido =
          dividirPorUnidade(itens: cart.items, unidades: [centro]).single;
      expect(
        plano(montarMensagem(loja: 'L', pedido: pedido)),
        contains('2x Fita (Rosa) — R\$ 13,00 (R\$ 6,50 cada)'),
      );
      expect(cart.totalPrice, 13);
    });

    test('produto que sumiu fica como estava no carrinho', () {
      final cart = CartManager();
      final p = produto('botao', 'Botão', [
        opcao('', 1, {'centro': 9}),
      ]);
      cart.items.add(item(p, ''));
      cart.atualizarProdutos({'botao': null});
      expect(cart.items.single.product, same(p));
    });

    test('a chave do carrinho muda com a quantidade, a opção e a unidade', () {
      final a = [item(linha, 'Azul-céu', qtd: 1)];
      final b = [item(linha, 'Azul-céu', qtd: 2)];
      final c = [item(linha, 'Azul-céu', qtd: 1, loc: 'bairro')];
      expect(chaveDoCarrinho(a), isNot(chaveDoCarrinho(b)));
      expect(chaveDoCarrinho(a), isNot(chaveDoCarrinho(c)));
      expect(chaveDoCarrinho(a), chaveDoCarrinho([item(linha, 'Azul-céu')]));
    });
  });

  group('revisão da L34', () {
    test('zeros à frente saem antes de contar (0 do DDD e de operadora)', () {
      expect(numeroDoWhatsapp('(051) 99999-8888'), '5551999998888');
      expect(numeroDoWhatsapp('0 51 3333-4444'), '555133334444');
      expect(numeroDoWhatsapp('000 9999-8888'), isNull);
    });

    test('com "+" e outro país vai como está, sem ganhar 55', () {
      expect(numeroDoWhatsapp('+1 415 555 1234'), '14155551234');
      expect(numeroDoWhatsapp('+351 912 345 678'), '351912345678');
      expect(numeroDoWhatsapp('+1 555'), isNull);
    });

    test('DDD 55 certo com e sem +55', () {
      expect(numeroDoWhatsapp('(55) 99999-8888'), '5555999998888');
      expect(numeroDoWhatsapp('+55 55 99999-8888'), '5555999998888');
      expect(numeroDoWhatsapp('55 3222-1111'), '555532221111');
      expect(numeroDoWhatsapp('+55 (55) 3222-1111'), '555532221111');
    });

    test('o link usa o número pronto (o de fora não ganha 55)', () {
      final eua = Store(id: 'eua', name: 'EUA', phone: '+1 415 555 1234');
      final pedido =
          dividirPorUnidade(
            itens: [item(linha, 'Azul-céu', loc: 'eua')],
            unidades: [eua],
          ).single;
      expect(
        linkDoPedido(loja: 'Ju', pedido: pedido),
        startsWith('https://wa.me/14155551234?text='),
      );
    });

    test('duas linhas iguais somam antes de comparar: um aviso só', () {
      final p = produto('fio', 'Fio', [
        opcao('Preto', 2, {'centro': 1}),
      ]);
      final itens = [item(p, 'Preto'), item(p, 'Preto')];
      final avisos = conferirEstoque(itens, {'fio': p});
      expect(avisos, hasLength(1));
      expect(avisos.single.problema, ProblemaDoItem.semEstoque);
      expect(avisos.single.texto, 'Fio (Preto): só há 1 (você pediu 2).');
    });

    test('linhas iguais com preço novo: um aviso de preço só', () {
      final p = produto('fio', 'Fio', [
        opcao('Preto', 2, {'centro': 9}),
      ]);
      final itens = [item(p, 'Preto'), item(p, 'Preto')];
      final novo = produto('fio', 'Fio', [
        opcao('Preto', 3, {'centro': 9}),
      ]);
      final avisos = conferirEstoque(itens, {'fio': novo});
      expect(avisos.single.problema, ProblemaDoItem.precoMudou);
    });

    test('mesma opção em unidades diferentes não soma', () {
      final itens = [
        item(linha, 'Azul-céu', qtd: 3, loc: 'bairro'),
        item(linha, 'Azul-céu', qtd: 3, loc: 'centro'),
      ];
      expect(conferirEstoque(itens, {'linha': linha}), isEmpty);
    });

    test('motoboy sem estimativa: "a calcular" e não soma no total', () {
      final u = Store(id: 'centro', name: 'Centro', offersUber: true);
      final motoboy = DeliveryOption.forLocation(
        u,
        null,
      ).firstWhere((o) => o.method == DeliveryMethods.uber);
      expect(motoboy.fee, 0);
      final pedido =
          dividirPorUnidade(
            itens: [item(linha, 'Azul-céu')],
            unidades: [centro],
            entrega: motoboy,
            endereco: endereco,
          ).single;
      expect(pedido.centavosDaEntrega, 0);
      final texto = plano(montarMensagem(loja: 'L', pedido: pedido));
      expect(texto, contains('Entrega: Motoboy (Uber) — a calcular'));
      expect(texto, contains('Total: R\$ 12,50'));
      expect(texto, isNot(contains('Grátis')));
    });

    test('Grátis só quando a loja definiu zero (retirada, Correios 0)', () {
      expect(rotuloDaEntrega(DeliveryMethods.pickup, 0), 'Grátis');
      expect(rotuloDaEntrega(DeliveryMethods.correios, 0), 'Grátis');
      expect(rotuloDaEntrega(DeliveryMethods.uber, 0), textoACalcular);
      expect(plano(rotuloDaEntrega(DeliveryMethods.uber, 15)), 'R\$ 15,00');
    });

    test('aviso da unidade sem WhatsApp (texto do Head)', () {
      final pedido =
          dividirPorUnidade(
            itens: [item(linha, 'Azul-céu', loc: 'sem')],
            unidades: [semNumero],
          ).single;
      expect(
        avisoUnidadeSemWhatsapp('Armarinhos da Ju', pedido),
        'Armarinhos da Ju (Sem número): esta unidade ainda não tem WhatsApp. '
        'Estes itens não vão no pedido.',
      );
    });

    test('rotas de cartão não abrem com o pagamento desligado', () {
      expect(kPagamentoNoSite, isFalse);
      expect(rotaAberta('/payment_methods'), '/base');
      expect(rotaAberta('/add_card'), '/base');
      expect(rotaAberta('/cart'), '/cart');
      expect(rotaAberta(null), isNull);
      expect(
        rotaAberta('/payment_methods', pagamentoNoSite: true),
        '/payment_methods',
      );
    });
  });

  group('pôr no carrinho com rede lenta (revisão da L34)', () {
    late _LinhasFalsas banco;
    late CartManager cart;
    late Product blusa;

    setUp(() async {
      banco = _LinhasFalsas();
      cart = CartManager(linhas: banco);
      cart.trocarConta('ana');
      await Future<void>.delayed(Duration.zero);
      blusa = produto('blusa', 'Blusa', [
        opcao('M', 50, {'centro': 9}),
      ]);
      blusa.selectedSize = blusa.findSize('M');
    });

    test('dois toques seguidos: uma linha só, com quantidade 2', () async {
      banco.segurar = true;
      final t1 = cart.addToCart(blusa, locationId: 'centro');
      final t2 = cart.addToCart(blusa, locationId: 'centro');
      expect(cart.items, hasLength(1));
      expect(cart.items.single.quantity, 2);
      banco.soltar('id1');
      expect(await t1, isTrue);
      expect(await t2, isTrue);
      expect(banco.criadas, 1);
      expect(banco.quantidades, {'id1': 2});
      expect(cart.items.single.id, 'id1');
    });

    test('depois de nascer, o toque grava a quantidade direto', () async {
      await cart.addToCart(blusa, locationId: 'centro');
      await cart.addToCart(blusa, locationId: 'centro');
      expect(banco.criadas, 1);
      expect(banco.quantidades, {'id1': 2});
    });

    test('gravação falhou: a linha sai da tela, sem fantasma', () async {
      banco.falhar = true;
      final ok = await cart.addToCart(blusa, locationId: 'centro');
      expect(ok, isFalse);
      expect(cart.items, isEmpty);
    });

    test(
      'tirada do carrinho enquanto nascia: o documento também sai',
      () async {
        banco.segurar = true;
        final t = cart.addToCart(blusa, locationId: 'centro');
        await cart.decrement(cart.items.single);
        expect(cart.items, isEmpty);
        banco.soltar('id1');
        await t;
        expect(banco.apagadas, ['id1']);
      },
    );

    test('o carrinho da conta é lido pelo mesmo caminho', () async {
      expect(banco.lidas, ['loja_ju/ana']);
    });

    test('mudar a quantidade falhou: devolve false e a tela volta', () async {
      await cart.addToCart(blusa, locationId: 'centro');
      banco.falharQuantidade = true;
      final ok = await cart.addToCart(blusa, locationId: 'centro');
      expect(ok, isFalse);
      expect(cart.items.single.quantity, 1);
    });

    test('nasceu, mas a soma dos toques não gravou: fica com 1', () async {
      banco.segurar = true;
      final t1 = cart.addToCart(blusa, locationId: 'centro');
      final t2 = cart.addToCart(blusa, locationId: 'centro');
      banco.falharQuantidade = true;
      banco.soltar('id1');
      expect(await t1, isFalse);
      expect(await t2, isTrue);
      expect(cart.items.single.quantity, 1);
      expect(cart.items.single.id, 'id1');
    });
  });
}

class _LinhasFalsas implements LinhasDoCarrinho {
  bool segurar = false;
  bool falhar = false;
  bool falharQuantidade = false;
  int criadas = 0;
  final Map<String, int> quantidades = {};
  final List<String> apagadas = [];
  final List<String> lidas = [];
  Completer<String>? _pendente;

  void soltar(String id) => _pendente!.complete(id);

  @override
  Future<List<CartProduct>> ler(String loja, String uid) async {
    lidas.add('$loja/$uid');
    return [];
  }

  @override
  Future<String> criar(String loja, String uid, Map<String, dynamic> linha) {
    if (falhar) return Future.error(Exception('sem rede'));
    criadas++;
    if (segurar) return (_pendente = Completer<String>()).future;
    return Future.value('id$criadas');
  }

  @override
  Future<void> mudarQuantidade(
    String loja,
    String uid,
    String id,
    int qtd,
  ) async {
    if (falharQuantidade) throw Exception('sem rede');
    quantidades[id] = qtd;
  }

  @override
  Future<void> apagar(String loja, String uid, String id) async =>
      apagadas.add(id);
}
