import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:app_loja_digital/helpers/br_format.dart';
import 'package:archive/archive.dart';
import 'package:csv/csv.dart';

/// Foto colada sobre as células do Excel, ligada à linha em que está.
class ImportedPhoto {
  const ImportedPhoto(this.bytes, this.mimeType, this.line);

  final Uint8List bytes;

  /// `image/jpeg` ou `image/png` (outros formatos não são lidos).
  final String mimeType;

  /// Linha da planilha, como o Excel mostra (1 = primeira).
  final int line;
}

/// Produto lido de uma planilha (antes de virar `Product`).
class ImportedProduct {
  ImportedProduct(this.key, this.name);

  final String key;
  final String name;
  String description = '';
  String category = 'Outros';

  /// A planilha trouxe a categoria (sem ela, [category] é só o padrão).
  bool categoriaInformada = false;

  /// Variantes cuja célula de estoque veio vazia: ao atualizar, o estoque
  /// que a loja já tem fica como está.
  final Set<String> semEstoque = {};

  /// Código do produto (SKU, referência, código de barras): o da 1ª linha.
  String codigo = '';
  final List<String> images = [];

  /// Fotos de dentro do .xlsx, na ordem das linhas.
  final List<ImportedPhoto> photos = [];

  /// variante -> (preço, estoque)
  final Map<String, ({num price, int stock})> variants = {};

  /// variante -> código, quando a linha da variante tem um.
  final Map<String, String> variantCodes = {};
}

/// Quanto o palpite de uma coluna merece confiança.
enum Confianca {
  /// O nome da coluna é um dos nomes conhecidos (ou a pessoa escolheu).
  certo,

  /// O nome lembra um campo, ou o conteúdo tem a cara dele.
  provavel,

  /// Não sei o que é: a coluna é ignorada.
  nenhum,
}

/// Palpite sobre o que uma coluna da planilha guarda.
class ColumnGuess {
  const ColumnGuess(this.column, this.header, this.field, this.confianca);

  /// Posição da coluna (0 = A).
  final int column;

  /// Texto do cabeçalho, como está na planilha.
  final String header;

  /// Um de [CatalogImport.fields], ou `null` quando [confianca] é `nenhum`.
  final String? field;
  final Confianca confianca;
}

/// Linha que não entrou, com o motivo.
class RowProblem {
  const RowProblem(this.line, this.reason);

  /// Linha da planilha (1 = primeira).
  final int line;
  final String reason;

  @override
  String toString() => 'Linha $line: $reason.';
}

class CatalogImportResult {
  CatalogImportResult(
    this.products,
    this.format,
    this.warnings, {
    this.columns = const [],
    this.headerLine,
    this.problems = const [],
    this.sheets = const [],
    this.sheet,
    this.exemplos = const {},
  });

  final List<ImportedProduct> products;
  final String format;

  /// Tudo que a pessoa precisa saber, já em frases (inclui [problems]).
  final List<String> warnings;

  /// Um palpite por coluna do cabeçalho.
  final List<ColumnGuess> columns;

  /// Linha do cabeçalho (1 = primeira); `null` quando não há planilha.
  final int? headerLine;

  /// Linhas que não entraram, cada uma com número e motivo.
  final List<RowProblem> problems;

  /// Abas do .xlsx, na ordem do Excel (vazio para outros formatos).
  final List<String> sheets;

  /// Aba lida.
  final String? sheet;

  /// Coluna → primeiro valor preenchido abaixo do cabeçalho (para a pessoa
  /// conferir o que cada coluna guarda).
  final Map<int, String> exemplos;

  /// Mapa campo → coluna em uso; a tela corrige e devolve em `mapping:`.
  Map<String, int> get mapping => {
    for (final c in columns)
      if (c.field != null) c.field!: c.column,
  };
}

/// Importação de catálogo: CSV, Excel (.xlsx), JSON, texto colado ou link
/// do Google Planilhas. Colunas reconhecidas:
///
/// 1. **Exportação da Shopify** (Produtos → Exportar → CSV). Várias linhas
///    por produto, ligadas pelo `Handle`; a 1ª traz título/descrição/fotos.
///    A Nuvemshop e outras plataformas exportam algo muito parecido; colunas
///    equivalentes em português também são reconhecidas.
/// 2. **Planilha simples do app** (pode ser feita no Excel/Google Planilhas):
///    `nome; descricao; categoria; variante; preco; estoque; imagem`.
/// 3. **Planilha da própria loja**: o cabeçalho é procurado nas 10 primeiras
///    linhas, e cada coluna ganha um palpite pelo nome e pelo conteúdo
///    ([CatalogImportResult.columns]); a tela pode corrigir e reler.
///    No .xlsx, as fotos coladas sobre as células vão para a linha delas.
/// 4. **JSON**: lista de produtos, `{"products": [...]}` (inclusive o
///    products.json da Shopify) ou um produto só.
///
/// Aceita separador `,` ou `;` (o Excel em português salva com `;`) e preço
/// com vírgula ou ponto.
class CatalogImport {
  CatalogImport._();

  /// Linhas de produto lidas no máximo; o resto é avisado.
  static const maxLines = 2000;

