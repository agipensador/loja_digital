import 'dart:convert';
import 'dart:typed_data';

import 'package:app_loja_digital/services/catalog_import.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dados/xlsx_teste.dart';

/// Monta um .xlsx mínimo (zip com sharedStrings + sheet1).
Uint8List _xlsx(List<List<Object>> rows) {
  final strings = <String>[];
  int sid(String s) {
    final i = strings.indexOf(s);
    if (i >= 0) return i;
    strings.add(s);
    return strings.length - 1;
  }

  final sheet = StringBuffer('<worksheet><sheetData>');
  for (var r = 0; r < rows.length; r++) {
    sheet.write('<row r="${r + 1}">');
    for (var c = 0; c < rows[r].length; c++) {
      final ref = '${String.fromCharCode(65 + c)}${r + 1}';
      final v = rows[r][c];
      if (v is num) {
        sheet.write('<c r="$ref"><v>$v</v></c>');
      } else {
        sheet.write('<c r="$ref" t="s"><v>${sid('$v')}</v></c>');
      }
    }
    sheet.write('</row>');
  }
  sheet.write('</sheetData></worksheet>');
  final shared =
      '<sst>${strings.map((s) => '<si><t>${s.replaceAll('&', '&amp;')}</t></si>').join()}</sst>';

  final archive =
      Archive()
        ..addFile(
          ArchiveFile.bytes('xl/sharedStrings.xml', utf8.encode(shared)),
        )
        ..addFile(
          ArchiveFile.bytes(
            'xl/worksheets/sheet1.xml',
            utf8.encode(sheet.toString()),
          ),
        );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  test('JSON simples em português, com variantes e imagens', () {
    final r = CatalogImport.parseText(CatalogImport.jsonExample);
    expect(r.format, 'JSON');
    expect(r.products.length, 2);
    final anel = r.products.first;
    expect(anel.name, 'Anel Prata');
    expect(anel.category, 'Anéis');
    expect(anel.variants.keys, ['16', '18']);
    expect(anel.variants['16']!.price, 89.9);
    expect(anel.variants['18']!.stock, 5);
    expect(anel.images, ['https://exemplo.com/anel.jpg']);
    expect(r.products[1].variants['']!.price, 59.9);
  });

  test('JSON no formato products.json da Shopify', () {
    final r = CatalogImport.parseText(
      jsonEncode({
        'products': [
          {
            'title': 'Camiseta',
            'body_html': '<p>Algodão</p>',
            'product_type': 'Roupas',
            'variants': [
              {'option1': 'P', 'price': '49.90', 'inventory_quantity': 3},
              {'option1': 'M', 'price': '49.90', 'inventory_quantity': 0},
            ],
            'images': [
              {'src': 'https://cdn.shopify.com/a.jpg'},
              {'src': 'https://cdn.shopify.com/b.jpg'},
              {'src': 'https://cdn.shopify.com/c.jpg'},
            ],
          },
        ],
      }),
    );
    final p = r.products.single;
    expect(p.description, 'Algodão');
    expect(p.category, 'Roupas');
    expect(p.variants['P']!.price, 49.9);
    expect(p.variants['P']!.stock, 3);
    expect(p.images.length, 3);
  });

  test('JSON inválido avisa em vez de quebrar', () {
    final r = CatalogImport.parseText('[{"nome": ');
    expect(r.products, isEmpty);
    expect(r.warnings.single, startsWith('JSON inválido'));
  });

  test('Excel (.xlsx) com textos e números', () {
    final bytes = _xlsx([
      ['nome', 'categoria', 'variante', 'preco', 'estoque'],
      ['Bolsa Couro', 'Bolsas', 'Única', 199.9, 4],
      ['Cinto & Fivela', 'Acessórios', 'M', 79.5, 10],
    ]);
    final r = CatalogImport.parseFile('produtos.xlsx', bytes);
    expect(r.format, 'Excel');
    expect(r.products.length, 2);
    expect(r.products.first.variants['Única']!.price, 199.9);
    expect(r.products.first.variants['Única']!.stock, 4);
    expect(r.products[1].name, 'Cinto & Fivela');
  });

  test('.xls antigo explica como salvar', () {
    final r = CatalogImport.parseFile('antigo.xls', Uint8List(0));
    expect(r.products, isEmpty);
    expect(r.warnings.single, contains('.xlsx'));
  });

  test('link do Google Planilhas vira download em CSV', () {
    expect(
      CatalogImport.sheetCsvUrl(
        'https://docs.google.com/spreadsheets/d/1AbC-xyz_9/edit#gid=123',
      ),
      'https://docs.google.com/spreadsheets/d/1AbC-xyz_9/export?format=csv&gid=123',
    );
    expect(
      CatalogImport.sheetCsvUrl(
        'https://docs.google.com/spreadsheets/d/1AbC/edit?usp=sharing',
      ),
      endsWith('/export?format=csv&gid=0'),
    );
    expect(
      CatalogImport.sheetCsvUrl('https://exemplo.com/produtos.csv'),
      'https://exemplo.com/produtos.csv',
    );
  });

  test('preço com ponto decimal (Excel/JSON) e com vírgula (BR)', () {
    final csv = CatalogImport.parseText(
      'nome;preco;estoque\nA;89.90;1\nB;1.234,56;1\nC;1.234;1',
    );
    expect(csv.products[0].variants['']!.price, 89.9);
    expect(csv.products[1].variants['']!.price, 1234.56);
    expect(csv.products[2].variants['']!.price, 1234);
  });

  group('Planilha da loja (.xlsx)', () {
    // Título, linha vazia (<row r="2"/>) e o cabeçalho só na linha 3.
    final linhasDaJu = <List<Object>>[
      ['Armarinhos da Ju — tabela de dezembro'],
      [],
      ['Produto', 'Valor R\$', 'Qtd', 'Cód. barras'],
      ['Linha Anne', 12.5, 40, '7891234567890'],
      ['Fita de cetim', 'R\$ 3,90', 100, '7890000000001'],
    ];

    test('acha o cabeçalho abaixo do título e dá um palpite por coluna', () {
      final r = CatalogImport.parseFile(
        'ju.xlsx',
        xlsxTeste([AbaTeste('Produtos', linhasDaJu)]),
      );
      expect(r.headerLine, 3);
      expect(r.problems, isEmpty);
      expect(
        [for (final c in r.columns) (c.header, c.field, c.confianca)],
        [
          ('Produto', 'name', Confianca.certo),
          ('Valor R\$', 'price', Confianca.provavel),
          ('Qtd', 'stock', Confianca.certo),
          ('Cód. barras', 'codigo', Confianca.certo),
        ],
      );
      expect(r.mapping, {'name': 0, 'price': 1, 'stock': 2, 'codigo': 3});
      expect(r.products.map((p) => p.name), ['Linha Anne', 'Fita de cetim']);
      expect(r.products[0].variants['']!.price, 12.5);
      expect(r.products[0].variants['']!.stock, 40);
      expect(r.products[1].variants['']!.price, 3.9);
      expect(r.products[0].codigo, '7891234567890');
      expect(r.products[0].variantCodes[''], '7891234567890');
      expect(r.sheets, ['Produtos']);
      expect(r.sheet, 'Produtos');
    });

    test('foto sobre a célula vai para o produto da linha dela', () {
      final r = CatalogImport.parseFile(
        'ju.xlsx',
        xlsxTeste([
          AbaTeste(
            'Produtos',
            linhasDaJu,
            fotos: [
              FotoTeste(4, pngTeste, 'png'),
              FotoTeste(5, jpgTeste, 'jpeg'),
              FotoTeste(5, gifTeste, 'gif'), // não é JPG nem PNG
              FotoTeste(1, pngTeste, 'png'), // logo no título
              FotoTeste(0, pngTeste, 'png', absoluta: true),
            ],
          ),
        ]),
      );
      final anne = r.products[0], fita = r.products[1];
      expect(anne.photos.single.mimeType, 'image/png');
      expect(anne.photos.single.line, 4);
      expect(anne.photos.single.bytes, pngTeste);
      expect(fita.photos.single.mimeType, 'image/jpeg');
      expect(fita.photos.single.line, 5);
      expect(r.warnings, contains('1 foto não é JPG nem PNG e ficou de fora.'));
      expect(
        r.warnings,
        contains('1 foto está fora das linhas de produto e ficou de fora.'),
      );
      expect(
        r.warnings,
        contains('1 foto não está presa a uma linha e ficou de fora.'),
      );
    });

    test('foto "dentro da célula" não é lida: conta e avisa', () {
      final r = CatalogImport.parseFile(
        'ju.xlsx',
        xlsxTeste([
          AbaTeste('Produtos', linhasDaJu, naCelula: [4, 5]),
        ]),
      );
      expect(r.products.length, 2);
      expect(r.products.every((p) => p.photos.isEmpty), isTrue);
      expect(r.warnings.single, startsWith('2 fotos "dentro da célula"'));
      expect(r.warnings.single, contains('Colocar sobre as células'));
    });

    test('lista as abas e lê a escolhida', () {
      final bytes = xlsxTeste([
        AbaTeste('Capa', [
          ['Catálogo 2026'],
          ['Feito por Ju'],
        ]),
        AbaTeste('Produtos', linhasDaJu),
      ]);
      expect(CatalogImport.xlsxSheets(bytes), ['Capa', 'Produtos']);

      final capa = CatalogImport.parseFile('ju.xlsx', bytes);
      expect(capa.sheet, 'Capa');
      expect(capa.products, isEmpty);
      expect(capa.sheets, ['Capa', 'Produtos']);

      final produtos = CatalogImport.parseFile(
        'ju.xlsx',
        bytes,
        sheet: 'Produtos',
      );
      expect(produtos.sheet, 'Produtos');
      expect(produtos.products.length, 2);
      expect(CatalogImport.xlsxRows(bytes, sheet: 'Produtos').length, 4);

      final nenhuma = CatalogImport.parseFile('ju.xlsx', bytes, sheet: 'X');
      expect(nenhuma.products, isEmpty);
      expect(nenhuma.warnings.single, contains('Não achei a aba "X"'));
      expect(nenhuma.sheets, ['Capa', 'Produtos']);
    });

    test('linha com problema sai com número e motivo; as outras entram', () {
      final r = CatalogImport.parseFile(
        'ju.xlsx',
        xlsxTeste([
          AbaTeste('Produtos', [
            ['nome', 'preco', 'estoque'],
            ['Agulha', 2.5, 10],
            [],
            ['Botão', '', 3], // linha 4: sem preço
            ['Zíper', -4, 1], // linha 5: negativo
            ['Elástico', 'a combinar', 1], // linha 6: não é valor
            ['Linha', 'R\$ -1,50', 1], // linha 7: negativo com R$
          ]),
        ]),
      );
      expect(r.products.map((p) => p.name), ['Agulha']);
      expect([for (final p in r.problems) p.line], [4, 5, 6, 7]);
      expect(r.problems[0].reason, contains('sem preço'));
      expect(r.problems[1].reason, contains('negativo'));
      expect(r.problems[2].reason, contains('não é um valor'));
      expect(r.problems[3].reason, contains('negativo'));
      expect(r.warnings, contains('Linha 4: sem preço, ignorada.'));
    });

    test('arquivo quebrado ou com senha avisa em vez de quebrar', () {
      final quebrado = CatalogImport.parseFile(
        'x.xlsx',
        Uint8List.fromList(utf8.encode('não sou um zip')),
      );
      expect(quebrado.products, isEmpty);
      expect(quebrado.warnings.single, contains('Não consegui ler'));

      // Excel com senha grava um contêiner OLE (D0 CF 11 E0), não um zip.
      final senha = CatalogImport.parseFile(
        'x.xlsx',
        Uint8List.fromList([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]),
      );
      expect(senha.products, isEmpty);
      expect(senha.warnings.single, contains('senha'));

      final semAba = CatalogImport.parseFile('x.xlsx', xlsxTeste([]));
      expect(semAba.warnings.single, contains('Não consegui ler'));

      final vazio = CatalogImport.parseFile(
        'x.xlsx',
        xlsxTeste([
          AbaTeste('Planilha1', [[], []]),
        ]),
      );
      expect(vazio.warnings.single, 'A planilha está vazia.');
    });

    test('mais de 2.000 linhas: lê as 2.000 primeiras e avisa', () {
      final csv = StringBuffer('nome;preco\n');
      for (var i = 1; i <= 2003; i++) {
        csv.writeln('Produto $i;$i,00');
      }
      final r = CatalogImport.parseText(csv.toString());
      expect(r.products.length, CatalogImport.maxLines);
      expect(r.products.last.name, 'Produto 2000');
      expect(r.warnings.single, contains('mais de 2.000 linhas'));
    });

    // Revisor, 16/12: CSV do Excel em português usa ";" e não põe aspas em
    // descrição com vírgula. Somando as 10 linhas, as vírgulas da descrição
    // e do "89,90" passam o ";" e o arquivo inteiro é lido com ",".
    test('CSV com ";" e descrição com vírgulas continua lido com ";"', () {
      const csv =
          'Nome;Descrição;Preço\n'
          'Anel;Prata, banhado a ouro, com zircônia;89,90\n'
          'Colar;Aço, pingente, corrente de 45 cm;59,90\n'
          'Brinco;Argola, prata, par;39,90\n';
      final r = CatalogImport.parseText(csv);
      expect(r.products.map((p) => p.name), ['Anel', 'Colar', 'Brinco']);
      expect(r.products.first.variants['']!.price, 89.9);
    });

    // Revisor, 16/12: célula de erro do Excel (fórmula com divisão por zero)
    // tem um dígito e virava preço R$ 0,00 sem aviso.
    test('preço "#DIV/0!" sai como problema, não como R\$ 0', () {
      final r = CatalogImport.parseFile(
        'ju.xlsx',
        xlsxTeste([
          AbaTeste('Produtos', [
            ['nome', 'preco', 'estoque'],
            ['Agulha', 2.5, 10],
            ['Botão', '#DIV/0!', 3],
          ]),
        ]),
      );
      expect(r.products.map((p) => p.name), ['Agulha']);
      expect([for (final p in r.problems) p.line], [3]);
    });

    test('foto de produto ignorado conta no aviso', () {
      final r = CatalogImport.parseFile(
        'ju.xlsx',
        xlsxTeste([
          AbaTeste(
            'Produtos',
            [
              ['nome', 'preco'],
              ['Agulha', 2.5],
              ['Botão', '#DIV/0!'],
            ],
            fotos: [FotoTeste(3, pngTeste, 'png')],
          ),
        ]),
      );
      expect(r.products.single.name, 'Agulha');
      expect(r.products.single.photos, isEmpty);
      expect(
        r.warnings,
        contains('1 foto é de produto ignorado e ficou de fora.'),
      );
    });

    test('preço só vale se a célula inteira for um valor', () {
      const csv =
          'nome;preco\n'
          'A;3x de 29,90\n' // linha 2
          'B;1,2,3\n' // linha 3
          'C;sob consulta\n' // linha 4
          'D;- R\$ 5,00\n' // linha 5: negativo
          'E;R\$ 12,50\n'
          'F;1.5E1\n'
          'G;-1\n'; // linha 8: negativo
      final r = CatalogImport.parseText(csv);
      expect(r.products.map((p) => p.name), ['E', 'F']);
      expect(r.products[0].variants['']!.price, 12.5);
      expect(r.products[1].variants['']!.price, 15);
      expect([for (final p in r.problems) p.line], [2, 3, 4, 5, 8]);
      expect(r.problems.first.reason, contains('não é um valor'));
    });

    test('CSV com "," e ";" dentro das aspas continua lido com ","', () {
      const csv =
          'nome,descricao,preco\n'
          'Anel,"prata; banhado; com zircônia",89.90\n'
          'Colar,"aço; pingente",59.90\n';
      final r = CatalogImport.parseText(csv);
      expect(r.products.map((p) => p.name), ['Anel', 'Colar']);
      expect(r.products.first.description, 'prata; banhado; com zircônia');
    });

    test('CSV com ";" e aspas com quebra de linha', () {
      const csv =
          'nome;descricao;preco\n'
          'Anel;"linha 1, a\nlinha 2, b, c";89,90\n'
          'Colar;"x, y";59,90\n';
      final r = CatalogImport.parseText(csv);
      expect(r.products.map((p) => p.name), ['Anel', 'Colar']);
      expect(r.products.last.variants['']!.price, 59.9);
    });
  });

  group('Palpite pelo conteúdo e mapa corrigido', () {
    const semNomes =
        'col1;col2;col3;col4;col5\n'
        'Linha azul;R\$ 5,90;12;https://x.com/a.jpg;'
        'Linha de algodão mercerizado, 100 g, boa para crochê\n'
        'Linha rosa;R\$ 6,50;3;https://x.com/b.jpg;'
        'Linha de algodão mercerizado, 100 g, cor rosa bebê\n';

    test('sem nome conhecido, o conteúdo decide (provável)', () {
      final r = CatalogImport.parseText(semNomes);
      expect(
        [for (final c in r.columns) (c.field, c.confianca)],
        [
          ('name', Confianca.provavel),
          ('price', Confianca.provavel),
          ('stock', Confianca.provavel),
          ('image', Confianca.provavel),
          ('description', Confianca.provavel),
        ],
      );
      expect(r.products.first.name, 'Linha azul');
      expect(r.products.first.variants['']!.price, 5.9);
      expect(r.products.first.images, ['https://x.com/a.jpg']);
    });

    test('a tela corrige o mapa e relê', () {
      final palpite = CatalogImport.parseText(semNomes);
      final corrigido = {...palpite.mapping, 'name': 4, 'description': 0};
      final r = CatalogImport.parseFile(
        'p.csv',
        Uint8List.fromList(utf8.encode(semNomes)),
        mapping: corrigido,
      );
      expect(r.products.first.name, startsWith('Linha de algodão'));
      expect(r.products.first.description, 'Linha azul');
      expect(r.columns[4].confianca, Confianca.certo);
      expect(r.mapping, corrigido);
    });

    test('mapa sem nome nem preço avisa e devolve as colunas', () {
      final r = CatalogImport.parseText(
        semNomes,
        mapping: {'stock': 2, 'campo_que_nao_existe': 1, 'image': -1},
      );
      expect(r.products, isEmpty);
      expect(r.warnings.single, contains('nome e preço'));
      expect(r.columns.length, 5);
      expect(r.mapping, {'stock': 2});
    });

    test('número longo vira código; coluna SKU também', () {
      final r = CatalogImport.parseText(
        'nome;preco;sku\n'
        'Agulha;2,50;AG-01\nAgulha;2,50;AG-01\n',
      );
      expect(r.columns[2].field, 'codigo');
      expect(r.products.single.codigo, 'AG-01');

      final g = CatalogImport.parseText(
        'Item;Preço de venda;x\n'
        'Agulha;2,50;7891234567890\n',
      );
      expect(g.columns.map((c) => c.field), ['name', 'price', 'codigo']);
      expect(g.columns[1].confianca, Confianca.provavel);
    });

    test('CSV com título em cima e linha vazia', () {
      final r = CatalogImport.parseText(
        'Tabela da AAL\n\nnome;preco;estoque\nTesoura;19,90;2\n',
      );
      expect(r.headerLine, 3);
      expect(r.products.single.name, 'Tesoura');
      expect(r.products.single.variants['']!.price, 19.9);
    });
  });
}
