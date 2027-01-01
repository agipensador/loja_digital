import 'dart:async';
import 'dart:convert';

import 'package:app_loja_digital/models/item_size.dart';
import 'package:app_loja_digital/models/mudanca_de_estoque.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/models/product_manager.dart';
import 'package:app_loja_digital/models/staff_member.dart' show Perm;
import 'package:app_loja_digital/models/store.dart';
import 'package:app_loja_digital/models/stores_manager.dart';
import 'package:app_loja_digital/models/supplier.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:app_loja_digital/screens/edit_product/edit_product_screen.dart';
import 'package:app_loja_digital/services/banco_do_produto.dart';
import 'package:app_loja_digital/services/image_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

/// Banco em memória: roda o mesmo `montar` que a transação roda.
class _Banco implements BancoDoProduto {
  final docs = <String, Map<String, dynamic>>{};
  final apagadas = <String>[];
  final camposGravados = <Map<String, dynamic>>[];
  int ids = 0, fotos = 0;

  /// Roda entre a leitura da tela e a gravação.
  void Function()? noMeio;
  Object? falhaAoGravar;
  Object? falhaNaFoto;

  /// Grava, mas só responde quando completar.
  Completer<void>? seguraResposta;

  /// Grava e depois diz que falhou.
  bool gravaEFalha = false;

  @override
  String novoId() => 'novo${ids++}';

  @override
  Future<UploadedImage> subirFoto(String productId, XFile foto) async {
    if (falhaNaFoto != null) throw falhaNaFoto!;
    fotos++;
    return UploadedImage('$productId/f$fotos', '$productId/t$fotos');
  }

  @override
  Future<void> apagarFoto(String url) async => apagadas.add(url);

  @override
  Future<Map<String, dynamic>> gravar(String id, MontarProduto montar) async {
    if (falhaAoGravar != null) throw falhaAoGravar!;
    noMeio?.call();
    noMeio = null;
    final atual = docs[id];
    final campos = montar(atual);
    if (campos != null) {
      camposGravados.add(campos);
      docs[id] =
          jsonDecode(jsonEncode({...?atual, ...campos}))
              as Map<String, dynamic>;
    }
    final ficou = docs[id]!;
    await seguraResposta?.future;
    if (gravaEFalha) {
      gravaEFalha = false;
      throw FirebaseException(plugin: 'x', code: 'unavailable');
    }
    return ficou;
  }

  void vender(String id, String variante, int quantos, {String unidade = 'a'}) {
    final (sizes, _) = aplicarMudanca(
      docs[id]!['sizes'] as List<dynamic>,
      variante: variante,
      locationId: unidade,
      motivo: MotivoDeEstoque.vendaBalcao,
      soma: -quantos,
    );
    docs[id] = {
      ...docs[id]!,
      'sizes': sizes,
      'mudanca': novaMudanca(MotivoDeEstoque.vendaBalcao),
    };
  }

  Map<String, int> estoque(String id, {String unidade = 'a'}) => {
    for (final s in docs[id]!['sizes'] as List)
      (s as Map)['name'] as String:
          ((s['stockByLocation'] as Map)[unidade] as num).toInt(),
  };
}

/// O SDK repete a transação: gravou, perdeu a resposta, alguém vendeu 1.
class _RodaDuasVezes extends _Banco {
  _RodaDuasVezes(this.banco);
  final _Banco banco;

  @override
  Future<Map<String, dynamic>> gravar(String id, MontarProduto montar) async {
    await banco.gravar(id, montar);
    banco.vender(id, 'M', 1);
    return banco.gravar(id, montar);
  }
}

ItemSize _t(String nome, int estoque, {num preco = 10}) =>
    ItemSize(name: nome, price: preco, stockByLocation: {'a': estoque});

/// Produto já no banco e na lista do app.
Product _naLoja(_Banco banco, List<ItemSize> sizes) {
  final p = Product(
    id: 'p1',
    name: 'Camiseta',
    description: 'Camiseta de algodão',
    category: 'Roupas',
    images: ['http://x/1.jpg'],
    thumbs: ['http://x/1.jpg'],
    sizes: sizes,
  );
  banco.docs['p1'] = {
    'name': p.name,
    'description': p.description,
    'category': p.category,
    'images': p.images,
    'thumbs': p.thumbs,
    'lowStockThreshold': 5,
    'deleted': false,
    'sizes': [for (final s in sizes) jsonDecode(jsonEncode(s.toMap()))],
    'mudanca': {'id': 'antiga', 'motivo': 'entrada'},
  };
  return p;
}

