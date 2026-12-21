import 'dart:async';

import 'package:app_loja_digital/models/item_size.dart';
import 'package:app_loja_digital/models/mudanca_de_estoque.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/screens/stock/cartao_de_estoque.dart';
import 'package:app_loja_digital/services/estoque_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

List<Map<String, dynamic>> tamanhos(int m, {int g = 0}) => [
  {
    'name': 'M',
    'price': 10,
    'stockByLocation': {'principal': m},
  },
  {
    'name': 'G',
    'price': 12,
    'stockByLocation': {'principal': g, 'centro': 4},
  },
];

int estoqueDe(
  List<Map<String, dynamic>> sizes,
  String nome, [
  String loc = 'principal',
]) => ItemSize.fromMap(sizes.firstWhere((s) => s['name'] == nome)).stockAt(loc);

/// Banco falso: guarda `sizes` e aplica cada mudança no número **de lá**,
/// como a transação do Firestore.
class BancoFalso implements GravadorDeEstoque {
  BancoFalso(this.sizes);

  List<Map<String, dynamic>> sizes;
  final List<Map<String, String>> mudancas = [];
  bool semRede = false;
  RecusaDoEstoque? erro;
  final historicoFalso = StreamController<List<MovimentoDeEstoque>>.broadcast();

  @override
  Future<MudancaFeita> mudar(
    String productId, {
    required String variante,
    required String locationId,
    required MotivoDeEstoque motivo,
    int? soma,
    int? fixar,
  }) async {
    if (semRede) throw semConexao;
    if (erro != null) throw erro!;
    final (novos, feita) = aplicarMudanca(
      sizes,
      variante: variante,
      locationId: locationId,
      motivo: motivo,
      soma: soma,
      fixar: fixar,
    );
    sizes = novos;
    mudancas.add(novaMudanca(motivo));
    return feita;
  }

  @override
  Stream<List<MovimentoDeEstoque>> historico(
    String productId, {
    int limite = 30,
  }) => historicoFalso.stream;
}

