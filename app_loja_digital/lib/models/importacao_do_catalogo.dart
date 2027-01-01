import 'dart:typed_data';

import 'package:app_loja_digital/models/item_size.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/services/catalog_import.dart';

/// L37: o que a importação vai fazer com cada produto da planilha, antes de
/// gravar qualquer coisa (regras 6 a 8 da ficha
/// `_hub/fichas/LOJA-armarinhos-da-ju.md`). Sem Firebase aqui: a tela mostra
/// o plano e o gravador (services/gravador_do_catalogo.dart) executa.

/// Texto para comparar nomes e códigos: minúsculas, sem acento, espaços
/// juntos.
String chaveDeTexto(String s) => s
    .trim()
    .toLowerCase()
    .replaceAll(RegExp('[áàâãä]'), 'a')
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[íìîï]'), 'i')
    .replaceAll(RegExp('[óòôõö]'), 'o')
    .replaceAll(RegExp('[úùûü]'), 'u')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp(r'\s+'), ' ');

/// Nome que a variante sem nome ganha na loja.
const nomeDaVarianteUnica = 'Único';

enum AcaoDaImportacao { novo, atualiza, problema }

/// Uma linha da prévia.
class ItemDaImportacao {
  const ItemDaImportacao(
    this.importado,
    this.acao, {
    this.existente,
    this.motivo = '',
  });

  final ImportedProduct importado;
  final AcaoDaImportacao acao;

  /// O produto da loja que vai ser atualizado (só em [AcaoDaImportacao.atualiza]).
  final Product? existente;

  /// Por que não entra (só em [AcaoDaImportacao.problema]).
  final String motivo;
}

class PlanoDaImportacao {
  const PlanoDaImportacao(this.itens);

  final List<ItemDaImportacao> itens;

  Iterable<ItemDaImportacao> _de(AcaoDaImportacao a) =>
      itens.where((i) => i.acao == a);

  List<ItemDaImportacao> get novos => _de(AcaoDaImportacao.novo).toList();
  List<ItemDaImportacao> get atualizados =>
      _de(AcaoDaImportacao.atualiza).toList();
  List<ItemDaImportacao> get problemas =>
      _de(AcaoDaImportacao.problema).toList();

  /// O que vai ser gravado (novos e atualizados, na ordem da planilha).
  List<ItemDaImportacao> get aGravar =>
      itens.where((i) => i.acao != AcaoDaImportacao.problema).toList();
}

const motivoSemVaga =
    'passa do limite de produtos do plano (mude de plano para importar)';
const motivoSemPermissaoDeCriar =
    'você não tem permissão para cadastrar produto';
const motivoSemPermissaoDeEditar = 'você não tem permissão para editar produto';
const motivoRepetido =
    'é o mesmo produto de outra linha da planilha (fica a primeira)';
const motivoSemVariante =
    'na loja este produto tem variantes: informe a coluna de variante';

/// Linha sem variante num produto da loja com duas ou mais variantes e
/// nenhuma "Único": não dá para saber em qual entra (criaria uma falsa).
bool _faltaVariante(ImportedProduct p, Product existente) =>
    p.variants.containsKey('') &&
    existente.sizes.length >= 2 &&
    !existente.sizes.any(
      (s) => chaveDeTexto(s.name) == chaveDeTexto(nomeDaVarianteUnica),
    );

/// O produto da loja que é "o mesmo" do da planilha (regra 7): mesmo código;
/// sem código igual, mesmo nome e, se a planilha trouxe, mesma categoria.
/// Produto com outro código não serve, mesmo com o nome igual.
Product? produtoIgual(ImportedProduct p, Iterable<Product> existentes) {
  final vivos = existentes.where((e) => !e.deleted).toList();
  final codigo = chaveDeTexto(p.codigo);
  if (codigo.isNotEmpty) {
    for (final e in vivos) {
      if (chaveDeTexto(e.codigo) == codigo) return e;
    }
  }
  final nome = chaveDeTexto(p.name);
  final categoria = chaveDeTexto(p.category);
  for (final e in vivos) {
    if (chaveDeTexto(e.name) != nome) continue;
    if (codigo.isNotEmpty && e.codigo.trim().isNotEmpty) continue;
    if (p.categoriaInformada && chaveDeTexto(e.category) != categoria) {
      continue;
    }
    return e;
  }
  return null;
}