  /// Campos que uma coluna pode ter.
  static const fields = [
    'key',
    'name',
    'description',
    'category',
    'variant',
    'price',
    'stock',
    'image',
    'codigo',
  ];

  static const templateHeader =
      'nome;descricao;categoria;variante;preco;estoque;imagem';

  static const templateExample =
      'Anel Prata;Anel de prata 925;Anéis;16;89,90;10;https://exemplo.com/anel.jpg\n'
      'Anel Prata;;;18;89,90;5;\n'
      'Brinco Pérola;Brinco com pérola;Brincos;Único;59,90;8;';

  static const jsonExample =
      '[\n'
      '  {"nome": "Anel Prata", "descricao": "Anel de prata 925",\n'
      '   "categoria": "Anéis", "imagens": ["https://exemplo.com/anel.jpg"],\n'
      '   "variantes": [{"nome": "16", "preco": 89.90, "estoque": 10},\n'
      '                 {"nome": "18", "preco": 89.90, "estoque": 5}]},\n'
      '  {"nome": "Brinco Pérola", "preco": 59.90, "estoque": 8}\n'
      ']';

  static String _norm(String s) => s
      .trim()
      .toLowerCase()
      .replaceAll(RegExp('[áàâã]'), 'a')
      .replaceAll(RegExp('[éê]'), 'e')
      .replaceAll('í', 'i')
      .replaceAll(RegExp('[óôõ]'), 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ç', 'c');

  /// Só letras e números, separados por um espaço: "Valor R$" → "valor r".
  static String _clean(String s) =>
      _norm(s).replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();

  /// Nomes de coluna aceitos para cada campo (já normalizados).
  static const Map<String, List<String>> _aliases = {
    'key': ['handle', 'url handle', 'identificador url', 'sku pai'],
    'name': [
      'title',
      'nome',
      'name',
      'titulo',
      'produto',
      'item',
      'mercadoria',
    ],
    'description': [
      'body (html)',
      'descricao',
      'description',
      'body',
      'body html',
    ],
    'category': [
      'type',
      'product category',
      'categoria',
      'categorias',
      'category',
      'product type',
    ],
    'variant': [
      'option1 value',
      'variante',
      'tamanho',
      'valor da variacao 1',
      'variacao',
      'option value',
      'option1',
    ],
    'price': ['variant price', 'preco', 'price', 'preco promocional', 'valor'],
    'stock': [
      'variant inventory qty',
      'estoque',
      'quantidade',
      'stock',
      'inventory',
      'inventory quantity',
      'qtd',
      'qtde',
      'saldo',
    ],
    'image': ['image src', 'imagem', 'image', 'url da imagem', 'foto'],
    'codigo': [
      'variant sku',
      'sku',
      'codigo',
      'cod',
      'ref',
      'referencia',
      'cod barras',
      'codigo de barras',
      'ean',
      'gtin',
      'barcode',
      'variant barcode',
    ],
  };

  /// Arquivo escolhido pelo usuário: decide o formato pela extensão.
  ///
  /// [sheet] escolhe a aba do .xlsx (padrão: a primeira). [mapping]
  /// (campo → coluna) troca os palpites pelo mapa corrigido na tela.
  static CatalogImportResult parseFile(
    String name,
    Uint8List bytes, {
    String? sheet,
    Map<String, int>? mapping,
  }) {
    final ext = name.toLowerCase().split('.').last;
    if (ext == 'xlsx') return _parseXlsx(bytes, sheet, mapping);
    if (ext == 'xls') {
      return CatalogImportResult([], 'Excel antigo', [
        'Arquivos .xls (Excel antigo) não são lidos. No Excel, use "Salvar '
            'como" → .xlsx ou CSV.',
      ]);
    }
    String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      // Excel em português costuma salvar CSV em Latin-1.
      text = latin1.decode(bytes);
    }
    return parseText(text.replaceFirst('﻿', ''), mapping: mapping);
  }

  /// Texto (arquivo CSV/JSON, conteúdo colado ou baixado de um link).
  static CatalogImportResult parseText(
    String text, {
    Map<String, int>? mapping,
  }) {
    final t = text.trimLeft();
    if (t.startsWith('[') || t.startsWith('{')) return parseJson(t);
    return parse(text, mapping: mapping);
  }

  /// Link do Google Planilhas → endereço que baixa a aba como CSV.
  /// A planilha precisa estar compartilhada como "qualquer pessoa com o
  /// link". Outros links são usados como estão.
  static String sheetCsvUrl(String link) {
    final url = link.trim();
    final m = RegExp(
      r'docs\.google\.com/spreadsheets/d/([\w-]+)',
    ).firstMatch(url);
    if (m == null) return url;
    if (url.contains('output=csv') || url.contains('format=csv')) return url;
    final gid = RegExp(r'[#&?]gid=(\d+)').firstMatch(url)?.group(1) ?? '0';
    return 'https://docs.google.com/spreadsheets/d/${m.group(1)}'
        '/export?format=csv&gid=$gid';
  }

