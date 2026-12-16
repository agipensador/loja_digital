import 'package:app_loja_digital/models/entrar_com_google.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter/foundation.dart';

/// O Google pelo `firebase_auth` (janela do navegador; só no site). L32.
class AutenticacaoGoogleFirebase implements AutenticacaoGoogle {
  AutenticacaoGoogleFirebase({fb.FirebaseAuth? auth})
    : _auth = auth ?? fb.FirebaseAuth.instance;

  final fb.FirebaseAuth _auth;

  /// Sempre pergunta qual conta (quem tem mais de uma escolhe).
  fb.GoogleAuthProvider _provedor() =>
      fb.GoogleAuthProvider()
        ..setCustomParameters({'prompt': 'select_account'});

  @override
  bool get disponivel => kIsWeb;

  @override
  Future<ContaDoGoogle> entrar() async {
    if (!kIsWeb) throw const FalhaDoGoogle('operation-not-allowed');
    try {
      // Primeira coisa depois do toque: o navegador só abre a janela se ela
      // vier logo em seguida ao clique.
      final r = await _auth.signInWithPopup(_provedor());
      final u = r.user;
      if (u == null) throw const FalhaDoGoogle('sem-conta');
      return ContaDoGoogle(
        uid: u.uid,
        nome: u.displayName ?? '',
        email: u.email ?? '',
        novaConta: r.additionalUserInfo?.isNewUser ?? false,
      );
    } on fb.FirebaseAuthException catch (e) {
      throw FalhaDoGoogle(e.code);
    }
  }

  @override
  Future<void> reautenticar(String uidEsperado) async {
    final u = _auth.currentUser;
    if (u == null) throw const FalhaDoGoogle('sem-conta');
    // A exclusão apaga a conta da tela: Auth em outra conta para aqui.
    if (u.uid != uidEsperado) throw const FalhaDoGoogle('user-mismatch');
    try {
      await u.reauthenticateWithPopup(_provedor());
    } on fb.FirebaseAuthException catch (e) {
      throw FalhaDoGoogle(e.code);
    }
  }

  @override
  String? get uidAtual => _auth.currentUser?.uid;

  @override
  Future<void> renovarToken() async {
    await _auth.currentUser?.getIdToken(true);
  }

  @override
  Future<void> apagarConta(String uid) async {
    final u = _auth.currentUser;
    if (u != null && u.uid == uid) await u.delete();
  }

  @override
  Future<void> sair() => _auth.signOut();

  @override
  List<String> get provedores => provedoresDe(_auth.currentUser);
}

/// Os `providerId` de [u] (`google.com`, `password`).
List<String> provedoresDe(fb.User? u) =>
    u == null ? const [] : [for (final p in u.providerData) p.providerId];

/// `users/{uid}` no Firestore.
class PerfilDaContaFirestore implements PerfilDaConta {
  PerfilDaContaFirestore({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  @override
  Object get agora => FieldValue.serverTimestamp();

  @override
  Future<Map<String, dynamic>?> ler(String uid) async {
    // Do servidor: o cache não diz se o perfil existe de verdade.
    final snap = await _db
        .collection('users')
        .doc(uid)
        .get(const GetOptions(source: Source.server));
    return snap.data();
  }

  @override
  Future<void> gravar(String uid, Map<String, dynamic> dados) =>
      _db.collection('users').doc(uid).set(dados, SetOptions(merge: true));
}
