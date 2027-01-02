import 'package:app_loja_digital/models/giro_do_estoque.dart';
import 'package:app_loja_digital/models/item_size.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/screens/giro/giro_do_estoque_screen.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 10/03/2027, meio-dia em Brasília.
final agora = DateTime.utc(2027, 3, 10, 15);

Product produto(String id, {int estoque = 1, num preco = 10, String? nome}) =>
    Product(
      id: id,
      name: nome ?? 'Produto $id',
      sizes: [
        ItemSize(
          name: 'U',
          price: preco,
          stockByLocation: {'principal': estoque},
        ),
      ],
    );

class FonteFalsa implements FonteDoGiro {
  List<SomaDoMes> somas = [];
  PrimeiroMovimento? primeiro;

  /// mês → produtos.
  Map<String, List<SomaDoProduto>> produtos = {};
  Map<String, int> desdeOCorte = {};
  Map<String, PrimeiroMovimento> primeiros = {};
  Object? erro;
  Object? erroNosVendidos;
  final perguntas = <String>[];

  @override
  Future<List<SomaDoMes>> meses(String desde) async {
    perguntas.add('meses $desde');
    if (erro != null) throw erro!;
    return [
      for (final s in somas)
        if (s.mes.compareTo(desde) >= 0) s,
    ];
  }

  @override
  Future<PrimeiroMovimento?> primeiroDaLoja() async => primeiro;

  @override
  Future<List<SomaDoProduto>> maisVendidos(
    String mes, {
    int limite = 10,
  }) async {
    perguntas.add('vendidos $mes');
    if (erroNosVendidos != null) throw erroNosVendidos!;
    return [
      for (final p in produtos[mes] ?? const <SomaDoProduto>[])
        if (p.vendeu > 0) p,
    ]..sort((a, b) => b.vendeu.compareTo(a.vendeu));
  }

  @override
  Future<List<SomaDoProduto>> produtosDoMes(String mes) async {
    perguntas.add('produtos $mes');
    return produtos[mes] ?? const [];
  }

  @override
  Future<int> vendidoDesde(String productId, DateTime desde) async {
    perguntas.add('desde $productId');
    return desdeOCorte[productId] ?? 0;
  }

  @override
  Future<PrimeiroMovimento?> primeiroDoProduto(String productId) async {
    perguntas.add('primeiro $productId');
    return primeiros[productId];
  }
}

