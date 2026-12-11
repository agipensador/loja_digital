import 'package:app_loja_digital/core/endereco_loja.dart';
import 'package:web/web.dart' as web;

void abrirNaMesmaAba(String caminho) {
  final atual = Uri.parse(web.window.location.href);
  final alvo = atual.resolve(caminho);
  web.window.location.href = alvo.toString();
  if (precisaRecarregar(atual, alvo)) web.window.location.reload();
}