/// Monta a prévia. [vagas]: quantos produtos novos o plano ainda aceita
/// (`null` = sem limite).
PlanoDaImportacao planejarImportacao({
  required List<ImportedProduct> importados,
  required Iterable<Product> existentes,
  int? vagas,
  bool podeCriar = true,
  bool podeEditar = true,
}) {
  final usados = <Product>{};
  // Os novos já planejados, como produto, para achar repetidos dentro da
  // própria planilha (mesmo código, ou nome e categoria, em grupos
  // diferentes).
  final planejados = <Product>[];
  final itens = <ItemDaImportacao>[];
  var novos = 0;
  for (final p in importados) {
    final igual = produtoIgual(p, existentes);
    // O produto da loja ganha: uma linha que renomeia pelo código não vira
    // repetida de uma linha nova com o mesmo nome.
    if (igual == null && produtoIgual(p, planejados) != null) {
      itens.add(
        ItemDaImportacao(p, AcaoDaImportacao.problema, motivo: motivoRepetido),
      );
      continue;
    }
    if (igual != null) {
      if (!usados.add(igual)) {
        itens.add(
          ItemDaImportacao(
            p,
            AcaoDaImportacao.problema,
            motivo: motivoRepetido,
          ),
        );
      } else if (_faltaVariante(p, igual)) {
        itens.add(
          ItemDaImportacao(
            p,
            AcaoDaImportacao.problema,
            motivo: motivoSemVariante,
          ),
        );
      } else if (!podeEditar) {
        itens.add(
          ItemDaImportacao(
            p,
            AcaoDaImportacao.problema,
            motivo: motivoSemPermissaoDeEditar,
          ),
        );
      } else {
        itens.add(
          ItemDaImportacao(p, AcaoDaImportacao.atualiza, existente: igual),
        );
      }
      continue;
    }
    if (!podeCriar) {
      itens.add(
        ItemDaImportacao(
          p,
          AcaoDaImportacao.problema,
          motivo: motivoSemPermissaoDeCriar,
        ),
      );
    } else if (vagas != null && novos >= vagas) {
      itens.add(
        ItemDaImportacao(p, AcaoDaImportacao.problema, motivo: motivoSemVaga),
      );
    } else {
      novos++;
      planejados.add(
        Product(name: p.name, category: p.category, codigo: p.codigo),
      );
      itens.add(ItemDaImportacao(p, AcaoDaImportacao.novo));
    }
  }
  return PlanoDaImportacao(itens);
}

/// Aplica a linha da planilha num produto: nos novos, tudo; nos que já
/// existem, só o que a planilha trouxe (célula vazia não apaga). O estoque
/// vai para [unidade]; variante que não está na planilha fica como está.
/// Devolve uma cópia: [base] não muda.
Product aplicarImportado(ImportedProduct p, String unidade, {Product? base}) {
  final produto =
      base?.clone() ??
      Product(name: p.name, description: p.description, category: p.category);
  if (base != null) {
    produto.name = p.name;
    if (p.description.trim().isNotEmpty) produto.description = p.description;
    if (p.categoriaInformada) produto.category = p.category;
  }
  if (p.codigo.trim().isNotEmpty) produto.codigo = p.codigo.trim();

  for (final v in p.variants.entries) {
    final nome = v.key.isEmpty ? nomeDaVarianteUnica : v.key;
    ItemSize? tamanho;
    for (final s in produto.sizes) {
      if (chaveDeTexto(s.name) == chaveDeTexto(nome)) tamanho = s;
    }
    // Planilha sem variante num produto de uma variante só: é ela.
    if (tamanho == null && v.key.isEmpty && produto.sizes.length == 1) {
      tamanho = produto.sizes.first;
    }
    final semEstoque = p.semEstoque.contains(v.key);
    if (tamanho == null) {
      produto.sizes.add(
        ItemSize(
          name: nome,
          price: v.value.price,
          stockByLocation: {unidade: semEstoque ? 0 : v.value.stock},
        )..fixados.addAll([if (!semEstoque) unidade]),
      );
    } else {
      tamanho.price = v.value.price;
      if (!semEstoque) {
        tamanho
          ..setStockAt(unidade, v.value.stock)
          ..fixados.add(unidade);
      }
    }
  }

  // Fotos por link: as que ainda não estão no produto, depois das que já
  // estão. As de arquivo entram no gravador (precisam subir).
  produto.newImages = [
    ...produto.images,
    for (final link in p.images)
      if (!produto.images.contains(link)) link,
  ];
  return produto;
}

/// Marca curta de uma foto (dois FNV-1a de 32 bits e o tamanho): a mesma
/// foto importada de novo não entra duas vezes no produto.
String marcaDaFoto(Uint8List bytes) {
  // Dois blocos de 32 bits, e a multiplicação pelo primo do FNV
  // (2^24 + 0x193) feita em partes: na web o inteiro é um double e passaria
  // de 2^53. Assim dá o mesmo resultado no navegador e nos testes.
  int vezesPrimo(int x) => (x * 0x193 + ((x << 24) & 0xffffffff)) & 0xffffffff;
  var a = 0x811c9dc5, b = 0x050c5d1f;
  // Os primeiros 256 KB e o tamanho bastam para reconhecer a mesma foto, e
  // a tela não trava com muitas fotos grandes.
  final n = bytes.length < 262144 ? bytes.length : 262144;
  for (var i = 0; i < n; i++) {
    final byte = bytes[i];
    a = vezesPrimo(a ^ byte);
    b = vezesPrimo(b ^ byte ^ 0x5a);
  }
  return '${a.toRadixString(16).padLeft(8, '0')}'
      '${b.toRadixString(16).padLeft(8, '0')}-${bytes.length}';
}

