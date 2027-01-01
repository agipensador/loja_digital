import 'dart:typed_data';

import 'package:app_loja_digital/models/importacao_do_catalogo.dart';
import 'package:app_loja_digital/models/item_size.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/screens/import_catalog/components/partes_da_importacao.dart';
import 'package:app_loja_digital/services/catalog_import.dart';
import 'package:app_loja_digital/services/gravador_do_catalogo.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

/// L37: importar planilha — conferir, juntar fotos e atualizar sem duplicar.

List<ImportedProduct> ler(String csv) => CatalogImport.parseText(csv).products;

Product produto(
  String id,
  String nome, {
  String categoria = 'Outros',
  String codigo = '',
  List<ItemSize>? tamanhos,
  String descricao = 'descrição antiga',
  List<String>? fotos,
  bool excluido = false,
}) => Product(
  id: id,
  name: nome,
  category: categoria,
  codigo: codigo,
  description: descricao,
  sizes: tamanhos,
  images: fotos,
  deleted: excluido,
);

class DestinoFalso implements DestinoDoCatalogo {
  final salvos = <Product>[];
  final mostrados = <Product>[];

  /// Nomes que falham ao gravar.
  final falhar = <String>{};

  var proximo = 0;

  @override
  Future<void> criar(Product p) async {
    if (falhar.contains(p.name)) {
      // Como o Firestore: caiu antes de gravar, o id não nasce.
      throw FirebaseException(plugin: 'firestore', code: 'unavailable');
    }
    p.id = 'novo${proximo++}';
    salvos.add(p);
  }

  @override
  Future<void> atualizar(Product p) async {
    if (falhar.contains(p.name)) {
      throw FirebaseException(plugin: 'firestore', code: 'unavailable');
    }
    salvos.add(p);
  }

  @override
  void mostrar(Product p) => mostrados.add(p);
}

