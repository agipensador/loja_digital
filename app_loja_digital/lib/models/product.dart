import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:image_picker/image_picker.dart';

import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/services/image_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:app_loja_digital/models/item_size.dart';
import 'package:app_loja_digital/models/juntar_tamanhos.dart';
import 'package:app_loja_digital/models/mudanca_de_estoque.dart';
import 'package:app_loja_digital/services/banco_do_produto.dart';
import 'package:flutter/material.dart';

/// Outra pessoa excluiu o produto durante a edição.
const produtoExcluido = RecusaDoEstoque(
  'Este produto foi excluído por outra pessoa. Nada foi salvo.',
);

/// Por que [Product.save] não terminou, com a frase para a tela.
class FalhaAoSalvar implements Exception {
  const FalhaAoSalvar(this.causa, {this.naFoto = false});
  final Object causa;
  final bool naFoto;

  static const _semRede = {
    'unavailable',
    'deadline-exceeded',
    'retry-limit-exceeded',
    'network-request-failed',
  };

  String get mensagem {
    final c = causa;
    if (c is RecusaDoEstoque) return c.mensagem;
    final codigo = c is FirebaseException ? c.code : '';
    if (codigo == 'permission-denied' || codigo == 'unauthorized') {
      return 'Você não tem permissão para salvar este produto.';
    }
    if (codigo == 'quota-exceeded') {
      return 'O espaço de fotos da loja acabou. O produto não foi salvo.';
    }
    if (naFoto) {
      return 'A foto não subiu e o produto não foi salvo. O que você '
          'preencheu continua aqui: confira a internet e toque em Salvar '
          'de novo.';
    }
    if (c is TimeoutException) {
      return 'O servidor não respondeu. O que você preencheu continua aqui: '
          'toque em Salvar de novo. Se já tiver gravado, não repete.';
    }
    if (_semRede.contains(codigo)) {
      return 'Sem conexão. O produto não foi salvo, e o que você preencheu '
          'continua aqui. Tente de novo.';
    }
    return 'Não deu para salvar agora. O que você preencheu continua aqui; '
        'tente de novo.';
  }

  @override
  String toString() => 'FalhaAoSalvar($causa)';
}

/// O que foi mandado ao banco numa tentativa de salvar.
class _Envio {
  _Envio({required this.dados, required Map<ItemSize, ItemSize> tamanhos})
    : tamanhos = Map.identity()..addAll(tamanhos);

  final Map<String, dynamic> dados;

  /// Tamanho da tela → como ele estava quando foi mandado.
  final Map<ItemSize, ItemSize> tamanhos;

  /// O que avisar se foi este que entrou.
  List<String> avisos = [];

  String get id => (dados['mudanca'] as Map)['id'] as String;

  List<Map<String, dynamic>> exportar() => [
    for (final s in tamanhos.values) s.toMap(),
  ];

  bool igualA(_Envio outro) {
    String texto(_Envio e) =>
        jsonEncode({...e.dados, 'mudanca': null, 'sizes': e.exportar()});
    return texto(this) == texto(outro);
  }
}

class Product extends ChangeNotifier {
  Product({
    this.id,
    this.name = '',
    this.description = '',
    this.category = 'Outros',
    List<String>? images,
    List<String>? thumbs,
    List<ItemSize>? sizes,
    this.deleted = false,
    this.lowStockThreshold = 5,
    this.supplierId,
    this.weightGrams = 0,
    this.heightCm = 0,
    this.widthCm = 0,
    this.lengthCm = 0,
    this.codigo = '',
    List<String>? fotosImportadas,
  }) {
    this.fotosImportadas = fotosImportadas ?? [];
    this.images = images ?? [];
    this.thumbs = thumbs ?? [];
    this.sizes = sizes ?? [];
  }

  Product.fromDocument(DocumentSnapshot<Map<String, dynamic>> document) {
    id = document.id;
    _lerDados(document.data()!);
  }