/// Foto escolhida em "Juntar fotos".
class FotoSolta {
  const FotoSolta(this.nome, this.bytes);

  /// Nome do arquivo, como veio do computador ou do celular.
  final String nome;
  final Uint8List bytes;

  String get tipo =>
      nome.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
}

/// Só JPG e PNG entram (regra 8).
bool fotoAceita(String nomeDoArquivo) =>
    RegExp(r'\.(jpe?g|png)$', caseSensitive: false).hasMatch(nomeDoArquivo);

/// Texto de nome de arquivo: como [chaveDeTexto], e hífen e sublinhado
/// valem espaço (`linha-de-croche` = `Linha de Crochê`).
String chaveDeArquivo(String s) =>
    chaveDeTexto(s.replaceAll(RegExp(r'[-_]+'), ' '));

/// Nome do arquivo sem a pasta e a extensão, para comparar com código e
/// nome.
String raizDoArquivo(String nome) {
  final base = nome.split(RegExp(r'[\\/]')).last;
  final ponto = base.lastIndexOf('.');
  return chaveDeArquivo(ponto > 0 ? base.substring(0, ponto) : base);
}

/// A mesma raiz sem o número de "mais uma foto" do fim: `anel-2`, `anel_2`,
/// `anel (2)`, `anel 2`. `null` quando não há número no fim.
String? raizSemNumero(String raiz) {
  final m = RegExp(
    r'^(.*?)(?:\s*\(\d{1,2}\)|[\s_-]+\d{1,2})$',
  ).firstMatch(raiz);
  final resto = m?.group(1)?.trim();
  return resto == null || resto.isEmpty ? null : resto;
}

/// Liga cada foto a um produto da planilha pelo nome do arquivo: primeiro o
/// código, depois o nome do produto; sem achar, tenta de novo sem o número
/// do fim. Devolve, para cada foto (na ordem), a `key` do produto ou `null`
/// (a foto vai para a lista de "ligar à mão").
List<String?> ligarFotos(List<String> nomes, List<ImportedProduct> produtos) {
  final porCodigo = <String, String>{};
  final porNome = <String, String>{};
  for (final p in produtos) {
    final c = chaveDeArquivo(p.codigo);
    if (c.isNotEmpty) porCodigo.putIfAbsent(c, () => p.key);
    porNome.putIfAbsent(chaveDeArquivo(p.name), () => p.key);
  }
  String? achar(String raiz) => porCodigo[raiz] ?? porNome[raiz];
  return [
    for (final nome in nomes)
      () {
        final raiz = raizDoArquivo(nome);
        final direto = achar(raiz);
        if (direto != null) return direto;
        final semNumero = raizSemNumero(raiz);
        return semNumero == null ? null : achar(semNumero);
      }(),
  ];
}

/// Resumo do fim: "3 novos, 2 atualizados, 1 com problema".
String resumoDaImportacao({
  required int novos,
  required int atualizados,
  required int comProblema,
}) {
  String n(int k, String um, String varios) => '$k ${k == 1 ? um : varios}';
  return [
    n(novos, 'novo', 'novos'),
    n(atualizados, 'atualizado', 'atualizados'),
    '$comProblema com problema',
  ].join(', ');
}

/// Nome de cada campo de [CatalogImport.fields] na tela "Confira as colunas".
const rotulosDosCampos = <String, String>{
  'name': 'Nome do produto',
  'price': 'Preço',
  'stock': 'Estoque',
  'codigo': 'Código (SKU)',
  'category': 'Categoria',
  'description': 'Descrição',
  'variant': 'Variante (tamanho, cor…)',
  'image': 'Link da foto',
  'key': 'Agrupa as variantes (identificador)',
};

/// Mapa novo quando a pessoa troca o campo de uma coluna: o campo sai da
/// coluna que o tinha (cada campo fica numa coluna só). [campo] `null` =
/// ignorar a coluna.
Map<String, int> trocarCampo(
  Map<String, int> atual,
  int coluna,
  String? campo,
) {
  final novo = Map<String, int>.of(atual)
    ..removeWhere((f, c) => c == coluna || f == campo);
  if (campo != null) novo[campo] = coluna;
  return novo;
}

/// Letra da coluna como no Excel (0 = A, 26 = AA).
String letraDaColuna(int i) {
  var n = i + 1;
  var s = '';
  while (n > 0) {
    final r = (n - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

/// Erro do campo "Código" no cadastro: outro produto (vivo) já usa o mesmo
/// código. Vazio é aceito. [proprioId]: o produto em edição.
String? codigoRepetido(
  String codigo,
  Iterable<Product> produtos,
  String? proprioId,
) {
  final c = chaveDeTexto(codigo);
  if (c.isEmpty) return null;
  for (final p in produtos) {
    if (p.deleted || p.id == proprioId) continue;
    if (chaveDeTexto(p.codigo) == c) return 'Outro produto já usa este código';
  }
  return null;
}
