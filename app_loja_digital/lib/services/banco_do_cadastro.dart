import 'package:app_loja_digital/models/cadastro_na_loja.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// O [BancoDoCadastro] no Firestore: `users/{uid}` e
/// `stores/{loja}/customers/{uid}` (com `cart/` e `favorites/` dentro).
class BancoDoCadastroFirestore implements BancoDoCadastro {
  BancoDoCadastroFirestore({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _perfil(String uid) =>
      _db.collection('users').doc(uid);

  DocumentReference<Map<String, dynamic>> _cadastro(String loja, String uid) =>
      _db.collection('stores').doc(loja).collection('customers').doc(uid);

  @override
  Object get agora => FieldValue.serverTimestamp();

  @override
  Future<Map<String, dynamic>?> lerPerfil(String uid) async {
    // Do servidor: sem rede, falha aqui, antes de qualquer gravação (a
    // gravação na web ficaria esperando a rede voltar).
    final snap = await _perfil(
      uid,
    ).get(const GetOptions(source: Source.server));
    return snap.data();
  }

  @override
  Future<void> marcarLoja(
    String uid,
    String loja, {
    Map<String, dynamic> perfil = const {},
  }) => _perfil(uid).set({
    ...perfil,
    'lojas': FieldValue.arrayUnion([loja]),
  }, SetOptions(merge: true));

  @override
  Future<Map<String, dynamic>?> lerCadastro(String loja, String uid) async =>
      (await _cadastro(loja, uid).get()).data();

  @override
  Future<void> gravarCadastro(
    String loja,
    String uid,
    Map<String, dynamic> dados, {
    required bool novo,
  }) =>
      novo
          ? _cadastro(loja, uid).set(dados)
          : _cadastro(loja, uid).update(dados);

  @override
  Future<void> apagarCadastro(String loja, String uid) async {
    final ref = _cadastro(loja, uid);
    for (final sub in const ['cart', 'favorites']) {
      final snap = await ref.collection(sub).get();
      for (final doc in snap.docs) {
        await doc.reference.delete();
      }
    }
    await ref.delete();
  }
}

/// Carrinho e favoritos da conta [uid] na [loja] (L31): dentro do cadastro,
/// mesmo antes de ele existir (a regra deixa).
CollectionReference<Map<String, dynamic>> colecaoDoCliente(
  String loja,
  String uid,
  String nome, {
  FirebaseFirestore? firestore,
}) => (firestore ?? FirebaseFirestore.instance)
    .collection('stores')
    .doc(loja)
    .collection('customers')
    .doc(uid)
    .collection(nome);