  static const _senhaOuAntigo =
      'Esta planilha tem senha (ou é um .xls antigo com outro nome). No '
      'Excel, tire a senha e salve como .xlsx ou CSV.';
  static const _naoLi =
      'Não consegui ler esta planilha do Excel. Salve como '
      'CSV e tente de novo.';

  static CatalogImportResult _parseXlsx(
    Uint8List bytes,
    String? sheet,
    Map<String, int>? mapping,
  ) {
    // Arquivo do Office com senha é um contêiner OLE, não um zip.
    if (bytes.length >= 4 &&
        bytes[0] == 0xD0 &&
        bytes[1] == 0xCF &&
        bytes[2] == 0x11 &&
        bytes[3] == 0xE0) {
      return CatalogImportResult([], 'Excel', [_senhaOuAntigo]);
    }
    try {
      final x = _Xlsx(ZipDecoder().decodeBytes(bytes));
      final sheets = x.sheets();
      final names = [for (final s in sheets) s.name];
      // Zip sem aba (ou bytes que nem são zip: o decoder devolve vazio).
      if (sheets.isEmpty) return CatalogImportResult([], 'Excel', [_naoLi]);
      final chosen =
          sheet == null
              ? sheets.first
              : sheets.where((s) => s.name == sheet).firstOrNull;
      if (chosen == null) {
        return CatalogImportResult([], 'Excel', [
          'Não achei a aba "$sheet" nesta planilha.',
        ], sheets: names);
      }
      final data = x.sheetData(chosen.path);
      final photos = x.photos(chosen.path);
      final r = _parseRows(
        data.rows,
        'Excel',
        mapping: mapping,
        lines: data.lines,
        photos: photos.byLine,
      );
      String n(int k) => k == 1 ? '1 foto' : '$k fotos';
      return CatalogImportResult(
        r.products,
        r.format,
        [
          ...r.warnings,
          if (data.inCellPhotos > 0)
            '${n(data.inCellPhotos)} "dentro da célula" não '
                '${data.inCellPhotos == 1 ? 'foi lida' : 'foram lidas'}. No '
                'Excel, clique na foto e escolha "Colocar sobre as células".',
          if (photos.notJpgPng > 0)
            '${n(photos.notJpgPng)} não '
                '${photos.notJpgPng == 1 ? 'é' : 'são'} JPG nem PNG e '
                '${photos.notJpgPng == 1 ? 'ficou' : 'ficaram'} de fora.',
          if (photos.unanchored > 0)
            '${n(photos.unanchored)} não '
                '${photos.unanchored == 1 ? 'está presa' : 'estão presas'} a '
                'uma linha e ${photos.unanchored == 1 ? 'ficou' : 'ficaram'} '
                'de fora.',
        ],
        columns: r.columns,
        headerLine: r.headerLine,
        problems: r.problems,
        sheets: names,
        sheet: chosen.name,
        exemplos: r.exemplos,
      );
    } catch (_) {
      return CatalogImportResult([], 'Excel', [_naoLi]);
    }
  }

  /// Nomes das abas de um .xlsx, na ordem do Excel.
  static List<String> xlsxSheets(Uint8List bytes) => [
    for (final s in _Xlsx(ZipDecoder().decodeBytes(bytes)).sheets()) s.name,
  ];

  /// Lê uma aba de um .xlsx (um zip com XML) sem pacote de Excel. Sem
  /// [sheet], a primeira. Linhas vazias são puladas.
  static List<List<dynamic>> xlsxRows(Uint8List bytes, {String? sheet}) {
    final x = _Xlsx(ZipDecoder().decodeBytes(bytes));
    final sheets = x.sheets();
    final chosen =
        sheet == null
            ? sheets.firstOrNull
            : sheets.where((s) => s.name == sheet).firstOrNull;
    if (chosen == null) return [];
    return x.sheetData(chosen.path).rows;
  }