void main() {
  group('o leitor guarda o que a importação precisa', () {
    test('estoque vazio, categoria informada e exemplos', () {
      final r = CatalogImport.parseText(
        'nome;categoria;preco;estoque\n'
        'Linha;Linhas;5,00;\n'
        'Agulha;;2,00;7\n',
      );
      final linha = r.products.firstWhere((p) => p.name == 'Linha');
      final agulha = r.products.firstWhere((p) => p.name == 'Agulha');
      expect(linha.semEstoque, {''});
      expect(linha.categoriaInformada, isTrue);
      expect(agulha.semEstoque, isEmpty);
      expect(agulha.categoriaInformada, isFalse);
      expect(agulha.category, 'Outros');
      expect(r.exemplos, {0: 'Linha', 1: 'Linhas', 2: '5,00', 3: '7'});
    });

    test('sem as colunas de nome e preço ainda mostra os exemplos', () {
      final r = CatalogImport.parseText('aaa;bbb\nx;y\n');
      expect(r.products, isEmpty);
      expect(r.exemplos, {0: 'x', 1: 'y'});
    });
  });

  group('produto igual (regra 7)', () {
    final loja = [
      produto('1', 'Linha Anne', categoria: 'Linhas', codigo: 'LA-10'),
      produto('2', 'Agulha de Crochê', categoria: 'Agulhas'),
      produto('3', 'Botão', categoria: 'Aviamentos', excluido: true),
    ];

    test('pelo código, mesmo com outro nome', () {
      final p = ler('nome;codigo;preco\nLinha Anne 500m;la-10;9,90\n').single;
      expect(produtoIgual(p, loja)?.id, '1');
    });

    test('sem código: nome sem acento e sem maiúscula', () {
      final p = ler('nome;preco\nagulha de croche;3,00\n').single;
      expect(produtoIgual(p, loja)?.id, '2');
    });

    test('com categoria na planilha, ela precisa bater', () {
      final p =
          ler('nome;categoria;preco\nAgulha de Crochê;Tricô;3,00\n').single;
      expect(produtoIgual(p, loja), isNull);
    });

    test('código diferente não é o mesmo produto, mesmo com nome igual', () {
      final p = ler('nome;codigo;preco\nLinha Anne;LA-20;9,90\n').single;
      expect(produtoIgual(p, loja), isNull);
    });

    test('código novo num produto que não tinha código: vale o nome', () {
      final p = ler('nome;codigo;preco\nAgulha de Crochê;AG-1;3,00\n').single;
      expect(produtoIgual(p, loja)?.id, '2');
    });

    test('produto excluído não volta', () {
      final p = ler('nome;preco\nBotão;1,00\n').single;
      expect(produtoIgual(p, loja), isNull);
    });
  });

  group('prévia', () {
    test('novo, atualiza e os problemas, sem gravar nada', () {
      final itens = ler(
        'nome;codigo;preco\n'
        'Linha;L1;5,00\n'
        'Agulha;;2,00\n'
        'Tesoura;;20,00\n'
        'Fita;;1,00\n',
      );
      final plano = planejarImportacao(
        importados: itens,
        existentes: [produto('1', 'Outra', codigo: 'l1')],
        vagas: 2,
      );
      expect(
        [for (final i in plano.itens) i.acao],
        [
          AcaoDaImportacao.atualiza,
          AcaoDaImportacao.novo,
          AcaoDaImportacao.novo,
          AcaoDaImportacao.problema,
        ],
      );
      expect(plano.problemas.single.motivo, motivoSemVaga);
      expect(plano.aGravar, hasLength(3));
    });

    test('sem permissão de editar ou de criar', () {
      final itens = ler('nome;preco\nLinha;5,00\nAgulha;2,00\n');
      final existentes = [produto('1', 'Linha')];
      final semEditar = planejarImportacao(
        importados: itens,
        existentes: existentes,
        podeEditar: false,
      );
      expect(semEditar.itens.first.motivo, motivoSemPermissaoDeEditar);
      expect(semEditar.itens.last.acao, AcaoDaImportacao.novo);
      final semCriar = planejarImportacao(
        importados: itens,
        existentes: existentes,
        podeCriar: false,
      );
      expect(semCriar.itens.first.acao, AcaoDaImportacao.atualiza);
      expect(semCriar.itens.last.motivo, motivoSemPermissaoDeCriar);
    });

    test('duas linhas da planilha para o mesmo produto: fica a primeira', () {
      final itens = ler('nome;codigo;preco\nLinha azul;L1;5,00\nLinha;;6,00\n');
      final plano = planejarImportacao(
        importados: itens,
        existentes: [produto('1', 'Linha', codigo: 'L1')],
      );
      expect(plano.itens.first.acao, AcaoDaImportacao.atualiza);
      expect(plano.itens.last.motivo, motivoRepetido);
    });
  });

  group('aplicar a planilha no produto', () {
    test('célula vazia não apaga; estoque vai só para a unidade', () {
      final base = produto(
        '1',
        'Linha',
        categoria: 'Linhas',
        codigo: 'L1',
        tamanhos: [
          ItemSize(name: 'Azul', price: 5, stockByLocation: {'a': 3, 'b': 9}),
          ItemSize(name: 'Rosa', price: 5, stockByLocation: {'a': 1}),
        ],
        fotos: ['https://x/1.jpg'],
      );
      final p =
          ler(
            'nome;descricao;categoria;variante;preco;estoque;imagem\n'
            'Linha;;;azul;6,50;10;https://x/1.jpg\n'
            'Linha;;;Verde;6,50;;https://x/2.jpg\n',
          ).single;
      final novo = aplicarImportado(p, 'a', base: base);
      expect(novo.description, 'descrição antiga');
      expect(novo.category, 'Linhas');
      expect(novo.codigo, 'L1');
      final azul = novo.findSize('Azul')!;
      expect(azul.price, 6.5);
      expect(azul.stockByLocation, {'a': 10, 'b': 9});
      expect(novo.findSize('Rosa')!.stockByLocation, {'a': 1});
      expect(novo.findSize('Verde')!.stockByLocation, {'a': 0});
      expect(novo.newImages, ['https://x/1.jpg', 'https://x/2.jpg']);
      // A base não muda.
      expect(base.findSize('Azul')!.price, 5);
    });

    test('estoque vazio não zera o que a loja já tem', () {
      final base = produto(
        '1',
        'Agulha',
        tamanhos: [
          ItemSize(name: 'Único', price: 2, stockByLocation: {'a': 4}),
        ],
      );
      final p = ler('nome;preco;estoque\nAgulha;2,50;\n').single;
      final novo = aplicarImportado(p, 'a', base: base);
      expect(novo.sizes.single.price, 2.5);
      expect(novo.sizes.single.stockByLocation, {'a': 4});
    });

    test('sem variante, num produto de uma variante com outro nome: é ela', () {
      final base = produto(
        '1',
        'Fita',
        tamanhos: [
          ItemSize(name: '1 metro', price: 1, stockByLocation: {'a': 2}),
        ],
      );
      final p = ler('nome;preco;estoque\nFita;1,20;8\n').single;
      final novo = aplicarImportado(p, 'a', base: base);
      expect(novo.sizes, hasLength(1));
      expect(novo.sizes.single.stockByLocation, {'a': 8});
    });

    test('produto novo leva tudo, com o código', () {
      final p =
          ler(
            'nome;codigo;descricao;categoria;preco;estoque\n'
            'Tesoura;T9;Tesoura de costura;Ferramentas;20,00;3\n',
          ).single;
      final novo = aplicarImportado(p, 'principal');
      expect(novo.id, isNull);
      expect(novo.codigo, 'T9');
      expect(novo.category, 'Ferramentas');
      expect(novo.sizes.single.name, nomeDaVarianteUnica);
      expect(novo.sizes.single.stockByLocation, {'principal': 3});
    });
  });

  group('juntar fotos pelo nome do arquivo', () {
    final itens = ler(
      'nome;codigo;preco\nLinha de Crochê;1234;5,00\nAgulha;;2,00\n',
    );

    test('código, nome sem acento, número do fim e o que sobra', () {
      expect(
        ligarFotos([
          '1234.jpg',
          'linha-de-croche.png',
          'Linha de Croche (2).jpeg',
          'agulha_3.JPG',
          'C:\\fotos\\agulha.jpg',
          'tesoura.jpg',
        ], itens),
        [
          itens[0].key,
          itens[0].key,
          itens[0].key,
          itens[1].key,
          itens[1].key,
          null,
        ],
      );
    });

    test('hífen e sublinhado valem espaço, nos dois lados', () {
      expect(raizDoArquivo('C:/fotos/Linha_de-Croche.PNG'), 'linha de croche');
      final comHifen = ler('nome;codigo;preco\nFita;FT-10;1,00\n');
      expect(ligarFotos(['ft_10.jpg'], comHifen), [comHifen.single.key]);
    });

    test('só JPG e PNG', () {
      expect(fotoAceita('a.jpg'), isTrue);
      expect(fotoAceita('a.JPEG'), isTrue);
      expect(fotoAceita('a.png'), isTrue);
      expect(fotoAceita('a.gif'), isFalse);
      expect(fotoAceita('a.heic'), isFalse);
    });

    test('raiz sem o número do fim', () {
      expect(raizSemNumero('anel-2'), 'anel');
      expect(raizSemNumero('anel (12)'), 'anel');
      expect(raizSemNumero('anel'), isNull);
      expect(raizSemNumero('12'), isNull);
    });
  });

  test('marca da foto: a mesma foto dá a mesma marca', () {
    final a = Uint8List.fromList(List.generate(5000, (i) => i * 7 % 256));
    final b = Uint8List.fromList([...a]..[10] = 0);
    expect(marcaDaFoto(a), marcaDaFoto(Uint8List.fromList([...a])));
    expect(marcaDaFoto(a), isNot(marcaDaFoto(b)));
    expect(marcaDaFoto(a), matches(RegExp(r'^[0-9a-f]{16}-5000$')));
  });

  test('trocar o campo de uma coluna tira o campo da outra', () {
    expect(trocarCampo({'name': 0, 'price': 1}, 2, 'name'), {
      'price': 1,
      'name': 2,
    });
    expect(trocarCampo({'name': 0, 'price': 1}, 1, null), {'name': 0});
    expect(letraDaColuna(0), 'A');
    expect(letraDaColuna(27), 'AB');
  });

  test('código repetido no cadastro', () {
    final loja = [
      produto('1', 'Linha', codigo: 'L1'),
      produto('2', 'Velho', codigo: 'V1', excluido: true),
    ];
    expect(codigoRepetido('l1', loja, null), isNotNull);
    expect(codigoRepetido('L1', loja, '1'), isNull);
    expect(codigoRepetido('V1', loja, null), isNull);
    expect(codigoRepetido('', loja, null), isNull);
  });

  group('gravador', () {
    test('erro num produto não para os outros; o resumo conta', () async {
      final itens = ler('nome;preco\nLinha;5,00\nAgulha;2,00\nTesoura;20,00\n');
      final plano = planejarImportacao(
        importados: itens,
        existentes: [produto('9', 'Tesoura')],
      );
      final destino = DestinoFalso()..falhar.add('Agulha');
      final r = await GravadorDoCatalogo(
        destino,
        unidade: 'principal',
      ).gravar(plano.aGravar);
      expect(r.novos, 1);
      expect(r.atualizados, 1);
      expect(r.falhas.single.item.importado.name, 'Agulha');
      expect(r.falhas.single.motivo, 'sem conexão');
      expect(destino.salvos.map((p) => p.name), ['Linha', 'Tesoura']);
      expect(
        resumoDaImportacao(
          novos: r.novos,
          atualizados: r.atualizados,
          comProblema: r.falhas.length,
        ),
        '1 novo, 1 atualizado, 1 com problema',
      );
    });

    test('caiu ao criar: não sobra produto e tentar de novo cria', () async {
      final itens = ler('nome;preco\nLinha;5,00\n');
      final destino = DestinoFalso()..falhar.add('Linha');
      final gravador = GravadorDoCatalogo(destino, unidade: 'principal');
      final r1 = await gravador.gravar(
        planejarImportacao(importados: itens, existentes: const []).aGravar,
      );
      expect(r1.falhas, hasLength(1));
      expect(destino.mostrados, isEmpty);
      destino.falhar.clear();
      final plano2 = planejarImportacao(
        importados: itens,
        existentes: destino.mostrados,
      );
      expect(plano2.itens.single.acao, AcaoDaImportacao.novo);
      final r2 = await gravador.gravar(plano2.aGravar);
      expect(r2.novos, 1);
      expect(destino.salvos.single.id, 'novo0');
    });

    test('falhou ao atualizar: a lista fica com a versão de antes', () async {
      final antes = produto(
        '7',
        'Agulha',
        tamanhos: [
          ItemSize(name: 'Único', price: 2, stockByLocation: {'a': 4}),
        ],
      );
      final itens = ler('nome;preco;estoque\nAgulha;9,00;1\n');
      final destino = DestinoFalso()..falhar.add('Agulha');
      final r = await GravadorDoCatalogo(destino, unidade: 'a').gravar(
        planejarImportacao(importados: itens, existentes: [antes]).aGravar,
      );
      expect(r.falhas, hasLength(1));
      expect(destino.mostrados, isEmpty);
      expect(antes.sizes.single.price, 2);
    });

    test(
      'foto de dentro da planilha e solta, sem repetir ao importar de novo',
      () async {
        final foto = Uint8List.fromList(List.filled(300, 9));
        final itens = ler('nome;preco\nLinha;5,00\n');
        itens.single.photos.add(ImportedPhoto(foto, 'image/png', 2));
        final destino = DestinoFalso();
        final gravador = GravadorDoCatalogo(
          destino,
          unidade: 'principal',
          fotosPorProduto: {
            itens.single.key: [
              // A mesma foto, escolhida também em "Juntar fotos".
              FotoParaGravar(foto, 'image/png', 'linha.png'),
              FotoParaGravar(
                Uint8List.fromList(List.filled(300, 1)),
                'image/jpeg',
                'linha-2.jpg',
              ),
            ],
          },
        );
        await gravador.gravar(
          planejarImportacao(importados: itens, existentes: const []).aGravar,
        );
        final salvo = destino.salvos.single;
        expect(salvo.newImages.whereType<XFile>(), hasLength(2));
        // Produto novo: as marcas vão no mesmo write que o cria.
        expect(salvo.fotosImportadas, hasLength(2));

        // De novo, com o produto já marcado: nenhuma foto nova.
        destino.salvos.clear();
        await gravador.gravar(
          planejarImportacao(importados: itens, existentes: [salvo]).aGravar,
        );
        expect(destino.salvos.single.newImages.whereType<XFile>(), isEmpty);
      },
    );
  });

  group('telas', () {
    Widget app(Widget filho) =>
        MaterialApp(home: Scaffold(body: SingleChildScrollView(child: filho)));

    testWidgets('prévia mostra novo, atualiza e com problema', (t) async {
      final itens = ler('nome;preco\nLinha;5,00\nAgulha;2,00\nFita;1,00\n');
      final plano = planejarImportacao(
        importados: itens,
        existentes: [produto('1', 'Linha')],
        vagas: 1,
      );
      await t.pumpWidget(
        app(
          PreviaDaImportacao(
            plano: plano,
            problemasDeLinha: const [RowProblem(5, 'sem preço, ignorada')],
          ),
        ),
      );
      expect(find.text('1 novo, 1 atualizado, 2 com problema'), findsOneWidget);
      expect(find.text('Com problema (2)'), findsOneWidget);
      await t.tap(find.text('Com problema (2)'));
      await t.pumpAndSettle();
      expect(find.textContaining('Fita: passa do limite'), findsOneWidget);
      expect(find.text('• Linha 5: sem preço, ignorada.'), findsOneWidget);
    });

    testWidgets('fim: resumo e "Tentar os que faltaram"', (t) async {
      final item =
          planejarImportacao(
            importados: ler('nome;preco\nLinha;5,00\n'),
            existentes: const [],
          ).itens.single;
      final r =
          ResultadoDaGravacao()
            ..novos = 3
            ..falhas.add(FalhaDaGravacao(item, 'sem conexão'));
      var tentou = 0;
      await t.pumpWidget(
        app(
          FimDaImportacao(
            resultado: r,
            foraDaGravacao: const ['Linha 7: sem preço, ignorada.'],
            onTentarDeNovo: () => tentou++,
            onConcluir: () {},
          ),
        ),
      );
      expect(
        find.text('3 novos, 0 atualizados, 2 com problema'),
        findsOneWidget,
      );
      expect(find.text('• Linha: sem conexão'), findsOneWidget);
      await t.tap(find.text('Tentar os que faltaram'));
      expect(tentou, 1);
    });

    testWidgets('fim sem falha não oferece tentar de novo', (t) async {
      await t.pumpWidget(
        app(
          FimDaImportacao(
            resultado: ResultadoDaGravacao()..atualizados = 2,
            foraDaGravacao: const [],
            onTentarDeNovo: () {},
            onConcluir: () {},
          ),
        ),
      );
      expect(find.text('Tentar os que faltaram'), findsNothing);
      expect(
        find.text('0 novos, 2 atualizados, 0 com problema'),
        findsOneWidget,
      );
    });

    testWidgets('confira as colunas: exemplo e troca', (t) async {
      final r = CatalogImport.parseText(
        'Produto;Valor;Qtd;Obs\nLinha;5,00;3;azul\n',
      );
      Map<String, int>? trocado;
      await t.pumpWidget(
        app(ConfiraAsColunas(resultado: r, onTrocar: (m) => trocado = m)),
      );
      expect(find.text('ex.: Linha'), findsOneWidget);
      expect(find.text('ex.: azul'), findsOneWidget);
      // A coluna D (Obs) vira a descrição.
      await t.tap(
        find.descendant(
          of: find.byKey(const ValueKey('coluna_3')),
          matching: find.byType(DropdownButton<String?>),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Descrição').last);
      await t.pumpAndSettle();
      expect(trocado?['description'], 3);
      expect(trocado?['name'], 0);
    });

    testWidgets('fotos soltas: contagem e ligar à mão', (t) async {
      final itens = ler('nome;preco\nLinha;5,00\n');
      final fotos = [
        FotoSolta('linha.jpg', Uint8List(0)),
        FotoSolta('sei-la.jpg', Uint8List(0)),
      ];
      final ligadas = <int, String?>{};
      await t.pumpWidget(
        app(
          FotosSoltas(
            fotos: fotos,
            ligacoes: ligarFotos([for (final f in fotos) f.nome], itens),
            produtos: itens,
            onLigar: (i, k) => ligadas[i] = k,
            onTirar: (_) {},
          ),
        ),
      );
      expect(find.text('1 foto ligada pelo nome do arquivo'), findsOneWidget);
      expect(find.textContaining('1 foto não achou produto'), findsOneWidget);
      await t.tap(
        find.descendant(
          of: find.byKey(const ValueKey('foto_1')),
          matching: find.byType(DropdownButton<String>),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Linha').last);
      await t.pumpAndSettle();
      expect(ligadas, {1: itens.single.key});
    });
  });

  group('achados da revisão', () {
    test('duas linhas novas com o mesmo código: fica a primeira', () {
      final itens = ler(
        'handle;nome;codigo;preco\na;Linha azul;L1;5,00\nb;Linha;L1;6,00\n',
      );
      final plano = planejarImportacao(importados: itens, existentes: const []);
      expect(plano.itens.first.acao, AcaoDaImportacao.novo);
      expect(plano.itens.last.motivo, motivoRepetido);
    });

    test('renomear pelo código ganha de um nome repetido na planilha', () {
      final plano = planejarImportacao(
        importados: ler(
          'handle;nome;codigo;preco\na;Anel;;5,00\nb;Anel;Z;6,00\n',
        ),
        existentes: [produto('1', 'Anel prata', codigo: 'Z')],
      );
      expect(plano.itens.first.acao, AcaoDaImportacao.novo);
      expect(plano.itens.last.acao, AcaoDaImportacao.atualiza);
    });

    test('linha sem variante num produto com variantes: com problema', () {
      final loja = [
        produto(
          '1',
          'Camiseta',
          tamanhos: [
            ItemSize(name: 'P', price: 30),
            ItemSize(name: 'M', price: 30),
          ],
        ),
      ];
      final plano = planejarImportacao(
        importados: ler('nome;preco\nCamiseta;35,00\n'),
        existentes: loja,
      );
      expect(plano.itens.single.motivo, motivoSemVariante);
    });

    test('estoque com texto sem número não zera e avisa', () {
      final r = CatalogImport.parseText('nome;preco;estoque\nLinha;5,00;—\n');
      expect(r.products.single.semEstoque, {''});
      expect(r.warnings.single, contains('não é número'));
    });

    test('marca da foto tem valor fixo (igual na web e nos testes)', () {
      expect(
        marcaDaFoto(Uint8List.fromList([1, 2, 3])),
        marcaDaFoto(Uint8List.fromList([1, 2, 3])),
      );
      expect(marcaDaFoto(Uint8List(0)), '811c9dc5050c5d1f-0');
    });

    test('foto nova num produto que já existe: a marca vai junto, e tentar de '
        'novo não repete a foto', () async {
      final antes = produto(
        '5',
        'Linha',
        tamanhos: [ItemSize(name: 'Único', price: 5)],
      );
      final itens = ler('nome;preco\nLinha;5,00\n');
      final destino = DestinoFalso()..falhar.add('Linha');
      final gravador = GravadorDoCatalogo(
        destino,
        unidade: 'principal',
        fotosPorProduto: {
          itens.single.key: [
            FotoParaGravar(
              Uint8List.fromList([7, 7, 7]),
              'image/jpeg',
              'linha.jpg',
            ),
          ],
        },
      );
      Future<void> gravar() => gravador.gravar(
        planejarImportacao(importados: itens, existentes: [antes]).aGravar,
      );
      await gravar();
      expect(destino.mostrados, isEmpty);
      expect(antes.fotosImportadas, isEmpty);
      destino.falhar.clear();
      await gravar();
      final salvo = destino.salvos.single;
      expect(salvo.fotosImportadas, hasLength(1));
      expect(salvo.newImages.whereType<XFile>(), hasLength(1));
    });
  });
}
