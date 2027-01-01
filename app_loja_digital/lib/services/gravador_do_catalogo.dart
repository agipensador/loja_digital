import 'dart:async';
import 'dart:typed_data';

import 'package:app_loja_digital/models/importacao_do_catalogo.dart';
import 'package:app_loja_digital/models/mudanca_de_estoque.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/models/product_manager.dart';
import 'package:app_loja_digital/services/catalog_import.dart'
    show ImportedProduct;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';

/// Onde a importação grava. No app é o Firestore ([DestinoFirestore]); nos
/// testes, um falso.
abstract class DestinoDoCatalogo {
  /// Produto novo: sobe as fotos e cria o documento de uma vez, já com
  /// elas e com as marcas. Só preenche o id se gravou: caiu no meio, não
  /// fica produto pela metade, e tentar de novo cria (sem duplicar).
  Future<void> criar(Product produto);

  /// Produto que já existe: grava os campos e sobe as fotos novas.
  Future<void> atualizar(Product produto);

  /// Põe o produto gravado na lista da tela.
  void mostrar(Product produto);
}

class DestinoFirestore implements DestinoDoCatalogo {
  DestinoFirestore(this.produtos);

  final ProductManager produtos;

  @override
  Future<void> criar(Product produto) =>
      produto.save(motivo: MotivoDeEstoque.importacao);

  @override
  Future<void> atualizar(Product produto) async {
    try {
      await produto.save(motivo: MotivoDeEstoque.importacao);
    } on FalhaAoSalvar catch (e) {
      // Outra pessoa apagou o produto ou a variante: a lista do app está
      // velha, e "Tentar os que faltaram" planeja em cima dela.
      if (e.causa is RecusaDoEstoque) await produtos.reler(produto.id!);
      rethrow;
    }
  }

  @override
  void mostrar(Product produto) => produtos.update(produto);
}

/// Produto que não gravou, com o motivo em português.
class FalhaDaGravacao {
  const FalhaDaGravacao(this.item, this.motivo);

  final ItemDaImportacao item;
  final String motivo;
}

class ResultadoDaGravacao {
  ResultadoDaGravacao();

  int novos = 0;
  int atualizados = 0;
  final List<FalhaDaGravacao> falhas = [];
}

/// Uma foto a mais para um produto: de dentro do Excel ou de "Juntar fotos".
class FotoParaGravar {
  const FotoParaGravar(this.bytes, this.tipo, this.nome);

  final Uint8List bytes;
  final String tipo;
  final String nome;
}

/// Frase para quem importa, a partir do erro do Firebase.
String motivoDoErro(Object erro) {
  if (erro is FalhaAoSalvar) {
    final causa = erro.causa;
    if (causa is RecusaDoEstoque) return causa.mensagem;
    if (causa is TimeoutException) return 'o servidor não respondeu';
    return motivoDoErro(causa);
  }
  if (erro is FirebaseException) {
    switch (erro.code) {
      case 'permission-denied':
      case 'unauthorized':
        return 'sem permissão para gravar';
      case 'unavailable':
      case 'deadline-exceeded':
      case 'retry-limit-exceeded':
        return 'sem conexão';
      case 'quota-exceeded':
        return 'o espaço de fotos da loja acabou';
    }
  }
  return 'não gravou (tente de novo)';
}

/// Grava os itens da prévia um a um. Erro num produto não para os outros
/// (regra 6).
class GravadorDoCatalogo {
  GravadorDoCatalogo(
    this.destino, {
    required this.unidade,
    this.fotosPorProduto = const {},
  });

  final DestinoDoCatalogo destino;

  /// Para onde vai o estoque da planilha.
  final String unidade;

  /// `key` do produto da planilha → fotos de "Juntar fotos".
  final Map<String, List<FotoParaGravar>> fotosPorProduto;

  /// O que não gravou. "Tentar os que faltaram" usa o mesmo objeto: se a
  /// tentativa de antes entrou sem avisar, não repete o produto, e a foto
  /// que já subiu não sobe de novo (L49).
  final Map<ImportedProduct, _Montado> _faltaram = Map.identity();

  Future<ResultadoDaGravacao> gravar(
    List<ItemDaImportacao> itens, {
    void Function(int feitos)? progresso,
    bool Function()? parar,
  }) async {
    final resultado = ResultadoDaGravacao();
    var feitos = 0;
    for (final item in itens) {
      if (parar?.call() ?? false) break;
      final deAntes = _faltaram.remove(item.importado);
      final montado =
          deAntes != null && identical(deAntes.existente, item.existente)
              ? deAntes
              : _montar(item);
      final produto = montado.produto;
      try {
        if (item.existente == null) {
          await destino.criar(produto);
          resultado.novos++;
        } else {
          await destino.atualizar(produto);
          resultado.atualizados++;
        }
        destino.mostrar(produto);
      } catch (e) {
        // Não mostra: na lista fica a versão de antes. As fotos sobem antes
        // de o documento ser gravado: não fica produto pela metade.
        _faltaram[item.importado] = montado;
        resultado.falhas.add(FalhaDaGravacao(item, motivoDoErro(e)));
      }
      feitos++;
      progresso?.call(feitos);
    }
    return resultado;
  }

  _Montado _montar(ItemDaImportacao item) {
    final produto = aplicarImportado(
      item.importado,
      unidade,
      base: item.existente,
    );
    final fotos = [
      for (final f in item.importado.photos)
        FotoParaGravar(f.bytes, f.mimeType, 'foto_da_linha_${f.line}'),
      ...?fotosPorProduto[item.importado.key],
    ];
    for (final f in fotos) {
      final bytes = f.bytes;
      final marca = marcaDaFoto(bytes);
      if (produto.fotosImportadas.contains(marca)) continue;
      // A marca vai na mesma gravação que a foto: uma nunca fica sem a outra.
      produto.fotosImportadas.add(marca);
      produto.newImages.add(
        XFile.fromData(bytes, mimeType: f.tipo, name: f.nome),
      );
    }
    return _Montado(item.existente, produto);
  }
}

/// Um produto pronto para gravar.
class _Montado {
  const _Montado(this.existente, this.produto);

  final Product? existente;
  final Product produto;
}