  /// JSON → mesmas linhas da planilha do app, e daí o parser comum.
  static CatalogImportResult parseJson(String text) {
    dynamic data;
    try {
      data = jsonDecode(text);
    } on FormatException catch (e) {
      return CatalogImportResult([], 'JSON', ['JSON inválido: ${e.message}']);
    }
    final List<dynamic> list;
    if (data is List) {
      list = data;
    } else if (data is Map && (data['products'] ?? data['produtos']) is List) {
      list = (data['products'] ?? data['produtos']) as List;
    } else if (data is Map) {
      list = [data];
    } else {
      list = const [];
    }

    dynamic field(Map m, String key) {
      final names = [key, ...?_aliases[key]];
      for (final e in m.entries) {
        final k = _norm('${e.key}').replaceAll('_', ' ');
        if (names.contains(k)) return e.value;
      }
      return null;
    }

    String str(dynamic v) => v == null ? '' : '$v';

    final rows = <List<dynamic>>[
      [
        'nome',
        'descricao',
        'categoria',
        'variante',
        'preco',
        'estoque',
        'imagem',
      ],
    ];
    final warnings = <String>[];
    for (final (i, raw) in list.indexed) {
      if (raw is! Map) {
        warnings.add('Item ${i + 1}: não é um produto, ignorado.');
        continue;
      }
      final name = str(field(raw, 'name')).trim();
      final images =
          <String>[
            for (final img
                in (raw['images'] ?? raw['imagens'] ?? const []) as List)
              img is Map ? str(img['src'] ?? img['url']) : str(img),
            if (field(raw, 'image') is String) field(raw, 'image') as String,
          ].where((u) => u.startsWith('http')).toList();
      final variants = ((raw['variants'] ?? raw['variantes']) as List?) ?? [];
      final lines =
          variants.isEmpty
              ? [
                ['', str(field(raw, 'price')), str(field(raw, 'stock') ?? 0)],
              ]
              : [
                for (final v in variants.whereType<Map>())
                  [
                    str(field(v, 'variant') ?? v['title'] ?? field(v, 'name')),
                    str(field(v, 'price')),
                    str(field(v, 'stock') ?? 0),
                  ],
              ];
      for (final (j, l) in lines.indexed) {
        rows.add([
          name,
          j == 0 ? str(field(raw, 'description')) : '',
          j == 0 ? str(field(raw, 'category')) : '',
          l[0],
          l[1],
          l[2],
          j < images.length ? images[j] : '',
        ]);
      }
      // Fotos que sobraram (mais fotos que variantes).
      for (final img in images.skip(lines.length)) {
        rows.add([name, '', '', '', '', '', img]);
      }
    }
    final r = parseRows(rows, 'JSON');
    return CatalogImportResult(
      r.products,
      r.format,
      [...warnings, ...r.warnings],
      columns: r.columns,
      headerLine: r.headerLine,
      problems: r.problems,
    );
  }

  static CatalogImportResult parse(String text, {Map<String, int>? mapping}) {
    // Linhas vazias ficam, para o número da linha bater com o arquivo.
    return _parseRows(
      CsvDecoder(
        fieldDelimiter: _delimiter(text),
        skipEmptyLines: false,
      ).convert(text),
      null,
      mapping: mapping,
    );
  }

  /// Separador do CSV, olhando as 10 primeiras linhas (a 1ª pode ser um
  /// título sem nenhum). Conta só fora das aspas e vence quem aparece a
  /// mesma quantidade de vezes no maior número de linhas: no CSV do Excel em
  /// português, a descrição com vírgula sem aspas e o "89,90" variam de linha
  /// para linha, o ";" não. Empate fica com ";"; nenhum dos dois, ",".
  static String _delimiter(String text) {
    final semis = <int>[], commas = <int>[];
    var semi = 0, comma = 0;
    var inQuotes = false;
    void endLine() {
      semis.add(semi);
      commas.add(comma);
      semi = comma = 0;
    }

    for (var i = 0; i < text.length && semis.length < 10; i++) {
      final c = text[i];
      if (c == '"') {
        inQuotes = !inQuotes;
      } else if (!inQuotes) {
        if (c == '\n') {
          endLine();
        } else if (c == ';') {
          semi++;
        } else if (c == ',') {
          comma++;
        }
      }
    }
    if (semis.length < 10) endLine();

    int score(List<int> counts) {
      final freq = <int, int>{};
      for (final n in counts) {
        if (n > 0) freq[n] = (freq[n] ?? 0) + 1;
      }
      return freq.values.fold(0, math.max);
    }

    final s = score(semis), c = score(commas);
    if (s == 0 && c == 0) return ',';
    return c > s ? ',' : ';';
  }

  static bool _isEmptyRow(List<dynamic> row) =>
      row.every((c) => '$c'.trim().isEmpty);

  /// Lê as linhas de uma planilha já aberta, com palpite de colunas.
  static CatalogImportResult parseRows(
    List<List<dynamic>> rows, [
    String? sourceFormat,
  ]) => _parseRows(rows, sourceFormat);

