import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// L27: a tela de cartões saiu (o serviço era falso). Quem chegou a salvar
/// um cartão mascarado em `users/{uid}/cards` tem ele apagado ao entrar.
///
/// Lê a subcoleção e apaga o que houver: com ela vazia é uma leitura só.
/// Sem rede, ou se algo falhar, não trava a entrada e tenta de novo na
/// próxima. A regra de `users/{uid}/{sub}/{doc}` deixa o próprio dono apagar.
Future<int> apagarCartoesAntigos(FirebaseFirestore db, String uid) async {
  try {
    final snap = await db
        .collection('users')
        .doc(uid)
        .collection('cards')
        .limit(50)
        .get();
    for (final d in snap.docs) {
      await d.reference.delete();
    }
    return snap.docs.length;
  } catch (e) {
    debugPrint('Cartões antigos ficam para a próxima entrada: $e');
    return 0;
  }
}