  void _lerDados(Map<String, dynamic> data) {
    name = (data['name'] ?? '') as String;
    description = (data['description'] ?? '') as String;
    category = (data['category'] ?? 'Outros') as String;
    deleted = (data['deleted'] ?? false) as bool;
    lowStockThreshold = (data['lowStockThreshold'] ?? 5) as int;
    supplierId = data['supplierId'] as String?;
    weightGrams = ((data['weightGrams'] ?? 0) as num).toInt();
    heightCm = ((data['heightCm'] ?? 0) as num).toInt();
    widthCm = ((data['widthCm'] ?? 0) as num).toInt();
    lengthCm = ((data['lengthCm'] ?? 0) as num).toInt();
    codigo = (data['codigo'] ?? '') as String;
    fotosImportadas = List<String>.from(
      data['fotosImportadas'] as List<dynamic>? ?? [],
    );
    images = List<String>.from(data['images'] as List<dynamic>? ?? []);
    thumbs = List<String>.from(data['thumbs'] as List<dynamic>? ?? []);
    updatedAt = data['updatedAt'] as Timestamp?;
    sizes = _tamanhosDe(data);
  }

  static List<ItemSize> _tamanhosDe(Map<String, dynamic> data) => [
    for (final s in data['sizes'] as List<dynamic>? ?? const <dynamic>[])
      ItemSize.fromMap(Map<String, dynamic>.from(s as Map)),
  ];

  DocumentReference<Map<String, dynamic>> get firestoreRef =>
      Tenant.col('products').doc(id);

  String? id;
  late String name;
  late String description;
  late String category;
  late List<String> images;

  /// Código do produto (SKU, referência): é por ele que a importação acha o
  /// produto de novo. Vazio = sem código (vale nome e categoria).
  String codigo = '';

  /// Marca de cada foto que já veio de uma importação, para importar de novo
  /// não repetir a mesma foto (ver models/importacao_do_catalogo.dart).
  late List<String> fotosImportadas;

  /// Miniaturas (mesma ordem de [images]) para listas e grades.
  late List<String> thumbs;

  /// Última alteração — base da sincronização incremental do catálogo.
  Timestamp? updatedAt;

  /// Miniatura da foto [i] (cai na foto grande se não houver).
  String? thumbAt(int i) {
    if (i >= images.length) return null;
    return i < thumbs.length && thumbs[i].isNotEmpty ? thumbs[i] : images[i];
  }

  String? get coverThumb => thumbAt(0);
  late List<ItemSize> sizes;
  bool deleted = false;

  /// Alerta o admin quando o estoque total fica <= este valor.
  int lowStockThreshold = 5;

  /// Fornecedor de reposição (pedido pelo WhatsApp).
  String? supplierId;

  /// Peso e medidas da embalagem — usados na cotação dos Correios (Melhor
  /// Envio). 0 = não informado (usa o padrão da loja).
  int weightGrams = 0;
  int heightCm = 0;
  int widthCm = 0;
  int lengthCm = 0;

  bool get hasShippingInfo =>
      weightGrams > 0 && heightCm > 0 && widthCm > 0 && lengthCm > 0;

  /// Imagens em edição: String (URL salva ou link externo) ou XFile (nova).
  List<dynamic> newImages = [];

  bool _loading = false;
  bool get loading => _loading;
  set loading(bool value) {
    _loading = value;
    notifyListeners();
  }

  ItemSize? _selectedSize;
  ItemSize? get selectedSize => _selectedSize;
  set selectedSize(ItemSize? value) {
    _selectedSize = value;
    notifyListeners();
  }

  int get totalStock {
    int stock = 0;
    for (final size in sizes) {
      stock += size.stock;
    }
    return stock;
  }

  bool get hasStock => totalStock > 0;

  bool get isOutOfStock => totalStock <= 0;

  /// Estoque baixo: ainda tem itens, mas <= limite de alerta.
  bool get isLowStock => totalStock > 0 && totalStock <= lowStockThreshold;

