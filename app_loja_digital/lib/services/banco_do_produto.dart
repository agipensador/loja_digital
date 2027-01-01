import 'dart:async';

import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/models/mudanca_de_estoque.dart';
import 'package:app_loja_digital/services/image_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';

/// Recebe o documento de agora (`null` = não existe) e devolve os campos a
/// gravar (`null` = nada a gravar). Pode rodar mais de uma vez.
typedef MontarProduto =
    Map<String, dynamic>? Function(Map<String, dynamic>? atual);

/// O que salvar um produto precisa do banco. `Product.save` recebe por
/// parâmetro, para o teste usar um banco falso.
abstract class BancoDoProduto {
  String novoId();

  Future<UploadedImage> subirFoto(String productId, XFile foto);

  Future<void> apagarFoto(String url);

  /// Lê o documento e grava o que [montar] devolver, numa transação (não
  /// roda sem rede, então nada fica na fila para gravar depois). Devolve o
  /// documento como ficou.
  Future<Map<String, dynamic>> gravar(String productId, MontarProduto montar);
}

class BancoDoProdutoFirestore implements BancoDoProduto {
  const BancoDoProdutoFirestore();

  @override
  String novoId() => Tenant.col('products').doc().id;

  @override
  Future<UploadedImage> subirFoto(String productId, XFile foto) =>
      ImageService.upload(
        Tenant.storageFolder('products').child(productId),
        foto,
      );

  @override
  Future<void> apagarFoto(String url) => ImageService.delete(url);

  @override
  Future<Map<String, dynamic>> gravar(
    String productId,
    MontarProduto montar,
  ) async {
    final ref = Tenant.col('products').doc(productId);
    // A recusa volta como valor: erro lançado dentro da transação chega
    // embrulhado de jeito diferente em cada plataforma (L39).
    final resultado = await FirebaseFirestore.instance.runTransaction<Object>((
      tx,
    ) async {
      final snap = await tx.get(ref);
      final atual = snap.data();
      try {
        final campos = montar(atual);
        if (campos == null) return atual ?? <String, dynamic>{};
        final comHora = {...campos, 'updatedAt': FieldValue.serverTimestamp()};
        if (snap.exists) {
          tx.update(ref, comHora);
        } else {
          tx.set(ref, comHora);
        }
        return <String, dynamic>{...?atual, ...campos};
      } on RecusaDoEstoque catch (r) {
        return r;
      }
    });
    if (resultado is RecusaDoEstoque) throw resultado;
    return resultado as Map<String, dynamic>;
  }
}