  /// [mapping]: campo → coluna, escolhido na tela (sem ele, palpite).
  /// [lines]: número de cada linha na planilha (padrão: posição + 1).
  /// [photos]: fotos por número de linha.
  static CatalogImportResult _parseRows(
    List<List<dynamic>> rows,
    String? sourceFormat, {
    Map<String, int>? mapping,
    List<int>? lines,
    Map<int, List<ImportedPhoto>>? photos,
  }) {
    if (rows.isEmpty || rows.every(_isEmptyRow)) {
      return CatalogImportResult([], 'vazio', ['A planilha está vazia.']);
    }
    int lineOf(int r) => lines != null && r < lines.length ? lines[r] : r + 1;

    final h = _findHeader(rows);
    final header = [for (final c in rows[h]) '$c'.trim()];
    final columns =
        mapping != null
            ? _fromMapping(header, mapping)
            : _guess(header, rows.skip(h + 1).take(50).toList());
    final col = <String, int>{
      for (final c in columns)
        if (c.field != null) c.field!: c.column,
    };
    final exemplos = <int, String>{};
    for (final row in rows.skip(h + 1).take(50)) {
      for (final (i, c) in row.indexed) {
        final t = '$c'.trim();
        if (t.isNotEmpty) exemplos.putIfAbsent(i, () => t);
      }
    }

    if (!col.containsKey('name') || !col.containsKey('price')) {
      return CatalogImportResult(
        [],
        'desconhecido',
        [
          'Não encontrei as colunas de nome e preço. Use a exportação da '
              'Shopify/Nuvemshop ou o modelo do app ($templateHeader).',
        ],
        columns: columns,
        headerLine: lineOf(h),
        exemplos: exemplos,
      );
    }
    final format =
        sourceFormat ??
        (header.any((c) => _norm(c) == 'handle') ? 'Shopify' : 'planilha');

    String cell(List<dynamic> row, String field) {
      final i = col[field];
      if (i == null || i >= row.length) return '';
      return '${row[i]}'.trim();
    }

    final problems = <RowProblem>[];
    final avisosDeEstoque = <String>[];
    final byKey = <String, ImportedProduct>{};
    final usedPhotoLines = <int>{};
    ImportedProduct? last;
    var count = 0;
    var cut = false;
    for (var r = h + 1; r < rows.length; r++) {
      final row = rows[r];
      if (_isEmptyRow(row)) continue;
      if (count == maxLines) {
        cut = true;
        break;
      }
      count++;
      final line = lineOf(r);
      final name = cell(row, 'name');
      final keyCell = cell(row, 'key');
      // Shopify: linhas de variante/foto repetem o Handle sem o título.
      final key =
          keyCell.isNotEmpty
              ? keyCell
              : name.isNotEmpty
              ? _norm(name)
              : last?.key;
      if (key == null) {
        problems.add(RowProblem(line, 'sem nome de produto, ignorada'));
        continue;
      }

      final product = byKey.putIfAbsent(key, () {
        if (name.isEmpty) {
          problems.add(RowProblem(line, 'produto sem nome, ignorado'));
        }
        return ImportedProduct(key, name);
      });
      if (product.name.isEmpty) continue;
      last = product;

      final description = cell(row, 'description');
      if (description.isNotEmpty && product.description.isEmpty) {
        product.description =
            description.replaceAll(RegExp(r'<[^>]*>'), ' ').trim();
      }
      final category = cell(row, 'category');
      if (category.isNotEmpty && !product.categoriaInformada) {
        final ultima = category.split('>').last.trim();
        if (ultima.isNotEmpty) {
          product.category = ultima;
          product.categoriaInformada = true;
        }
      }
      final image = cell(row, 'image');
      if (image.startsWith('http') && !product.images.contains(image)) {
        product.images.add(image);
      }
      final codigo = cell(row, 'codigo');
      if (codigo.isNotEmpty && product.codigo.isEmpty) product.codigo = codigo;
      final rowPhotos = photos?[line];
      if (rowPhotos != null && usedPhotoLines.add(line)) {
        product.photos.addAll(rowPhotos);
      }

      final variant = cell(row, 'variant');
      final variantName =
          variant.isEmpty || _norm(variant) == 'default title' ? '' : variant;
      final priceText = cell(row, 'price');
      if (priceText.isEmpty) {
        // Shopify: linha só de foto (sem título nem variante) não é erro.
        if (name.isNotEmpty || variant.isNotEmpty) {
          problems.add(RowProblem(line, 'sem preço, ignorada'));
        }
        continue;
      }
      final price = _price(priceText);
      if (price == null) {
        problems.add(
          RowProblem(line, 'o preço "$priceText" não é um valor, ignorada'),
        );
        continue;
      }
      if (price < 0) {
        problems.add(RowProblem(line, 'preço negativo ($priceText), ignorada'));
        continue;
      }
      final stockText = cell(row, 'stock');
      product.variants[variantName] = (
        price: price,
        stock: int.tryParse(Br.digits(stockText)) ?? 0,
      );
      // Texto sem número ("—", "sem") vale vazio: não zera o que a loja
      // já tem.
      final semNumero = stockText.isNotEmpty && Br.digits(stockText).isEmpty;
      if (semNumero) {
        avisosDeEstoque.add(
          'Linha $line: o estoque "$stockText" não é número; fica o que '
          'a loja já tem.',
        );
      }
      if (stockText.isEmpty || semNumero) {
        product.semEstoque.add(variantName);
      } else {
        product.semEstoque.remove(variantName);
      }
      if (codigo.isNotEmpty) product.variantCodes[variantName] = codigo;
    }

    final products =
        byKey.values
            .where((p) => p.name.isNotEmpty && p.variants.isNotEmpty)
            .toList();
    final lostPhotos =
        [
          for (final e
              in (photos ?? const <int, List<ImportedPhoto>>{}).entries)
            if (!usedPhotoLines.contains(e.key)) ...e.value,
        ].length;
    // Foto presa a um produto que ficou de fora (sem preço válido).
    final droppedPhotos = byKey.values
        .where((p) => p.name.isEmpty || p.variants.isEmpty)
        .fold<int>(0, (a, p) => a + p.photos.length);
    return CatalogImportResult(
      products,
      format,
      [
        for (final p in problems) '$p',
        ...avisosDeEstoque,
        if (cut)
          'A planilha tem mais de 2.000 linhas de produto: li as 2.000 '
              'primeiras. Divida o arquivo para importar o resto.',
        if (lostPhotos > 0)
          lostPhotos == 1
              ? '1 foto está fora das linhas de produto e ficou de fora.'
              : '$lostPhotos fotos estão fora das linhas de produto e '
                  'ficaram de fora.',
        if (droppedPhotos > 0)
          droppedPhotos == 1
              ? '1 foto é de produto ignorado e ficou de fora.'
              : '$droppedPhotos fotos são de produtos ignorados e '
                  'ficaram de fora.',
      ],
      columns: columns,
      headerLine: lineOf(h),
      problems: problems,
      exemplos: exemplos,
    );
  }

