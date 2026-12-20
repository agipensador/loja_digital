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

  @override
  String get criarLojaTitulo => 'Create my store';

  @override
  String get criarLojaContaTitulo => 'First, your account';

  @override
  String get criarLojaContaTexto => 'You will use it to run your store.';

  @override
  String get criarLojaSeuNome => 'Your name';

  @override
  String get criarLojaEmail => 'Email';

  @override
  String get criarLojaSenha => 'Password';

  @override
  String get criarLojaAceite =>
      'I have read and accept the terms of use and the privacy policy.';

  @override
  String get criarLojaVerTermos => 'Terms of use';

  @override
  String get criarLojaVerPrivacidade => 'Privacy policy';

  @override
  String get criarLojaCriarConta => 'Create account';

  @override
  String get criarLojaJaTenhoConta => 'I already have an account';

  @override
  String get criarLojaNaoTenhoConta => 'I do not have an account yet';

  @override
  String get criarLojaEntrar => 'Sign in';

  @override
  String get criarLojaConfirmeTitulo => 'Confirm your email';

  @override
  String criarLojaConfirmeTexto(String email) {
    return 'We sent a link to $email. Open it and come back here.';
  }

  @override
  String get criarLojaJaConfirmei => 'I have confirmed';

  @override
  String get criarLojaReenviar => 'Send the link again';

  @override
  String get criarLojaReenviado => 'We sent the link again.';

  @override
  String get criarLojaAindaNaoConfirmado =>
      'Your email is not confirmed yet. Open the link we sent.';

  @override
  String get criarLojaOutraConta => 'Use another account';

  @override
  String get criarLojaDadosTitulo => 'Your store';

  @override
  String get criarLojaNomeDaLoja => 'Store name';

  @override
  String get criarLojaEndereco => 'Store address';

  @override
  String criarLojaEnderecoComoFica(String endereco) {
    return 'Your store will be at $endereco';
  }

  @override
  String get criarLojaEnderecoInvalido =>
      'Start with a letter and use 3 to 31 characters: lowercase letters, numbers and _.';

  @override
  String get criarLojaNomeVazio => 'Give your store a name.';

  @override
  String criarLojaGratis(int meses) {
    return 'The first $meses months are free.';
  }

  @override
  String get criarLojaPronta => 'Your store is ready';

  @override
  String criarLojaProntaTexto(String endereco) {
    return 'It is already live at $endereco.';
  }

  @override
  String get criarLojaAbrir => 'Open my store';

  @override
  String get criarLojaInforizzMonta => 'I would rather have InfoRizz set it up';

  @override
  String get criarLojaSemInternet =>
      'No connection. Check your internet and try again.';

  @override
  String get criarLojaErroGenerico =>
      'Something went wrong. Try again in a moment.';

  @override
  String get criarLojaEmailEmUso =>
      'There is already an account with this email. Tap \"I already have an account\".';

  @override
  String get criarLojaSenhaFraca =>
      'The password must have at least 6 characters.';

  @override
  String get criarLojaEmailInvalido => 'Check the email.';

  @override
  String get criarLojaLoginInvalido => 'Email or password is incorrect.';

  @override
  String get criarLojaMuitasTentativas =>
      'Too many attempts. Wait a moment and try again.';

  @override
  String get primeirosPassosTitulo => 'First steps';

  @override
  String get primeirosPassosTexto =>
      'Four steps and your store is ready to sell.';

  @override
  String get primeirosPassosProduto => 'Add your first product';

  @override
  String get primeirosPassosAparencia => 'Look: colors and logo';

  @override
  String get primeirosPassosEntrega => 'Delivery: where and how much';

  @override
  String get primeirosPassosDadosDaLoja =>
      'Store details: who sells, in the footer';

  @override
  String get primeirosPassosVerLoja => 'See my store';

  @override
  String get primeirosPassosSoDono =>
      'Sign in with the account that created the store to see the first steps.';

  @override
  String get criarLojaPreenchaEmailSenha =>
      'Fill in the email and the password.';

  @override
  String get criarLojaDigaSeuNome => 'Tell us your name.';
}
