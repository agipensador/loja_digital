import 'package:app_loja_digital/models/cadastro_na_loja.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;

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

/// Os passos da exclusão da conta no Firestore e no Auth (revisão da L31).
/// A ordem e as travas ficam em `excluirConta` (models/cadastro_na_loja.dart).
class PassosDaExclusaoFirestore implements PassosDaExclusao {
  PassosDaExclusaoFirestore({
    required this.conta,
    required this.staffRef,
    FirebaseFirestore? firestore,
    this.prazo = const Duration(seconds: 15),
  }) : _db = firestore ?? FirebaseFirestore.instance;

  final fb.User conta;

  /// `stores/{loja}/staff/{uid}` da loja aberta, se a pessoa é funcionária.
  final DocumentReference<Map<String, dynamic>>? staffRef;
  final FirebaseFirestore _db;

  /// Sem rede, a gravação na web fica esperando: o prazo vira falha.
  final Duration prazo;

  DocumentReference<Map<String, dynamic>> get _perfil =>
      _db.collection('users').doc(conta.uid);

  @override
  Future<bool> donoDeAlgumaLoja() async {
    // Do servidor: sem rede falha (e a exclusão não acontece). A regra de
    // stores/{id} deixa ler (vitrine pública), então a consulta passa.
    final snap = await _db
        .collection('stores')
        .where('masters', arrayContains: conta.uid)
        .limit(1)
        .get(const GetOptions(source: Source.server))
        .timeout(prazo);
    return snap.docs.isNotEmpty;
  }

  @override
  Future<Object?> lerLojas() async =>
      (await _perfil.get().timeout(prazo)).data()?['lojas'];

  @override
  Future<void> apagarCadastro(String loja) => BancoDoCadastroFirestore(
    firestore: _db,
  ).apagarCadastro(loja, conta.uid).timeout(prazo);

  @override
  Future<void> sairDaEquipe() async {
    await staffRef?.delete().timeout(prazo);
  }

  @override
  Future<void> apagarPerfil() async {
    // `cart` e `favorites` em users/ são do modelo antigo (antes da L31).
    for (final sub in const ['cart', 'addresses', 'cards', 'favorites']) {
      final snap = await _perfil.collection(sub).get().timeout(prazo);
      for (final doc in snap.docs) {
        await doc.reference.delete().timeout(prazo);
      }
    }
    await _perfil.delete().timeout(prazo);
  }

  @override
  Future<void> apagarConta() => conta.delete().timeout(prazo);
}