  /// Linha do cabeçalho entre as 10 primeiras: a que tem mais nomes de
  /// coluna conhecidos (certo vale 2, provável 1; precisa de 2). Sem isso,
  /// a 1ª com dois textos.
  static int _findHeader(List<List<dynamic>> rows) {
    final limit = math.min(rows.length, 10);
    var best = -1, bestScore = 0;
    for (var r = 0; r < limit; r++) {
      final fields = <String, int>{};
      for (final c in rows[r]) {
        for (final m in _nameMatches('$c', 0)) {
          final s = m.certo ? 2 : 1;
          if ((fields[m.field] ?? 0) < s) fields[m.field] = s;
        }
      }
      final score = fields.values.fold(0, (a, b) => a + b);
      if (score > bestScore) {
        best = r;
        bestScore = score;
      }
    }
    // Um palpite fraco só (1 ponto) pode ser um produto ("Produto X").
    if (bestScore >= 2) return best;
    for (var r = 0; r < limit; r++) {
      final texts = rows[r]
          .map((c) => '$c'.trim())
          .where((c) => c.isNotEmpty && num.tryParse(c) == null);
      if (texts.length >= 2) return r;
    }
    for (var r = 0; r < limit; r++) {
      if (!_isEmptyRow(rows[r])) return r;
    }
    return 0;
  }

  /// Campos que o nome de uma coluna sugere.
  static List<_Match> _nameMatches(String header, int column) {
    final h = _clean(header);
    final out = <_Match>[];
    if (h.isNotEmpty) {
      _aliases.forEach((field, names) {
        for (final (i, n) in names.indexed) {
          final a = _clean(n);
          if (h == a) {
            out.add(_Match(field, column, true, i, a.length));
          } else if (a.length >= 3 && ' $h '.contains(' $a ')) {
            out.add(_Match(field, column, false, i, a.length));
          }
        }
      });
    }
    // "Valor R$" é cabeçalho; "R$ 5,90" (com número) é dado.
    if (header.contains(r'R$') && !RegExp(r'\d').hasMatch(header)) {
      out.add(_Match('price', column, false, 99, 2));
    }
    return out;
  }

  static final _money = RegExp(
    r'^-?(R\$\s*)?(\d+[.,]\d{1,2}|\d{1,3}(\.\d{3})+,\d{2})$|R\$',
  );
  static final _int = RegExp(r'^\d+$');

  /// Campo que o conteúdo de uma coluna sugere.
  static String? _contentKind(List<String> values) {
    if (values.isEmpty) return null;
    bool most(bool Function(String) f) =>
        values.where(f).length >= values.length * 0.8;
    if (most((v) => v.startsWith('http'))) return 'image';
    if (most(_money.hasMatch)) return 'price';
    if (most((v) => _int.hasMatch(v) && v.length >= 8)) return 'codigo';
    if (most(_int.hasMatch)) return 'stock';
    if (most((v) => num.tryParse(v.replaceAll(',', '.')) == null)) {
      final avg = values.fold<int>(0, (t, v) => t + v.length) / values.length;
      return avg >= 30 ? 'description' : 'name';
    }
    return null;
  }

  /// Um palpite por coluna: primeiro pelo nome, depois pelo conteúdo.
  static List<ColumnGuess> _guess(
    List<String> header,
    List<List<dynamic>> sample,
  ) {
    final matches = [for (final (i, h) in header.indexed) ..._nameMatches(h, i)]
      ..sort((a, b) {
        if (a.certo != b.certo) return a.certo ? -1 : 1;
        final c =
            a.certo
                ? a.aliasIndex.compareTo(b.aliasIndex)
                : b.length.compareTo(a.length);
        return c != 0 ? c : a.column.compareTo(b.column);
      });
    final byColumn = <int, (String, Confianca)>{};
    final taken = <String>{};
    for (final m in matches) {
      if (byColumn.containsKey(m.column) || taken.contains(m.field)) continue;
      byColumn[m.column] = (
        m.field,
        m.certo ? Confianca.certo : Confianca.provavel,
      );
      taken.add(m.field);
    }
    for (var i = 0; i < header.length; i++) {
      if (byColumn.containsKey(i)) continue;
      final kind = _contentKind([
        for (final row in sample)
          if (i < row.length && '${row[i]}'.trim().isNotEmpty)
            '${row[i]}'.trim(),
      ]);
      if (kind != null && taken.add(kind)) {
        byColumn[i] = (kind, Confianca.provavel);
      }
    }
    return [
      for (final (i, h) in header.indexed)
        ColumnGuess(i, h, byColumn[i]?.$1, byColumn[i]?.$2 ?? Confianca.nenhum),
    ];
  }

