import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/screens/start_store/criar_loja_screen.dart'
    show dominioDoSiteUnico;
import 'package:flutter/foundation.dart';

/// Endereço da loja para copiar e mandar a alguém (cliente ou quem vai
/// entrar na equipe).
///
/// No site, é o endereço em que ele está aberto: o domínio
/// `lojas.inforizz.com` só funciona depois do DNS (passo 5 da ficha
/// `_hub/fichas/LOJA-armarinhos-da-ju.md`), e até lá o link copiado não
/// abriria. Fora do site (app), o domínio do site único.
///
/// [base] e [multiLoja] existem para o teste.
String enderecoDaLoja(
  String storeId, {
  Uri? base,
  bool multiLoja = Tenant.multiLoja,
}) {
  final b = base ?? (kIsWeb ? Uri.base : null);
  if (b != null && (b.scheme == 'https' || b.scheme == 'http')) {
    // Site de uma loja só: a loja fica na raiz.
    return multiLoja ? '${b.origin}/$storeId' : b.origin;
  }
  return 'https://$dominioDoSiteUnico/$storeId';
}
