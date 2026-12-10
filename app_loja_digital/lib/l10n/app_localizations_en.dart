// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String appOffline(String name) {
    return 'OOPS! THE $name APP IS OFFLINE RIGHT NOW. WE\'LL BE BACK SOON.';
  }

  @override
  String get noOrdersWhileOffline => 'Orders are unavailable in the meantime.';

  @override
  String get teamLogin => 'I\'m on the store team';

  @override
  String get chatTitle => 'Support';

  @override
  String chatGreeting(String store) {
    return 'Hi! I\'m the $store assistant. How can I help?';
  }

  @override
  String get notificationsTitle => 'Notifications';

  @override
  String get plataformaNome => 'InfoRizz Stores';

  @override
  String get plataformaChamada =>
      'Your online store, with stock, orders and team, at an address of your own.';

  @override
  String get plataformaVerLojaModelo => 'See the sample store';

  @override
  String get plataformaCriarLoja => 'Create my store';

  @override
  String get lojaNaoEncontradaTitulo => 'Store not found';

  @override
  String lojaNaoEncontradaTexto(String slug) {
    return 'There is no open store at /$slug. Check the address or create yours.';
  }

  @override
  String get lojaNaoEncontradaInicio => 'Go to the start page';

  @override
  String get produtoNaoEncontrado => 'This product is no longer for sale.';

  @override
  String get erroAoAbrirLoja =>
      'Could not open the store now. Check the internet and try again.';

  @override
  String get tentarDeNovo => 'Try again';
}
