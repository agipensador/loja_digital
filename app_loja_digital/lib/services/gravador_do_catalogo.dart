import 'dart:typed_data';

import 'package:app_loja_digital/models/importacao_do_catalogo.dart';
import 'package:app_loja_digital/models/mudanca_de_estoque.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/models/product_manager.dart';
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

  /// Guarda as marcas das fotos que subiram num produto que já existia (só
  /// depois de subirem).
  Future<void> marcarFotos(Product produto, List<String> marcas);
}

class DestinoFirestore implements DestinoDoCatalogo {
  DestinoFirestore(this.produtos);

  final ProductManager produtos;

  @override
  Future<void> criar(Product produto) =>
      produto.criarDeUmaVez(motivo: MotivoDeEstoque.importacao);

  @override
  Future<void> atualizar(Product produto) =>
      produto.save(motivo: MotivoDeEstoque.importacao);

  @override
  void mostrar(Product produto) => produtos.update(produto);

  @override
  Future<void> marcarFotos(Product produto, List<String> marcas) => produto
      .firestoreRef
      .update({'fotosImportadas': FieldValue.arrayUnion(marcas)});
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

  Future<ResultadoDaGravacao> gravar(
    List<ItemDaImportacao> itens, {
    void Function(int feitos)? progresso,
    bool Function()? parar,
  }) async {
    final resultado = ResultadoDaGravacao();
    var feitos = 0;
    for (final item in itens) {
      if (parar?.call() ?? false) break;
      final produto = aplicarImportado(
        item.importado,
        unidade,
        base: item.existente,
      );
      final marcas = <String>[];
      final fotos = [
        for (final f in item.importado.photos)
          FotoParaGravar(f.bytes, f.mimeType, 'foto_da_linha_${f.line}'),
        ...?fotosPorProduto[item.importado.key],
      ];
      for (final f in fotos) {
        final bytes = f.bytes;
        final marca = marcaDaFoto(bytes);
        if (produto.fotosImportadas.contains(marca) || marcas.contains(marca)) {
          continue;
        }
        marcas.add(marca);
        produto.newImages.add(
          XFile.fromData(bytes, mimeType: f.tipo, name: f.nome),
        );
      }
      try {
        if (item.existente == null) {
          // As marcas vão no mesmo write que cria o produto.
          produto.fotosImportadas.addAll(marcas);
          await destino.criar(produto);
          resultado.novos++;
        } else {
          await destino.atualizar(produto);
          resultado.atualizados++;
        }
        destino.mostrar(produto);
        if (item.existente != null && marcas.isNotEmpty) {
          try {
            await destino.marcarFotos(produto, marcas);
            produto.fotosImportadas.addAll(marcas);
          } catch (_) {
            // Sem a marca, importar de novo pode repetir a foto; o produto
            // em si gravou.
          }
        }
      } catch (e) {
        // Não mostra: na lista fica a versão de antes. Se a atualização caiu
        // depois de gravar os campos (na foto), o banco já tem os novos até
        // "Tentar os que faltaram" completar.
        resultado.falhas.add(FalhaDaGravacao(item, motivoDoErro(e)));
      }
      feitos++;
      progresso?.call(feitos);
    }
    return resultado;
  }
}
