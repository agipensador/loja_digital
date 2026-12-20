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
    if (multiLoja) return '${b.origin}/$storeId';
    // Site de uma loja só: a loja fica onde o site foi publicado (a raiz ou
    // a pasta do --base-href, ex.: /loja-ju/). A rota fica no # e não entra.
    final pasta = b.path.substring(0, b.path.lastIndexOf('/') + 1);
    return pasta.length <= 1 ? b.origin : '${b.origin}$pasta';
  }
  return 'https://$dominioDoSiteUnico/$storeId';
}
