import 'package:url_launcher/url_launcher.dart';

/// Fora do web não há site único: abre o endereço no navegador.
void abrirNaMesmaAba(String caminho) {
  launchUrl(Uri.base.resolve(caminho));
}