  /// Palpites a partir do mapa corrigido: o que a pessoa escolheu é certo.
  static List<ColumnGuess> _fromMapping(
    List<String> header,
    Map<String, int> mapping,
  ) {
    final byColumn = <int, String>{};
    mapping.forEach((field, column) {
      if (fields.contains(field) && column >= 0) byColumn[column] = field;
    });
    final width = math.max(
      header.length,
      byColumn.keys.fold<int>(0, (a, b) => math.max(a, b + 1)),
    );
    return [
      for (var i = 0; i < width; i++)
        ColumnGuess(
          i,
          i < header.length ? header[i] : '',
          byColumn[i],
          byColumn[i] == null ? Confianca.nenhum : Confianca.certo,
        ),
    ];
  }

  /// "89,90", "1.234,56", "R$ 10", "-5" ou número do JSON/Excel ("89.9").
  /// `null` quando a célula inteira não é um valor: "#DIV/0!", "3x de 29,90"
  /// ou "sob consulta" viram problema da linha, nunca R$ 0 nem outro número.
  static num? _price(String text) {
    final clean = text.replaceAll(' ', ' ');
    // Número do Excel em notação científica ("1.5E-2").
    if (RegExp(r'^\s*-?\d+(\.\d+)?[eE][-+]?\d+\s*$').hasMatch(clean)) {
      return num.parse(clean.trim());
    }
    final m = RegExp(
      r'^\s*(-)?\s*(?:R\$)?\s*(-)?\s*(\d[\d.,]*)\s*$',
      caseSensitive: false,
    ).firstMatch(clean);
    if (m == null) return null;
    final negative = m.group(1) != null || m.group(2) != null;
    final t = m.group(3)!;
    final num? value;
    // "1.234" / "12.345.678": ponto de milhar (preço não tem 3 decimais).
    if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) {
      value = num.parse(t.replaceAll('.', ''));
    } else if (RegExp(r'^\d+(\.\d+)?$').hasMatch(t)) {
      value = num.parse(t);
    } else if (RegExp(r'^\d{1,3}(\.\d{3})*,\d+$|^\d+,\d+$').hasMatch(t)) {
      // "89,90", "1.234,56".
      value = num.parse(t.replaceAll('.', '').replaceAll(',', '.'));
    } else {
      // "1,2,3", "12.", "1.2.3": não é um valor (antes virava R$ 0).
      value = null;
    }
    if (value == null) return null;
    return negative ? -value : value;
  }
}

class _Match {
  _Match(this.field, this.column, this.certo, this.aliasIndex, this.length);
  final String field;
  final int column;
  final bool certo;
  final int aliasIndex;
  final int length;
}

/// Leitor mínimo de .xlsx: abas, células e fotos sobre as células.
class _Xlsx {
  _Xlsx(this.zip);

  final Archive zip;

  String read(String path) {
    final f = zip.findFile(path);
    return f == null ? '' : utf8.decode(f.content);
  }

  static String? attr(String attrs, String name) =>
      RegExp('(?:^|\\s)$name="([^"]*)"').firstMatch(attrs)?.group(1);