Product _editar(Product p) => p.clone()..newImages = [...p.images];

Product _novo() =>
    Product(name: 'Anel', description: 'Anel de prata', sizes: [_t('Único', 4)])
      ..newImages = ['http://x/2.jpg'];

final _semRede = FirebaseException(plugin: 'x', code: 'unavailable');

Matcher _falha(String trecho) => throwsA(
  isA<FalhaAoSalvar>().having((e) => e.mensagem, 'frase', contains(trecho)),
);

class _Produtos extends ChangeNotifier implements ProductManager {
  final atualizados = <Product>[];
  @override
  List<Product> get allProducts => const [];
  @override
  List<String> get categories => const [];
  @override
  void update(Product product) => atualizados.add(product);
  int recarregou = 0;
  @override
  Future<void> reler(String id) async => recarregou++;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Usuario extends ChangeNotifier implements UserManager {
  @override
  bool can(Perm perm) => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Fornecedores extends ChangeNotifier implements SuppliersManager {
  @override
  List<Supplier> get suppliers => const [];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Lojas extends ChangeNotifier implements StoresManager {
  @override
  List<Store> get locations => [Store(id: 'a', name: 'Centro')];
  @override
  bool get isMultiLocation => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  group('L48: editar não regrava o estoque', () {
    test('vende 3 enquanto outra tela muda a descrição', () async {
      final banco = _Banco();
      final tela = _editar(_naLoja(banco, [_t('M', 10)]));
      banco.noMeio = () => banco.vender('p1', 'M', 3);
      tela.description = 'Descrição nova';
      await tela.save(banco: banco);
      expect(banco.estoque('p1'), {'M': 7});
      expect(banco.docs['p1']!['description'], 'Descrição nova');
      expect(tela.sizes.single.stockAt('a'), 7);
      expect(tela.avisosDeEstoque, isEmpty);
    });

    test('mudar o estoque na edição soma a diferença, e avisa', () async {
      final banco = _Banco();
      final tela = _editar(_naLoja(banco, [_t('M', 10), _t('G', 2)]));
      banco.noMeio = () => banco.vender('p1', 'M', 3);
      tela.sizes[0].setStockAt('a', 15);
      tela.sizes[1].setStockAt('a', 4);
      await tela.save(banco: banco);
      expect(banco.estoque('p1'), {'M': 12, 'G': 4});
      expect(tela.avisosDeEstoque, ['M: 12']);
      expect((banco.docs['p1']!['mudanca'] as Map)['motivo'], 'correcao');
    });

    test('a diferença não deixa o estoque negativo', () async {
      final banco = _Banco();
      final tela = _editar(_naLoja(banco, [_t('M', 10)]));
      banco.noMeio = () => banco.vender('p1', 'M', 9);
      tela.sizes[0].setStockAt('a', 5);
      await tela.save(banco: banco);
      expect(banco.estoque('p1'), {'M': 0});
      expect(tela.avisosDeEstoque, ['M: 0']);
    });

    test('outra unidade fica como está no banco', () async {
      final banco = _Banco();
      final tela = _editar(
        _naLoja(banco, [
          ItemSize(name: 'M', price: 10, stockByLocation: {'a': 5, 'b': 5}),
        ]),
      );
      banco.noMeio = () => banco.vender('p1', 'M', 2, unidade: 'b');
      tela.sizes[0].setStockAt('a', 6);
      await tela.save(banco: banco);
      expect(banco.estoque('p1'), {'M': 6});
      expect(banco.estoque('p1', unidade: 'b'), {'M': 3});
    });

    test('renomear e trocar o preço levam o estoque do banco', () async {
      final banco = _Banco();
      final tela = _editar(_naLoja(banco, [_t('M', 10)]));
      banco.noMeio = () => banco.vender('p1', 'M', 3);
      tela.sizes[0]
        ..name = 'Médio'
        ..price = 12;
      await tela.save(banco: banco);
      expect(banco.estoque('p1'), {'Médio': 7});
      expect((banco.docs['p1']!['sizes'] as List).single['price'], 12);
    });

    test('tirado sai; criado por outra pessoa fica; tirar e criar com o '
        'mesmo nome não herda o estoque', () async {
      final banco = _Banco();
      final tela = _editar(_naLoja(banco, [_t('P', 1), _t('M', 8)]));
      banco.noMeio =
          () => (banco.docs['p1']!['sizes'] as List).add(_t('GG', 9).toMap());
      tela.sizes
        ..clear()
        ..addAll([_t('M', 2), _t('XG', 3)]);
      await tela.save(banco: banco);
      expect(banco.estoque('p1'), {'M': 2, 'XG': 3, 'GG': 9});
    });

    test('tamanho apagado por outra pessoa: sai se não foi mexido, recusa '
        'se foi', () async {
      final banco = _Banco();
      final naLoja = _naLoja(banco, [_t('P', 1), _t('M', 8)]);
      final tela = _editar(naLoja), outra = _editar(naLoja);
      banco.docs['p1']!['sizes'] = [_t('P', 1).toMap()];
      outra.sizes[1].setStockAt('a', 9);
      await expectLater(
        outra.save(banco: banco),
        _falha('apagada por outra pessoa'),
      );
      await tela.save(banco: banco);
      expect(banco.estoque('p1'), {'P': 1});
    });

    test('só grava o que mudou: não desfaz o que outra pessoa gravou nem '
        'traz de volta produto excluído', () async {
      final banco = _Banco();
      final naLoja = _naLoja(banco, [_t('M', 10)]);
      final tela = _editar(naLoja)..name = 'Camiseta azul';
      banco.noMeio = () => banco.docs['p1']!['lowStockThreshold'] = 20;
      await tela.save(banco: banco);
      expect(banco.camposGravados.single.keys.toSet(), {
        'name',
        'mudanca',
        'sizes',
        'edicoes',
      });
      expect(tela.lowStockThreshold, 20);

      banco.docs['p1']!['deleted'] = true;
      await expectLater(
        _editar(naLoja).save(banco: banco),
        _falha('excluído por outra pessoa'),
      );
      expect(banco.docs['p1']!['deleted'], true);
    });

    test('número da planilha é contagem: vale o número', () async {
      final banco = _Banco();
      final tela = _editar(_naLoja(banco, [_t('M', 10), _t('G', 5)]));
      banco.noMeio = () {
        banco.vender('p1', 'M', 3);
        banco.vender('p1', 'G', 1);
      };
      tela.sizes[0].fixados.add('a');
      await tela.save(banco: banco, motivo: MotivoDeEstoque.importacao);
      expect(banco.estoque('p1'), {'M': 10, 'G': 4});
      expect(tela.avisosDeEstoque, isEmpty);
    });

    test('salvar duas vezes seguidas não soma em dobro', () async {
      final banco = _Banco();
      final tela = _editar(_naLoja(banco, [_t('M', 10)]));
      tela.sizes[0].setStockAt('a', 12);
      await tela.save(banco: banco);
      await tela.save(banco: banco);
      expect(banco.estoque('p1'), {'M': 12});
    });
  });

  group('L49: falhou, avisa e dá para tentar de novo', () {
    test('sem rede ao criar: tenta de novo e fica um produto só', () async {
      final banco = _Banco()..falhaAoGravar = _semRede;
      final p = _novo();
      await expectLater(p.save(banco: banco), _falha('Sem conexão'));
      expect(p.loading, isFalse);
      expect(p.id, isNull);
      banco.falhaAoGravar = null;
      await p.save(banco: banco);
      expect(banco.docs.keys, ['novo0']);
      expect(p.id, 'novo0');
      expect(banco.estoque('novo0'), {'Único': 4});
      expect(banco.docs['novo0']!['images'], ['http://x/2.jpg']);
    });

    test('foto que não sobe: nada gravado; ao tentar de novo, a que já subiu '
        'não sobe outra vez', () async {
      final banco = _Banco();
      final p = _novo();
      XFile foto() => XFile.fromData(Uint8List.fromList([1]), name: 'f.jpg');
      p.newImages = [foto()];
      banco.falhaAoGravar = _semRede;
      await expectLater(p.save(banco: banco), _falha('Sem conexão'));
      expect(banco.fotos, 1);
      banco
        ..falhaAoGravar = null
        ..falhaNaFoto = FirebaseException(
          plugin: 'x',
          code: 'retry-limit-exceeded',
        );
      p.newImages = [p.newImages.first, foto()];
      await expectLater(p.save(banco: banco), _falha('A foto não subiu'));
      expect(banco.docs, isEmpty);
      banco.falhaNaFoto = null;
      // Desistiu da primeira foto: ela sai do Storage.
      p.newImages = [p.newImages.last];
      await p.save(banco: banco);
      expect(banco.fotos, 2);
      expect(banco.docs['novo0']!['images'], ['novo0/f2']);
      expect(banco.apagadas, ['novo0/f1', 'novo0/t1']);
    });

    test('gravou mas disse que falhou: não soma em dobro', () async {
      final banco = _Banco();
      final tela = _editar(_naLoja(banco, [_t('M', 10)]));
      tela.sizes[0].setStockAt('a', 12);
      banco.gravaEFalha = true;
      await expectLater(tela.save(banco: banco), _falha('Sem conexão'));
      expect(banco.estoque('p1'), {'M': 12});
      tela.sizes[0].setStockAt('a', 13);
      await tela.save(banco: banco);
      expect(banco.estoque('p1'), {'M': 13});

      final novo = _novo();
      banco.gravaEFalha = true;
      await expectLater(novo.save(banco: banco), _falha('Sem conexão'));
      banco.vender('novo0', 'Único', 1);
      await novo.save(banco: banco);
      expect(banco.docs.keys, ['p1', 'novo0']);
      expect(banco.estoque('novo0'), {'Único': 3});
    });

    test('gravou e disse que falhou, e uma venda veio no meio', () async {
      final banco = _Banco();
      final tela = _editar(_naLoja(banco, [_t('M', 10)]));
      tela.sizes[0].setStockAt('a', 12);
      banco.gravaEFalha = true;
      await expectLater(tela.save(banco: banco), _falha('Sem conexão'));
      banco.vender('p1', 'M', 1);
      await tela.save(banco: banco);
      expect(banco.estoque('p1'), {'M': 11});
    });

    test(
      'o aviso do estoque não se perde quando a 1ª gravou e falhou',
      () async {
        final banco = _Banco();
        final tela = _editar(_naLoja(banco, [_t('M', 10)]));
        banco.noMeio = () => banco.vender('p1', 'M', 3);
        tela.sizes[0].setStockAt('a', 15);
        banco.gravaEFalha = true;
        await expectLater(tela.save(banco: banco), _falha('Sem conexão'));
        await tela.save(banco: banco);
        expect(banco.estoque('p1'), {'M': 12});
        expect(tela.avisosDeEstoque, ['M: 12']);
      },
    );

    test('três tentativas: a 1ª gravou, a 2ª nem chegou ao banco', () async {
      final banco = _Banco();
      final tela = _editar(_naLoja(banco, [_t('M', 10)]));
      final novo = _novo();
      tela.sizes[0].setStockAt('a', 12);
      for (final p in [tela, novo]) {
        banco.gravaEFalha = true;
        await expectLater(p.save(banco: banco), _falha('Sem conexão'));
      }
      banco.falhaAoGravar = _semRede;
      novo
        ..description = 'Anel de ouro'
        ..sizes.single.setStockAt('a', 5);
      for (final p in [tela, novo]) {
        await expectLater(p.save(banco: banco), _falha('Sem conexão'));
      }
      banco.falhaAoGravar = null;
      await tela.save(banco: banco);
      await novo.save(banco: banco);
      expect(banco.estoque('p1'), {'M': 12});
      expect(banco.docs.keys, ['p1', 'novo0']);
      expect(banco.estoque('novo0'), {'Único': 5});
      expect(banco.docs['novo0']!['description'], 'Anel de ouro');
    });

    test('a criação entrou e falhou: repetir igual não grava de novo (quem '
        'só pode cadastrar não pode editar)', () async {
      final banco = _Banco()..gravaEFalha = true;
      final p = _novo();
      await expectLater(p.save(banco: banco), _falha('Sem conexão'));
      await p.save(banco: banco);
      expect(p.id, 'novo0');
      expect(banco.camposGravados, hasLength(1));
    });

    test('a transação roda de novo depois de gravar e de uma venda', () async {
      final banco = _Banco();
      final tela = _editar(_naLoja(banco, [_t('M', 10)]));
      tela.sizes[0].setStockAt('a', 12);
      await tela.save(banco: _RodaDuasVezes(banco));
      expect(banco.estoque('p1'), {'M': 11});
    });

    test('guarda só as últimas edições', () async {
      final banco = _Banco();
      var p = _naLoja(banco, [_t('M', 10)]);
      for (var i = 0; i < 13; i++) {
        p = _editar(p)..description = 'Descrição $i';
        await p.save(banco: banco);
      }
      expect(banco.docs['p1']!['edicoes'], hasLength(10));
      expect(banco.estoque('p1'), {'M': 10});
    });

    testWidgets('sem resposta: espera a de antes em vez de mandar outra', (
      tester,
    ) async {
      final banco = _Banco();
      final tela = _editar(_naLoja(banco, [_t('M', 10)]));
      tela.sizes[0].setStockAt('a', 12);
      final segura = banco.seguraResposta = Completer<void>();
      Object? erro;
      unawaited(
        tela.save(banco: banco).then((_) {}, onError: (Object e) => erro = e),
      );
      await tester.pump(const Duration(seconds: 21));
      expect((erro! as FalhaAoSalvar).mensagem, contains('não respondeu'));
      // Entrou, e uma venda veio depois.
      banco.vender('p1', 'M', 1);

      var terminou = false;
      unawaited(tela.save(banco: banco).then((_) => terminou = true));
      await tester.pump(const Duration(seconds: 1));
      expect(banco.camposGravados, hasLength(1));
      segura.complete();
      await tester.pump();
      await tester.pump();
      expect(terminou, isTrue);
      expect(banco.camposGravados, hasLength(1));
      expect(banco.estoque('p1'), {'M': 11});

      tela.sizes[0].setStockAt('a', tela.sizes[0].stockAt('a') + 1);
      unawaited(tela.save(banco: banco));
      await tester.pump();
      expect(banco.estoque('p1'), {'M': 12});
    });

    test('sem permissão diz isso', () async {
      final banco =
          _Banco()
            ..falhaAoGravar = FirebaseException(
              plugin: 'x',
              code: 'permission-denied',
            );
      await expectLater(_novo().save(banco: banco), _falha('permissão'));
    });
  });

  group('tela', () {
    late _Produtos produtos;

    Future<void> abrir(WidgetTester tester, Product p, _Banco banco) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      produtos = _Produtos();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ProductManager>.value(value: produtos),
            ChangeNotifierProvider<UserManager>(create: (_) => _Usuario()),
            ChangeNotifierProvider<SuppliersManager>(
              create: (_) => _Fornecedores(),
            ),
            ChangeNotifierProvider<StoresManager>(create: (_) => _Lojas()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder:
                    (c) => TextButton(
                      onPressed:
                          () => Navigator.of(c).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => EditProductScreen(p, banco: banco),
                            ),
                          ),
                      child: const Text('abrir'),
                    ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> salvar(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('salvar_produto')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('falha mostra a frase, o botão volta e o texto fica; salvar '
        'de novo fecha', (tester) async {
      final banco = _Banco();
      final p = _naLoja(banco, [_t('M', 10)]);
      banco.falhaAoGravar = _semRede;
      await abrir(tester, p, banco);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Camiseta de algodão'),
        'Descrição digitada',
      );
      await salvar(tester);
      expect(find.byKey(const ValueKey('erro_ao_salvar')), findsOneWidget);
      expect(find.textContaining('Sem conexão'), findsOneWidget);
      expect(find.text('Salvar'), findsOneWidget);
      expect(find.text('Descrição digitada'), findsOneWidget);
      expect(produtos.atualizados, isEmpty);

      banco.falhaAoGravar = null;
      await salvar(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(EditProductScreen), findsNothing);
      expect(banco.docs['p1']!['description'], 'Descrição digitada');
      expect(produtos.atualizados, hasLength(1));
    });

    testWidgets('excluído por outra pessoa: diz e recarrega a lista', (
      tester,
    ) async {
      final banco = _Banco();
      final p = _naLoja(banco, [_t('M', 10)]);
      await abrir(tester, p, banco);
      banco.docs['p1']!['deleted'] = true;
      await salvar(tester);
      expect(find.textContaining('excluído por outra pessoa'), findsOneWidget);
      expect(produtos.recarregou, 1);
    });

    testWidgets('estoque mexido no meio: avisa como ficou', (tester) async {
      final banco = _Banco();
      final p = _naLoja(banco, [_t('M', 10)]);
      await abrir(tester, p, banco);
      banco.vender('p1', 'M', 3);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Estoque'),
        '15',
      );
      await salvar(tester);
      expect(banco.estoque('p1'), {'M': 12});
      expect(find.textContaining('ficou assim: M: 12.'), findsOneWidget);
    });
  });
}