void main() {
  group('meses', () {
    test('o mês é o de São Paulo, não o do aparelho', () {
      expect(mesDeSaoPaulo(DateTime.utc(2027, 1, 1, 2, 59)), '2026-12');
      expect(mesDeSaoPaulo(DateTime.utc(2027, 1, 1, 3)), '2027-01');
      expect(diaDeSaoPaulo(DateTime.utc(2027, 1, 1, 2)), '31/12/2026');
    });

    test('somar meses vira o ano para os dois lados', () {
      expect(somarMeses('2027-01', -1), '2026-12');
      expect(somarMeses('2026-12', 1), '2027-01');
      expect(somarMeses('2027-03', -5), '2026-10');
    });

    test('nomes', () {
      expect(nomeDoMes('2027-03'), 'Março de 2027');
      expect(mesCurto('2027-03'), 'mar');
    });

    test('só os 6 últimos; mês sem movimento entra com zero', () {
      final m = mesesDoGiro(
        const [
          SomaDoMes('2026-08', vendeu: 9),
          SomaDoMes('2026-12', vendeu: 2),
        ],
        inicio: DateTime.utc(2026, 5),
        agora: agora,
      );
      expect(m.map((s) => s.mes), [
        '2026-10',
        '2026-11',
        '2026-12',
        '2027-01',
        '2027-02',
        '2027-03',
      ]);
      expect(m.map((s) => s.vendeu), [0, 0, 2, 0, 0, 0]);
    });

    test('mês de antes de a história começar não aparece como zero', () {
      final m = mesesDoGiro(
        const [SomaDoMes('2027-02', entrou: 5)],
        inicio: DateTime.utc(2027, 2, 20),
        agora: agora,
      );
      expect(m.map((s) => s.mes), ['2027-02', '2027-03']);
    });

    test('início: o primeiro movimento, ou o primeiro mês se só o preço '
        'mudou antes', () {
      final mov = DateTime.utc(2027, 2, 20);
      expect(inicioDaHistoria(null, const []), isNull);
      expect(inicioDaHistoria(mov, const [SomaDoMes('2027-02')]), mov);
      expect(
        inicioDaHistoria(mov, const [
          SomaDoMes('2027-02'),
          SomaDoMes('2027-01'),
        ]),
        DateTime.utc(2027, 1, 1, 3),
      );
      expect(
        inicioDaHistoria(null, const [SomaDoMes('2027-01')]),
        DateTime.utc(2027, 1, 1, 3),
      );
    });

    test('documento do banco com campo torto vira zero', () {
      final s = SomaDoMes.doMapa('2027-01', {
        'entrou': 3.0,
        'vendeu': 'x',
        'variacaoDoValorEmCentavos': -250,
      });
      expect((s.entrou, s.vendeu, s.perdeu), (3, 0, 0));
      expect(s.variacaoEmCentavos, -250);
    });
  });

  group('valor', () {
    test('fim de cada mês = hoje menos o que mudou depois', () {
      const meses = [
        SomaDoMes('2027-01', variacaoEmCentavos: 10000),
        SomaDoMes('2027-02', variacaoEmCentavos: -3000),
        SomaDoMes('2027-03', variacaoEmCentavos: 500),
      ];
      expect(valorNoFimDeCadaMes(meses, 7500), [10000, 7000, 7500]);
      expect(valorNoFimDeCadaMes(const [], 7500), isEmpty);
    });

    test('valor em centavos igual à conta do servidor', () {
      expect(valorEmCentavos(produto('a', preco: 0.1, estoque: 3)), 30);
      expect(valorEmCentavos(produto('a', preco: 19.99, estoque: 7)), 13993);
    });

    test('eixo com passo redondo e no máximo 5 linhas', () {
      for (final n in [0, 1, 4, 7, 12, 99, 1000, 54321]) {
        final p = passoDoEixo(n);
        expect(p * 4, greaterThanOrEqualTo(n), reason: '$n');
      }
      expect(passoDoEixo(7), 2);
      expect(passoDoEixo(1000), 500);
      expect(passoDoEixo(54321), 20000);
    });
  });

  group('parados', () {
    late FonteFalsa fonte;
    setUp(() => fonte = FonteFalsa());

    // 60 dias antes de 10/03 é 09/01: o mês do corte é janeiro.
    Future<List<String?>> achar(List<Product> ps) async =>
        (await acharParados(fonte, ps, agora)).map((p) => p.id).toList();

    test(
      'vendeu depois do corte não é parado; sem estoque também não',
      () async {
        fonte.produtos = {
          '2027-02': const [SomaDoProduto('vendeu', vendeu: 1)],
        };
        expect(
          await achar([
            produto('vendeu'),
            produto('zerado', estoque: 0),
            produto('parado'),
          ]),
          ['parado'],
        );
        // Ninguém com dúvida: só as leituras por mês.
        expect(fonte.perguntas, [
          'produtos 2027-01',
          'produtos 2027-02',
          'produtos 2027-03',
        ]);
      },
    );

    test('venda no mês do corte: vale o dia', () async {
      fonte.produtos = {
        '2027-01': const [
          SomaDoProduto('antes', vendeu: 2),
          SomaDoProduto('depois', vendeu: 2),
        ],
      };
      fonte.desdeOCorte = {'depois': 1};
      expect(await achar([produto('antes'), produto('depois')]), ['antes']);
    });

    test('produto novo não é parado; reposição de um antigo é', () async {
      fonte.produtos = {
        '2027-03': const [
          SomaDoProduto('novo', entrou: 5),
          SomaDoProduto('reposto', entrou: 5),
          SomaDoProduto('deAntes', entrou: 5),
        ],
      };
      fonte.primeiros = {
        'novo': PrimeiroMovimento(em: DateTime.utc(2027, 3, 5), antes: 0),
        'reposto': PrimeiroMovimento(em: DateTime.utc(2026, 12, 5), antes: 0),
        // Já tinha estoque quando a história começou a registrá-lo.
        'deAntes': PrimeiroMovimento(em: DateTime.utc(2027, 3, 5), antes: 3),
      };
      expect(
        await achar([produto('novo'), produto('reposto'), produto('deAntes')]),
        unorderedEquals(['reposto', 'deAntes']),
      );
    });

    test('mais dinheiro parado primeiro; passa de um lote', () async {
      final ps = [for (var i = 0; i < 45; i++) produto('$i', preco: i + 1)];
      final r = await achar(ps);
      expect(r, hasLength(45));
      expect(r.first, '44');
      expect(r.last, '0');
    });

    test('só com 60 dias de história', () {
      expect(
        paradosSoEm(DateTime.utc(2027, 2, 1), agora),
        DateTime.utc(2027, 4, 2),
      );
      expect(paradosSoEm(DateTime.utc(2027, 1, 9, 15), agora), isNull);
    });
  });

  group('tela em 360 px', () {
    late FonteFalsa fonte;
    late List<Product> catalogo;

    setUp(() {
      fonte =
          FonteFalsa()
            ..primeiro = PrimeiroMovimento(
              em: DateTime.utc(2026, 12, 5, 15),
              antes: 0,
            )
            ..somas = const [
              SomaDoMes(
                '2026-12',
                entrou: 1200,
                vendeu: 300,
                perdeu: 2,
                variacaoEmCentavos: 1000000,
              ),
              SomaDoMes(
                '2027-02',
                entrou: 10,
                vendeu: -1,
                variacaoEmCentavos: 5000,
              ),
            ]
            ..produtos = const {
              '2026-12': [
                SomaDoProduto('linha', nome: 'Linha velha', vendeu: 40),
                SomaDoProduto('foi', nome: 'Botão', vendeu: 5),
              ],
            };
      catalogo = [
        produto('linha', nome: 'Linha azul', estoque: 100, preco: 110),
      ];
    });

    Future<void> abrir(
      WidgetTester tester, {
      double letra = 1,
      bool podeVer = true,
      bool variasUnidades = false,
    }) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(letra)),
                  child: GiroDoEstoqueScreen(
                    fonte: fonte,
                    podeVer: podeVer,
                    variasUnidades: variasUnidades,
                    lerProdutos: () async => catalogo,
                    agora: () => agora,
                  ),
                ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> rolarAte(WidgetTester tester, Finder f) async {
      await tester.scrollUntilVisible(
        f,
        150,
        scrollable:
            find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.byType(Scrollable),
                )
                .first,
      );
      await tester.pumpAndSettle();
    }

    for (final letra in [1.0, 1.5]) {
      testWidgets('as três abas cabem, letra $letra', (tester) async {
        await abrir(tester, letra: letra, variasUnidades: true);
        expect(find.byType(BarChart), findsOneWidget);
        await rolarAte(tester, find.textContaining('Conta desde 05/12/2026'));
        expect(find.textContaining('Soma todas as unidades'), findsOneWidget);

        await tester.tap(find.text('O que gira'));
        await tester.pumpAndSettle();
        await rolarAte(tester, find.textContaining('Conta desde'));

        await tester.tap(find.text('Quanto vale'));
        await tester.pumpAndSettle();
        expect(find.byType(LineChart), findsOneWidget);
        await rolarAte(tester, find.textContaining('Conta desde'));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('entrou e saiu: lista, perda e balão com o número', (
      tester,
    ) async {
      await abrir(tester);
      // As outras abas só leem quando abertas.
      expect(fonte.perguntas, ['meses 2026-10']);
      expect(find.text('Perda no período: 2 unidades.'), findsOneWidget);
      final grafico = tester.widget<BarChart>(find.byType(BarChart)).data;
      expect(grafico.barGroups, hasLength(4)); // dez, jan (zero), fev, mar
      // Soma negativa não desenha para baixo.
      expect(grafico.barGroups[2].barRods[1].toY, 0);
      final balao = grafico.barTouchData.touchTooltipData.getTooltipItem;
      final g = grafico.barGroups.first;
      expect(
        balao(g, 0, g.barRods[1], 1)!.text,
        'Dezembro de 2026\nVendeu 300',
      );
      expect(find.text('Março de 2027 (até agora)'), findsOneWidget);
      await rolarAte(tester, find.text('Entrou 1200 · Vendeu 300 · Perdeu 2'));
      expect(
        find.textContaining('Houve mais cancelamentos que vendas'),
        findsOneWidget,
      );
    });

    testWidgets('tocar na coluna abre o balão', (tester) async {
      await abrir(tester);
      await tester.tapAt(tester.getCenter(find.byType(BarChart)));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('quanto vale: hoje e o fim de cada mês', (tester) async {
      await abrir(tester);
      await tester.tap(find.text('Quanto vale'));
      await tester.pumpAndSettle();
      final linha = tester.widget<LineChart>(find.byType(LineChart)).data;
      // Hoje 11.000; fevereiro somou 50.
      expect(linha.lineBarsData.single.spots.map((s) => s.y), [
        10950,
        10950,
        11000,
        11000,
      ]);
      final barra = linha.lineBarsData.single;
      final balao = linha.lineTouchData.touchTooltipData.getTooltipItems([
        LineBarSpot(barra, 0, barra.spots.first),
      ]);
      expect(balao.single!.text, contains('10.950,00'));
      await rolarAte(tester, find.text('Dezembro de 2026'));
      expect(find.textContaining('10.950,00'), findsWidgets);
    });

    testWidgets('o que gira: escolhe o mês, nome de agora e excluído', (
      tester,
    ) async {
      await abrir(tester);
      await tester.tap(find.text('O que gira'));
      await tester.pumpAndSettle();
      expect(find.text('Nenhuma venda em março de 2027.'), findsOneWidget);
      // História de 05/12 a 10/03: já há 60 dias.
      expect(find.text('Linha azul'), findsOneWidget);
      expect(find.textContaining('100 unidades'), findsOneWidget);

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dezembro de 2026').last);
      await tester.pumpAndSettle();
      expect(find.text('40'), findsOneWidget);
      expect(find.text('Linha azul'), findsNWidgets(2));
      expect(find.text('Botão (excluído)'), findsOneWidget);
    });

    testWidgets('menos de 60 dias: esconde os parados e diz por quê', (
      tester,
    ) async {
      fonte
        ..primeiro = PrimeiroMovimento(
          em: DateTime.utc(2027, 2, 1, 15),
          antes: 0,
        )
        ..somas = const [SomaDoMes('2027-02', entrou: 1)];
      await abrir(tester);
      await tester.tap(find.text('O que gira'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Ainda não há 60 dias de história'),
        findsOneWidget,
      );
      expect(find.textContaining('02/04/2027'), findsOneWidget);
      expect(fonte.perguntas.where((p) => p.startsWith('produtos')), isEmpty);
    });

    testWidgets('sem história', (tester) async {
      fonte
        ..primeiro = null
        ..somas = [];
      await abrir(tester);
      expect(
        find.textContaining('Os gráficos começam a contar em 10/03/2027'),
        findsOneWidget,
      );
      expect(find.byType(BarChart), findsNothing);
    });

    testWidgets('falha mostra a frase e "Tentar de novo" resolve', (
      tester,
    ) async {
      fonte.erro = const FalhaDoGiro('Sem conexão.');
      await abrir(tester);
      expect(find.text('Sem conexão.'), findsOneWidget);
      fonte.erro = null;
      await tester.tap(find.text('Tentar de novo'));
      await tester.pumpAndSettle();
      expect(find.byType(BarChart), findsOneWidget);
    });

    testWidgets('só os mais vendidos falham: o resto da aba continua', (
      tester,
    ) async {
      fonte.erroNosVendidos = StateError('x');
      await abrir(tester);
      await tester.tap(find.text('O que gira'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Não deu para carregar'), findsOneWidget);
      expect(find.text('Linha azul'), findsOneWidget);
      fonte.erroNosVendidos = null;
      await tester.tap(find.text('Tentar de novo'));
      await tester.pumpAndSettle();
      expect(find.text('Nenhuma venda em março de 2027.'), findsOneWidget);
    });

    testWidgets('sem permissão não lê nada', (tester) async {
      await abrir(tester, podeVer: false);
      expect(find.textContaining('não tem permissão'), findsOneWidget);
      expect(fonte.perguntas, isEmpty);
    });
  });
}
