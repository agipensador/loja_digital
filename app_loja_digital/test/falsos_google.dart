// Falsos do login com Google (L32), usados por mais de um teste.
import 'dart:async';

import 'package:app_loja_digital/models/entrar_com_google.dart';

class AuthGoogleFalsa implements AutenticacaoGoogle {
  AuthGoogleFalsa({
    this.conta = const ContaDoGoogle(
      uid: 'g1',
      nome: 'Gi Rizz',
      email: 'Gi@Gmail.com',
      novaConta: true,
    ),
    this.provedoresDaConta = const [provedorGoogle],
  });

  ContaDoGoogle conta;
  List<String> provedoresDaConta;

  /// Código com que a janela falha (`popup-closed-by-user`...).
  String? falhaAoEntrar;
  String? falhaAoReautenticar;
  bool falhaAoApagar = false;

  /// Segura a janela aberta (testa o toque duplo e o botão travado).
  Completer<void>? segurarJanela;

  bool logada = false;
  final List<String> chamadas = [];

  @override
  bool disponivel = true;

  @override
  Future<ContaDoGoogle> entrar() async {
    chamadas.add('entrar');
    if (segurarJanela != null) await segurarJanela!.future;
    if (falhaAoEntrar != null) throw FalhaDoGoogle(falhaAoEntrar!);
    logada = true;
    return conta;
  }

  @override
  Future<void> reautenticar(String uidEsperado) async {
    chamadas.add('reautenticar');
    if (uidAtual != uidEsperado) throw const FalhaDoGoogle('user-mismatch');
    if (falhaAoReautenticar != null) {
      throw FalhaDoGoogle(falhaAoReautenticar!);
    }
  }

  /// A conta no Auth agora (padrão: a da janela).
  String? uidNoAuth;

  @override
  String? get uidAtual => uidNoAuth ?? conta.uid;

  @override
  Future<void> renovarToken() async => chamadas.add('renovarToken');

  @override
  Future<void> apagarConta(String uid) async {
    chamadas.add('apagarConta:$uid');
    if (falhaAoApagar) throw Exception('requires-recent-login');
  }

  @override
  Future<void> sair() async {
    chamadas.add('sair');
    logada = false;
  }

  @override
  List<String> get provedores => provedoresDaConta;
}

class PerfilFalso implements PerfilDaConta {
  PerfilFalso({Map<String, Map<String, dynamic>>? perfis})
    : perfis = perfis ?? {};

  final Map<String, Map<String, dynamic>> perfis;
  bool semRedeAoLer = false;
  bool semRedeAoGravar = false;
  final List<String> chamadas = [];

  @override
  Object get agora => 'AGORA';

  @override
  Future<Map<String, dynamic>?> ler(String uid) async {
    chamadas.add('ler:$uid');
    if (semRedeAoLer) throw TimeoutException('sem rede');
    return perfis[uid];
  }

  @override
  Future<void> gravar(String uid, Map<String, dynamic> dados) async {
    chamadas.add('gravar:$uid');
    if (semRedeAoGravar) throw TimeoutException('sem rede');
    perfis[uid] = {...?perfis[uid], ...dados};
  }
}