void main() {
  group('aplicarMudanca (o número do banco)', () {
    test('entrada soma; venda e perda tiram; correção fixa', () {
      var (s, f) = aplicarMudanca(
        tamanhos(5),
        variante: 'M',
        locationId: 'principal',
        motivo: MotivoDeEstoque.entrada,
        soma: 10,
      );
      expect(estoqueDe(s, 'M'), 15);
      expect(f.diferenca, 10);
      (s, f) = aplicarMudanca(
        s,
        variante: 'M',
        locationId: 'principal',
        motivo: MotivoDeEstoque.vendaBalcao,
        soma: -3,
      );
      expect(estoqueDe(s, 'M'), 12);
      (s, f) = aplicarMudanca(
        s,
        variante: 'M',
        locationId: 'principal',
        motivo: MotivoDeEstoque.correcao,
        fixar: 7,
      );
      expect(estoqueDe(s, 'M'), 7);
      expect(f.diferenca, -5);
    });

    test('só mexe na variante e na unidade escolhidas', () {
      final (s, _) = aplicarMudanca(
        tamanhos(5, g: 2),
        variante: 'G',
        locationId: 'principal',
        motivo: MotivoDeEstoque.perda,
        soma: -1,
      );
      expect(estoqueDe(s, 'G'), 1);
      expect(estoqueDe(s, 'G', 'centro'), 4);
      expect(estoqueDe(s, 'M'), 5);
    });

    test('venda maior que o estoque é recusada: "Só há N em estoque."', () {
      expect(
        () => aplicarMudanca(
          tamanhos(2),
          variante: 'M',
          locationId: 'principal',
          motivo: MotivoDeEstoque.vendaBalcao,
          soma: -3,
        ),
        throwsA(
          isA<RecusaDoEstoque>().having(
            (r) => r.mensagem,
            'mensagem',
            'Só há 2 em estoque.',
          ),
        ),
      );
    });

    test('variante apagada por outra pessoa', () {
      expect(
        () => aplicarMudanca(
          tamanhos(2),
          variante: 'P',
          locationId: 'principal',
          motivo: MotivoDeEstoque.entrada,
          soma: 1,
        ),
        throwsA(same(varianteApagada)),
      );
    });

    test('formato antigo (stock único) vira a unidade padrão', () {
      final (s, f) = aplicarMudanca(
        [
          {'name': 'U', 'price': 1, 'stock': 4},
        ],
        variante: 'U',
        locationId: 'principal',
        motivo: MotivoDeEstoque.vendaBalcao,
        soma: -1,
      );
      expect(f.antes, 4);
      expect(estoqueDe(s, 'U'), 3);
    });

    test('duas pessoas mexendo juntas: somam-se as diferenças', () async {
      final banco = BancoFalso(tamanhos(10));
      // As duas telas abriram com 10. Uma vende 3, a outra dá entrada de 5.
      await Future.wait([
        banco.mudar(
          'p1',
          variante: 'M',
          locationId: 'principal',
          motivo: MotivoDeEstoque.vendaBalcao,
          soma: -3,
        ),
        banco.mudar(
          'p1',
          variante: 'M',
          locationId: 'principal',
          motivo: MotivoDeEstoque.entrada,
          soma: 5,
        ),
      ]);
      expect(estoqueDe(banco.sizes, 'M'), 12);
    });

    test('cada gravação leva uma mudanca nova, com o motivo do banco', () {
      final a = novaMudanca(MotivoDeEstoque.vendaBalcao);
      final b = novaMudanca(MotivoDeEstoque.vendaBalcao);
      expect(a['motivo'], 'venda_balcao');
      expect(a['id'], hasLength(20));
      expect(a['id'], isNot(b['id']));
    });

    test('rótulo dos motivos do servidor', () {
      expect(rotuloDoMotivo('produto_excluido'), 'Produto excluído');
      expect(rotuloDoMotivo('venda_balcao'), 'Venda no balcão');
      expect(rotuloDoMotivo('x'), 'Mudança');
    });
  });

  group('cartão do painel', () {
    late BancoFalso banco;
    late Product produto;

    Future<void> abrir(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CartaoDeEstoque(
                produto: produto,
                locationId: 'principal',
                gravador: banco,
                nomeDe: (uid) => uid == 'eu' ? 'Você' : 'Equipe',
                aoMudar: () {},
                mudarAlerta: (_) async {},
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Linha'));
      await tester.pumpAndSettle();
    }

    Future<void> lancar(
      WidgetTester tester,
      String botao,
      String quantidade, {
      int qual = 0,
    }) async {
      await tester.tap(find.text(botao).at(qual));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('quantidade')),
        quantidade,
      );
      await tester.tap(find.text('Gravar'));
      await tester.pumpAndSettle();
    }

    setUp(() {
      banco = BancoFalso([
        {
          'name': 'M',
          'price': 10,
          'stockByLocation': {'principal': 0},
        },
      ]);
      produto = Product(
        id: 'p1',
        name: 'Linha',
        sizes: [
          ItemSize(name: 'M', price: 10, stockByLocation: {'principal': 0}),
        ],
      );
    });

    testWidgets('10 de entrada e 3 de venda: fica 7', (tester) async {
      await abrir(tester);
      await lancar(tester, 'Entrada', '10');
      expect(find.text('10'), findsOneWidget);
      expect(
        find.textContaining('Entrada (+10): M fica com 10.'),
        findsOneWidget,
      );
      await lancar(tester, 'Venda no balcão', '3');
      expect(find.text('7'), findsOneWidget);
      expect(estoqueDe(banco.sizes, 'M'), 7);
      expect(banco.mudancas.map((m) => m['motivo']), [
        'entrada',
        'venda_balcao',
      ]);
    });

    testWidgets('venda maior que o estoque é recusada e nada muda', (
      tester,
    ) async {
      await abrir(tester);
      await lancar(tester, 'Entrada', '2');
      await lancar(tester, 'Venda no balcão', '5');
      expect(find.text('Só há 2 em estoque.'), findsOneWidget);
      expect(estoqueDe(banco.sizes, 'M'), 2);
    });

    testWidgets('"Desfazer" grava o contrário com o mesmo motivo', (
      tester,
    ) async {
      await abrir(tester);
      await lancar(tester, 'Entrada', '10');
      await lancar(tester, 'Venda no balcão', '3');
      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      expect(estoqueDe(banco.sizes, 'M'), 10);
      expect(banco.mudancas.last['motivo'], 'venda_balcao');
      expect(find.textContaining('Desfeito'), findsOneWidget);
      // O desfazer não oferece desfazer de novo.
      expect(find.text('Desfazer'), findsNothing);
    });

    testWidgets('"Desfazer" some depois de 5 segundos', (tester) async {
      await abrir(tester);
      await lancar(tester, 'Entrada', '1');
      expect(find.text('Desfazer'), findsOneWidget);
      await tester.pump(tempoDoDesfazer + const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Desfazer'), findsNothing);
    });

    testWidgets(
      '"Desfazer" funciona com o cartão já refeito (a lista reordenou)',
      (tester) async {
        var mostrar = true;
        late StateSetter mudarTela;
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (_, setState) {
                  mudarTela = setState;
                  if (!mostrar) return const Text('outra lista');
                  return SingleChildScrollView(
                    child: CartaoDeEstoque(
                      produto: produto,
                      locationId: 'principal',
                      gravador: banco,
                      nomeDe: (_) => 'Equipe',
                      aoMudar: () {},
                      mudarAlerta: (_) async {},
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.tap(find.text('Linha'));
        await tester.pumpAndSettle();
        await lancar(tester, 'Entrada', '6');
        // O cartão sai da árvore (o painel refez a lista) com o SnackBar na tela.
        mudarTela(() => mostrar = false);
        await tester.pump();
        await tester.tap(find.text('Desfazer'));
        await tester.pumpAndSettle();
        expect(estoqueDe(banco.sizes, 'M'), 0);
        expect(find.textContaining('Desfeito'), findsOneWidget);
      },
    );

    testWidgets(
      '"Desfazer" volta na unidade da mudança, não na escolhida depois',
      (tester) async {
        banco.sizes = [
          {
            'name': 'M',
            'price': 10,
            'stockByLocation': {'principal': 0, 'centro': 3},
          },
        ];
        produto.sizes.first.stockByLocation['centro'] = 3;
        var unidade = 'principal';
        late StateSetter mudarTela;
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (_, setState) {
                  mudarTela = setState;
                  return SingleChildScrollView(
                    child: CartaoDeEstoque(
                      produto: produto,
                      locationId: unidade,
                      gravador: banco,
                      nomeDe: (_) => 'Equipe',
                      aoMudar: () {},
                      mudarAlerta: (_) async {},
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.tap(find.text('Linha'));
        await tester.pumpAndSettle();
        await lancar(tester, 'Entrada', '10');
        mudarTela(() => unidade = 'centro');
        await tester.pump();
        await tester.tap(find.text('Desfazer'));
        await tester.pumpAndSettle();
        expect(estoqueDe(banco.sizes, 'M'), 0);
        expect(estoqueDe(banco.sizes, 'M', 'centro'), 3);
      },
    );

    testWidgets('servidor sem resposta: não afirma que não gravou', (
      tester,
    ) async {
      await abrir(tester);
      banco.erro = semResposta;
      await lancar(tester, 'Entrada', '5');
      expect(find.textContaining('Confira no Histórico'), findsOneWidget);
    });

    testWidgets('Mais → Perda e Correção', (tester) async {
      await abrir(tester);
      await lancar(tester, 'Entrada', '10');
      await tester.tap(find.text('Mais'));
      await tester.pumpAndSettle();
      await lancar(tester, 'Perda', '1');
      expect(estoqueDe(banco.sizes, 'M'), 9);
      await tester.tap(find.text('Mais'));
      await tester.pumpAndSettle();
      await lancar(tester, 'Correção', '4');
      expect(estoqueDe(banco.sizes, 'M'), 4);
      expect(banco.mudancas.map((m) => m['motivo']).skip(1), [
        'perda',
        'correcao',
      ]);
    });

    testWidgets('quantidade zero ou vazia não grava', (tester) async {
      await abrir(tester);
      await lancar(tester, 'Entrada', '0');
      expect(find.text('Digite um número, 1 ou mais.'), findsOneWidget);
      expect(banco.mudancas, isEmpty);
    });

    testWidgets('sem rede: diz que não gravou e o número fica', (tester) async {
      banco.semRede = true;
      await abrir(tester);
      await lancar(tester, 'Entrada', '5');
      expect(
        find.textContaining('Sem conexão. A mudança não foi gravada'),
        findsOneWidget,
      );
      expect(produto.sizes.first.stockAt('principal'), 0);
      expect(find.text('Total: 0'), findsOneWidget);
    });

    testWidgets('outra pessoa mexeu antes: a tela mostra o número do banco', (
      tester,
    ) async {
      await abrir(tester);
      // Outra tela vendeu e deu entrada enquanto esta estava aberta com 0.
      banco.sizes = [
        {
          'name': 'M',
          'price': 10,
          'stockByLocation': {'principal': 8},
        },
      ];
      await lancar(tester, 'Entrada', '2');
      expect(find.text('10'), findsOneWidget);
    });

    testWidgets('Histórico mostra motivo, quanto, quem e quando', (
      tester,
    ) async {
      await abrir(tester);
      await tester.tap(find.text('Histórico'));
      await tester.pump();
      banco.historicoFalso.add([
        MovimentoDeEstoque(
          variante: 'M',
          locationId: 'principal',
          delta: -3,
          depois: 7,
          motivo: 'venda_balcao',
          por: 'eu',
          em: DateTime(2026, 12, 21, 15, 4),
        ),
        MovimentoDeEstoque(
          variante: 'M',
          locationId: 'principal',
          delta: 10,
          depois: 10,
          motivo: 'entrada',
          por: 'outra',
          em: DateTime(2026, 12, 21, 14, 0),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Venda no balcão · -3'), findsOneWidget);
      expect(find.text('M · fica com 7 · Você'), findsOneWidget);
      expect(find.text('Entrada · +10'), findsOneWidget);
      expect(find.text('M · fica com 10 · Equipe'), findsOneWidget);
      expect(find.text('21/12 15:04'), findsOneWidget);
    });
  });
}