  static String unescape(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');

  /// "xl/worksheets/" + "../drawings/d1.xml" → "xl/drawings/d1.xml".
  static String resolve(String dir, String target) {
    if (target.startsWith('/')) return target.substring(1);
    final parts = dir.split('/')..removeWhere((p) => p.isEmpty);
    for (final p in target.split('/')) {
      if (p == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else if (p != '.' && p.isNotEmpty) {
        parts.add(p);
      }
    }
    return parts.join('/');
  }

  static String dirOf(String path) =>
      path.contains('/') ? path.substring(0, path.lastIndexOf('/') + 1) : '';

  /// Relações de um arquivo: id → (caminho, tipo).
  Map<String, (String, String)> rels(String path) {
    final dir = dirOf(path);
    final file = '${dir}_rels/${path.substring(dir.length)}.rels';
    return {
      for (final m in RegExp(
        r'<Relationship\b([^>]*?)/?>',
      ).allMatches(read(file)))
        if (attr(m.group(1)!, 'Id') != null &&
            attr(m.group(1)!, 'Target') != null)
          attr(m.group(1)!, 'Id')!: (
            resolve(dir, attr(m.group(1)!, 'Target')!),
            attr(m.group(1)!, 'Type') ?? '',
          ),
    };
  }

  /// Abas na ordem do Excel; sem `workbook.xml`, os `sheetN.xml` que houver.
  List<({String name, String path})> sheets() {
    final wbRels = rels('xl/workbook.xml');
    final out = <({String name, String path})>[];
    for (final m in RegExp(
      r'<sheet\b([^>]*?)/?>',
    ).allMatches(read('xl/workbook.xml'))) {
      final name = attr(m.group(1)!, 'name');
      final path = wbRels[attr(m.group(1)!, 'r:id')]?.$1;
      if (name != null && path != null && zip.findFile(path) != null) {
        out.add((name: unescape(name), path: path));
      }
    }
    if (out.isNotEmpty) return out;
    final n = RegExp(r'^xl/worksheets/sheet(\d+)\.xml$');
    final files = [
      for (final f in zip.files)
        if (n.hasMatch(f.name)) f.name,
    ]..sort(
      (a, b) => int.parse(
        n.firstMatch(a)!.group(1)!,
      ).compareTo(int.parse(n.firstMatch(b)!.group(1)!)),
    );
    return [
      for (final (i, f) in files.indexed) (name: 'Planilha${i + 1}', path: f),
    ];
  }

  /// Células da aba, linhas com o número delas e fotos "dentro da célula".
  ({List<List<dynamic>> rows, List<int> lines, int inCellPhotos}) sheetData(
    String path,
  ) {
    final textTag = RegExp(r'<t[^>]*>([\s\S]*?)</t>');
    final shared = <String>[
      for (final si in RegExp(
        r'<si>([\s\S]*?)</si>',
      ).allMatches(read('xl/sharedStrings.xml')))
        unescape(
          textTag.allMatches(si.group(1)!).map((t) => t.group(1)!).join(),
        ),
    ];
    final sheet = read(path);
    final rows = <List<dynamic>>[];
    final lines = <int>[];
    var inCell = 0;
    var counter = 0;
    for (final row in RegExp(
      r'<row\b([^>]*?)(?:/>|>([\s\S]*?)</row>)',
    ).allMatches(sheet)) {
      counter = int.tryParse(attr(row.group(1)!, 'r') ?? '') ?? counter + 1;
      final cells = <int, String>{};
      for (final c in RegExp(
        r'<c\b([^>]*?)(?:/>|>([\s\S]*?)</c>)',
      ).allMatches(row.group(2) ?? '')) {
        final attrs = c.group(1)!;
        // Foto "dentro da célula" (Excel 365): a célula aponta para richData.
        if (attr(attrs, 'vm') != null) inCell++;
        final ref = attr(attrs, 'r');
        if (ref == null || !RegExp(r'^[A-Z]+\d+$').hasMatch(ref)) continue;
        final type = attr(attrs, 't');
        final body = c.group(2) ?? '';
        final v = RegExp(r'<v>([\s\S]*?)</v>').firstMatch(body)?.group(1);
        final String value;
        if (type == 's' && v != null) {
          value = shared[int.parse(v)];
        } else if (type == 'inlineStr') {
          value = unescape(textTag.firstMatch(body)?.group(1) ?? '');
        } else {
          value = unescape(v ?? '');
        }
        cells[_colIndex(ref)] = value;
      }
      if (cells.values.every((v) => v.trim().isEmpty)) continue;
      final width = cells.keys.reduce(math.max) + 1;
      rows.add([for (var i = 0; i < width; i++) cells[i] ?? '']);
      lines.add(counter);
    }
    return (rows: rows, lines: lines, inCellPhotos: inCell);
  }

  static int _colIndex(String ref) {
    var n = 0;
    for (final ch in ref.replaceAll(RegExp(r'\d'), '').codeUnits) {
      n = n * 26 + (ch - 64);
    }
    return n - 1;
  }

  static String? mimeOf(Uint8List b) {
    if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (b.length >= 8 &&
        b[0] == 0x89 &&
        b[1] == 0x50 &&
        b[2] == 0x4E &&
        b[3] == 0x47) {
      return 'image/png';
    }
    return null;
  }

  /// Fotos sobre as células da aba, pela âncora do desenho.
  ({Map<int, List<ImportedPhoto>> byLine, int notJpgPng, int unanchored})
  photos(String sheetPath) {
    final byLine = <int, List<ImportedPhoto>>{};
    var notJpgPng = 0, unanchored = 0;
    final anchor = RegExp(
      r'<(?:\w+:)?(twoCellAnchor|oneCellAnchor|absoluteAnchor)\b[\s\S]*?</(?:\w+:)?\1>',
    );
    final fromRow = RegExp(
      r'<(?:\w+:)?from>[\s\S]*?<(?:\w+:)?row>(\d+)</(?:\w+:)?row>',
    );
    final blip = RegExp(r'<(?:\w+:)?blip\b[^>]*?\b\w+:embed="([^"]+)"');
    for (final (path, type) in rels(sheetPath).values) {
      if (!type.endsWith('/drawing')) continue;
      final media = rels(path);
      for (final a in anchor.allMatches(read(path))) {
        final rid = blip.firstMatch(a.group(0)!)?.group(1);
        if (rid == null) continue; // forma ou gráfico, não foto
        final row = fromRow.firstMatch(a.group(0)!)?.group(1);
        if (a.group(1) == 'absoluteAnchor' || row == null) {
          unanchored++;
          continue;
        }
        final file = media[rid] == null ? null : zip.findFile(media[rid]!.$1);
        if (file == null) continue;
        final bytes = Uint8List.fromList(file.content);
        final mime = mimeOf(bytes);
        if (mime == null) {
          notJpgPng++;
          continue;
        }
        final line = int.parse(row) + 1; // a âncora conta do zero
        byLine
            .putIfAbsent(line, () => [])
            .add(ImportedPhoto(bytes, mime, line));
      }
    }
    return (byLine: byLine, notJpgPng: notJpgPng, unanchored: unanchored);
  }
}
