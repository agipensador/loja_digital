// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Portuguese (`pt`).
class AppLocalizationsPt extends AppLocalizations {
  AppLocalizationsPt([String locale = 'pt']) : super(locale);

  @override
  String appOffline(String name) {
    return 'OPS! O APP $name ESTÁ FORA DO AR NO MOMENTO. RETORNAMOS EM BREVE.';
  }

  @override
  String get noOrdersWhileOffline =>
      'Enquanto isso, não é possível fazer pedidos.';

  @override
  String get teamLogin => 'Sou da equipe da loja';

  @override
  String get chatTitle => 'Atendimento';

  @override
  String chatGreeting(String store) {
    return 'Olá! Sou o assistente da $store. Como posso ajudar?';
  }

  @override
  String get notificationsTitle => 'Notificações';

  @override
  String get plataformaNome => 'InfoRizz Lojas';

  @override
  String get plataformaChamada =>
      'Sua loja online, com estoque, pedidos e equipe, num endereço só seu.';

  @override
  String get plataformaVerLojaModelo => 'Ver a loja modelo';

  @override
  String get plataformaCriarLoja => 'Criar minha loja';

  @override
  String get lojaNaoEncontradaTitulo => 'Loja não encontrada';

  @override
  String lojaNaoEncontradaTexto(String slug) {
    return 'Não existe loja aberta em /$slug. Confira o endereço ou crie a sua.';
  }

  @override
  String get lojaNaoEncontradaInicio => 'Ir para o início';

  @override
  String get produtoNaoEncontrado => 'Este produto não está mais à venda.';

  @override
  String get erroAoAbrirLoja =>
      'Não foi possível abrir a loja agora. Confira a internet e tente de novo.';

  @override
  String get tentarDeNovo => 'Tentar de novo';
}