  int stockAt(String locationId) =>
      sizes.fold(0, (total, s) => total + s.stockAt(locationId));

  bool hasStockAt(String locationId) => stockAt(locationId) > 0;

  bool isLowStockAt(String locationId) {
    final s = stockAt(locationId);
    return s > 0 && s <= lowStockThreshold;
  }

  /// Precisa repor na unidade: baixo OU esgotado (vale para alertas e
  /// pedido ao fornecedor).
  bool needsRestockAt(String locationId) =>
      stockAt(locationId) <= lowStockThreshold;

  /// Unidades físicas que têm ao menos uma variante em estoque.
  Set<String> get locationsWithStock => {
    for (final size in sizes)
      for (final e in size.stockByLocation.entries)
        if (e.value > 0) e.key,
  };

  /// Atualiza somente os estoques/variantes no Firestore (sem tocar imagens).
  Future<void> updateStock() async {
    await firestoreRef.update({
      'sizes': exportSizeList(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Define o limite de alerta de estoque baixo.
  Future<void> setLowStockThreshold(int value) async {
    lowStockThreshold = value < 0 ? 0 : value;
    await firestoreRef.update({
      'lowStockThreshold': lowStockThreshold,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    notifyListeners();
  }

  /// Menor preço entre os tamanhos com estoque (ou o menor preço se nenhum tiver).
  num get basePrice {
    num lowest = double.infinity;
    for (final size in sizes) {
      if (size.price < lowest && size.hasStock) lowest = size.price;
    }
    if (lowest == double.infinity) {
      for (final size in sizes) {
        if (size.price < lowest) lowest = size.price;
      }
    }
    return lowest == double.infinity ? 0 : lowest;
  }

  ItemSize? findSize(String name) {
    try {
      return sizes.firstWhere((s) => s.name == name);
    } catch (e) {
      return null;
    }
  }

  List<Map<String, dynamic>> exportSizeList() {
    return sizes.map((size) => size.toMap()).toList();
  }

  /// Campos gravados pelo [save] (sem as fotos e a hora).
  /// `mudanca` diz ao servidor por que o estoque mudou (L38/L39): produto
  /// novo é entrada, editar é correção, e a importação diz `importacao`.
  Map<String, dynamic> _dados(MotivoDeEstoque motivo) => {
    'mudanca': novaMudanca(motivo),
    'name': name,
    'description': description,
    'category': category,
    'lowStockThreshold': lowStockThreshold,
    'supplierId': supplierId,
    'weightGrams': weightGrams,
    'heightCm': heightCm,
    'widthCm': widthCm,
    'lengthCm': lengthCm,
    'codigo': codigo.trim(),
    'fotosImportadas': fotosImportadas,
    'sizes': exportSizeList(),
    'deleted': deleted,
  };

  // ---- Salvar (L48 e L49) ----

  /// Como cada tamanho de [sizes] estava quando a edição abriu, e a lista
  /// inteira (para saber o que foi tirado). Preenchidos pelo [clone].
  Map<ItemSize, ItemSize> _origemDoTamanho = Map.identity();
  List<ItemSize> _tamanhosDeOrigem = [];

  /// Os campos como estavam quando a edição abriu: só o que mudou é gravado,
  /// para não desfazer o que outra pessoa gravou no meio.
  Map<String, dynamic>? _dadosDeOrigem;

  /// Id reservado para o produto novo. Tentar de novo usa o mesmo: não
  /// repete o produto.
  String? _idReservado;

  /// Fotos que já subiram numa tentativa que não terminou.
  final Map<XFile, UploadedImage> _fotosProntas = Map.identity();

  /// Tudo que foi mandado e ainda não teve "gravou" como resposta, e a
  /// gravação que passou do tempo.
  final List<_Envio> _envios = [];
  Future<Map<String, dynamic>>? _semResposta;

  /// Estoques que ficaram diferentes do digitado na última vez que salvou.
  List<String> avisosDeEstoque = [];

  /// No documento: ids das últimas edições do cadastro. É por ele que uma
  /// tentativa repetida descobre que a de antes entrou. Não serve olhar
  /// `mudanca`: uma venda no meio troca o id dela.
  static const String campoEdicoes = 'edicoes';
  static const int edicoesGuardadas = 10;

  static const Duration limiteDaGravacao = Duration(seconds: 20);
  static const Duration limiteDaFoto = Duration(seconds: 90);

  /// Salva o produto, novo ou editado. As fotos sobem antes, e o documento é
  /// gravado de uma vez, numa transação que junta a edição com o que está no
  /// banco. Falhou: lança [FalhaAoSalvar] e dá para chamar de novo.
  Future<void> save({
    MotivoDeEstoque? motivo,
    BancoDoProduto banco = const BancoDoProdutoFirestore(),
  }) async {
    loading = true;
    try {
      await _salvar(
        motivo ??
            (id == null ? MotivoDeEstoque.entrada : MotivoDeEstoque.correcao),
        banco,
      );
    } on FalhaAoSalvar {
      rethrow;
    } catch (e) {
      throw FalhaAoSalvar(e);
    } finally {
      loading = false;
    }
  }

  Future<void> _salvar(MotivoDeEstoque motivo, BancoDoProduto banco) async {
    final alvo = id ?? (_idReservado ??= banco.novoId());
    final fotosDeAntes = [...images, ...thumbs];

    final (fotos, miniaturas) = await _subirFotos(alvo, banco);
    final dados = {..._dados(motivo), 'images': fotos, 'thumbs': miniaturas};
    final envio = _Envio(
      dados: dados,
      tamanhos: {for (final s in sizes) s: s.clone()},
    );

    await _esperarASemResposta();
    _envios.add(envio);
    final gravacao = banco.gravar(alvo, (atual) => _montar(atual, envio));
    final Map<String, dynamic> feito;
    try {
      feito = await gravacao.timeout(limiteDaGravacao);
    } on TimeoutException {
      _semResposta = gravacao..ignore();
      rethrow;
    }

    id = alvo;
    _lerDados(feito);
    _envios.clear();
    _guardarOrigem();

    // Só depois de gravar: apaga do Storage o que saiu do produto.
    final sobras = <String>{
      ...fotosDeAntes,
      for (final f in _fotosProntas.values) ...[f.url, f.thumbUrl],
    }..removeAll([...images, ...thumbs]);
    _fotosProntas.clear();
    for (final url in sobras) {
      try {
        await banco.apagarFoto(url).timeout(limiteDaGravacao);
      } catch (e) {
        debugPrint('Foto antiga não saiu do Storage: $e');
      }
    }
  }

  /// A gravação que estourou o tempo ainda pode entrar. Espera ela terminar
  /// antes de mandar outra; se entrou, o [_montar] reconhece.
  Future<void> _esperarASemResposta() async {
    final pendente = _semResposta;
    if (pendente == null) return;
    try {
      await pendente.timeout(limiteDaGravacao);
    } on TimeoutException {
      rethrow;
    } catch (_) {
      // Não gravou, ou disse que não: o documento é que responde.
    }
    _semResposta = null;
  }

  void _usarComoOrigem(_Envio envio) {
    _origemDoTamanho = Map.identity()..addAll(envio.tamanhos);
    _tamanhosDeOrigem = envio.tamanhos.values.toList();
    _dadosDeOrigem = envio.dados;
  }

  Map<String, dynamic>? _montar(Map<String, dynamic>? atual, _Envio envio) {
    avisosDeEstoque = envio.avisos = [];
    if (atual == null) {
      if (id != null) throw produtoExcluido;
      return {
        ...envio.dados,
        'sizes': envio.exportar(),
        campoEdicoes: [envio.id],
      };
    }
    if (atual['deleted'] == true) throw produtoExcluido;

    // Alguma tentativa nossa já entrou, mesmo tendo dito que falhou? Então a
    // diferença é contra o que ela mandou, e não contra o começo da edição.
    final edicoes = List<String>.from(
      atual[campoEdicoes] as List<dynamic>? ?? const <dynamic>[],
    );
    final entrou =
        _envios.where((e) => edicoes.contains(e.id)).toList()..sort(
          (a, b) => edicoes.indexOf(a.id).compareTo(edicoes.indexOf(b.id)),
        );
    if (entrou.isNotEmpty) {
      if (entrou.last.igualA(envio)) {
        avisosDeEstoque = entrou.last.avisos;
        return null;
      }
      _usarComoOrigem(entrou.last);
    }

    final juntos = juntarTamanhos(
      editados: [
        for (final e in envio.tamanhos.entries)
          TamanhoEditado(e.value, _origemDoTamanho[e.key]),
      ],
      origens: _tamanhosDeOrigem,
      doBanco: _tamanhosDe(atual),
    );
    avisosDeEstoque = envio.avisos = juntos.avisos;
    final origem = _dadosDeOrigem;
    return {
      for (final c in envio.dados.entries)
        if (origem == null || jsonEncode(origem[c.key]) != jsonEncode(c.value))
          c.key: c.value,
      'mudanca': envio.dados['mudanca'],
      campoEdicoes: [
        ...edicoes.skip(max(0, edicoes.length - edicoesGuardadas + 1)),
        envio.id,
      ],
      'sizes': [for (final s in juntos.tamanhos) s.toMap()],
    };
  }

  /// Fotos novas são comprimidas no aparelho (versão grande + miniatura);
  /// URLs mantidas ou links externos (ex.: Shopee) seguem como estão.
  Future<(List<String>, List<String>)> _subirFotos(
    String productId,
    BancoDoProduto banco,
  ) async {
    final List<String> updatedImages = [];
    final List<String> updatedThumbs = [];
    for (final newImage in newImages) {
      if (newImage is String) {
        final old = images.indexOf(newImage);
        updatedImages.add(newImage);
        updatedThumbs.add(old >= 0 ? (thumbAt(old) ?? newImage) : newImage);
      } else if (newImage is XFile) {
        final UploadedImage uploaded;
        try {
          uploaded =
              _fotosProntas[newImage] ??= await banco
                  .subirFoto(productId, newImage)
                  .timeout(limiteDaFoto);
        } catch (e) {
          throw FalhaAoSalvar(e, naFoto: true);
        }
        updatedImages.add(uploaded.url);
        updatedThumbs.add(uploaded.thumbUrl);
      }
    }
    return (updatedImages, updatedThumbs);
  }

  void _guardarOrigem() {
    _origemDoTamanho =
        Map.identity()..addAll({for (final s in sizes) s: s.clone()});
    _tamanhosDeOrigem = _origemDoTamanho.values.toList();
    _dadosDeOrigem = {
      ..._dados(MotivoDeEstoque.correcao),
      'images': List.of(images),
      'thumbs': List.of(thumbs),
    };
  }

  Future<void> delete() async {
    // Soft-delete: mantém o histórico de pedidos íntegro.
    await firestoreRef.update({
      'deleted': true,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    deleted = true;
  }

  /// Cópia para editar: lembra como o produto estava (ver [save]).
  Product clone() {
    return Product(
      id: id,
      name: name,
      description: description,
      category: category,
      images: List.from(images),
      thumbs: List.from(thumbs),
      sizes: sizes.map((size) => size.clone()).toList(),
      deleted: deleted,
      lowStockThreshold: lowStockThreshold,
      supplierId: supplierId,
      weightGrams: weightGrams,
      heightCm: heightCm,
      widthCm: widthCm,
      lengthCm: lengthCm,
      codigo: codigo,
      fotosImportadas: List.from(fotosImportadas),
    ).._guardarOrigem();
  }

  @override
  String toString() {
    return 'Product{id: $id, name: $name, category: $category, '
        'deleted: $deleted, sizes: $sizes}';
  }
}
