// L34: a compra termina no WhatsApp da unidade. Divisão por unidade,
// mensagem e conferência do estoque são funções puras (sem Firebase).

import 'package:app_loja_digital/core/platform_contact.dart';
import 'package:app_loja_digital/models/address.dart';
import 'package:app_loja_digital/models/cart_manager.dart';
import 'package:app_loja_digital/models/cart_product.dart';
import 'package:app_loja_digital/models/delivery_option.dart';
import 'package:app_loja_digital/models/delivery_zone.dart';
import 'package:app_loja_digital/models/item_size.dart';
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
}
