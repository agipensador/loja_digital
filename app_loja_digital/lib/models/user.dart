import 'package:cloud_firestore/cloud_firestore.dart';

class User {
  User({
    required this.name,
    required this.email,
    required this.password,
    required this.confirmPassword,
    required this.id,
  });

  User.fromDocument(DocumentSnapshot<Map<String, dynamic>> document)
    : id = document.id,
      name = (document.data()?['name'] ?? '') as String,
      email = (document.data()?['email'] ?? '') as String,
      password = '',
      confirmPassword = '';

  String id;
  String name;
  String email;
  String password;
  String confirmPassword;

  // L31: a conta não pertence mais a uma loja. Em cada loja a pessoa tem um
  // cadastro (stores/{id}/customers/{uid}), e `users/{uid}.lojas` lista em
  // quais entrou (ver models/cadastro_na_loja.dart).

  bool admin = false;

  /// Versão dos Termos/Política aceita no cadastro (prova de consentimento).
  /// 2026-12 (L31): a Política diz que o login é o mesmo em todas as lojas.
  /// 2026-12-21 (L27): pagamento por Pix direto à loja, sem provedor de
  /// pagamentos nem taxa por pedido. Quem aceitou a anterior não precisa
  /// aceitar de novo (`temAceite` vale para qualquer versão).
  static const String currentTermsVersion = '2026-12-21';

  DocumentReference<Map<String, dynamic>> get firestoreRef =>
      FirebaseFirestore.instance.collection('users').doc(id);

  Future<void> saveData() async {
    await firestoreRef.set(toMap(), SetOptions(merge: true));
  }

  Map<String, dynamic> toMap() {
    return {'name': name, 'email': email.trim().toLowerCase()};
  }

  Future<void> recordTermsAcceptance() async {
    await firestoreRef.set({
      'acceptedTermsVersion': currentTermsVersion,
      'acceptedTermsAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
