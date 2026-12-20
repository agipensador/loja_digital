import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_pt.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('pt'),
  ];

  /// Tela da loja suspensa
  ///
  /// In pt, this message translates to:
  /// **'OPS! O APP {name} ESTÁ FORA DO AR NO MOMENTO. RETORNAMOS EM BREVE.'**
  String appOffline(String name);

  /// No description provided for @noOrdersWhileOffline.
  ///
  /// In pt, this message translates to:
  /// **'Enquanto isso, não é possível fazer pedidos.'**
  String get noOrdersWhileOffline;

  /// No description provided for @teamLogin.
  ///
  /// In pt, this message translates to:
  /// **'Sou da equipe da loja'**
  String get teamLogin;

  /// No description provided for @chatTitle.
  ///
  /// In pt, this message translates to:
  /// **'Atendimento'**
  String get chatTitle;

  /// No description provided for @chatGreeting.
  ///
  /// In pt, this message translates to:
  /// **'Olá! Sou o assistente da {store}. Como posso ajudar?'**
  String chatGreeting(String store);

  /// No description provided for @notificationsTitle.
  ///
  /// In pt, this message translates to:
  /// **'Notificações'**
  String get notificationsTitle;

  /// No description provided for @plataformaNome.
  ///
  /// In pt, this message translates to:
  /// **'InfoRizz Lojas'**
  String get plataformaNome;

  /// No description provided for @plataformaChamada.
  ///
  /// In pt, this message translates to:
  /// **'Sua loja online, com estoque, pedidos e equipe, num endereço só seu.'**
  String get plataformaChamada;

  /// No description provided for @plataformaVerLojaModelo.
  ///
  /// In pt, this message translates to:
  /// **'Ver a loja modelo'**
  String get plataformaVerLojaModelo;

  /// No description provided for @plataformaCriarLoja.
  ///
  /// In pt, this message translates to:
  /// **'Criar minha loja'**
  String get plataformaCriarLoja;

  /// No description provided for @lojaNaoEncontradaTitulo.
  ///
  /// In pt, this message translates to:
  /// **'Loja não encontrada'**
  String get lojaNaoEncontradaTitulo;

  /// No description provided for @lojaNaoEncontradaTexto.
  ///
  /// In pt, this message translates to:
  /// **'Não existe loja aberta em /{slug}. Confira o endereço ou crie a sua.'**
  String lojaNaoEncontradaTexto(String slug);

  /// No description provided for @lojaNaoEncontradaInicio.
  ///
  /// In pt, this message translates to:
  /// **'Ir para o início'**
  String get lojaNaoEncontradaInicio;

  /// No description provided for @produtoNaoEncontrado.
  ///
  /// In pt, this message translates to:
  /// **'Este produto não está mais à venda.'**
  String get produtoNaoEncontrado;

  /// No description provided for @erroAoAbrirLoja.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível abrir a loja agora. Confira a internet e tente de novo.'**
  String get erroAoAbrirLoja;

  /// No description provided for @tentarDeNovo.
  ///
  /// In pt, this message translates to:
  /// **'Tentar de novo'**
  String get tentarDeNovo;

  /// No description provided for @criarLojaTitulo.
  ///
  /// In pt, this message translates to:
  /// **'Criar minha loja'**
  String get criarLojaTitulo;

  /// No description provided for @criarLojaContaTitulo.
  ///
  /// In pt, this message translates to:
  /// **'Primeiro, a sua conta'**
  String get criarLojaContaTitulo;

  /// No description provided for @criarLojaContaTexto.
  ///
  /// In pt, this message translates to:
  /// **'É com ela que você vai cuidar da loja.'**
  String get criarLojaContaTexto;

  /// No description provided for @criarLojaSeuNome.
  ///
  /// In pt, this message translates to:
  /// **'Seu nome'**
  String get criarLojaSeuNome;

  /// No description provided for @criarLojaEmail.
  ///
  /// In pt, this message translates to:
  /// **'E-mail'**
  String get criarLojaEmail;

  /// No description provided for @criarLojaSenha.
  ///
  /// In pt, this message translates to:
  /// **'Senha'**
  String get criarLojaSenha;

  /// No description provided for @criarLojaAceite.
  ///
  /// In pt, this message translates to:
  /// **'Li e aceito os termos de uso e a política de privacidade.'**
  String get criarLojaAceite;

  /// No description provided for @criarLojaVerTermos.
  ///
  /// In pt, this message translates to:
  /// **'Termos de uso'**
  String get criarLojaVerTermos;

  /// No description provided for @criarLojaVerPrivacidade.
  ///
  /// In pt, this message translates to:
  /// **'Política de privacidade'**
  String get criarLojaVerPrivacidade;

  /// No description provided for @criarLojaCriarConta.
  ///
  /// In pt, this message translates to:
  /// **'Criar conta'**
  String get criarLojaCriarConta;

  /// No description provided for @criarLojaJaTenhoConta.
  ///
  /// In pt, this message translates to:
  /// **'Já tenho conta'**
  String get criarLojaJaTenhoConta;

  /// No description provided for @criarLojaNaoTenhoConta.
  ///
  /// In pt, this message translates to:
  /// **'Ainda não tenho conta'**
  String get criarLojaNaoTenhoConta;

  /// No description provided for @criarLojaEntrar.
  ///
  /// In pt, this message translates to:
  /// **'Entrar'**
  String get criarLojaEntrar;

  /// No description provided for @criarLojaConfirmeTitulo.
  ///
  /// In pt, this message translates to:
  /// **'Confirme o seu e-mail'**
  String get criarLojaConfirmeTitulo;

  /// No description provided for @criarLojaConfirmeTexto.
  ///
  /// In pt, this message translates to:
  /// **'Mandamos um link para {email}. Abra o link e volte aqui.'**
  String criarLojaConfirmeTexto(String email);

  /// No description provided for @criarLojaJaConfirmei.
  ///
  /// In pt, this message translates to:
  /// **'Já confirmei'**
  String get criarLojaJaConfirmei;

  /// No description provided for @criarLojaReenviar.
  ///
  /// In pt, this message translates to:
  /// **'Reenviar o link'**
  String get criarLojaReenviar;

  /// No description provided for @criarLojaReenviado.
  ///
  /// In pt, this message translates to:
  /// **'Mandamos o link de novo.'**
  String get criarLojaReenviado;

  /// No description provided for @criarLojaAindaNaoConfirmado.
  ///
  /// In pt, this message translates to:
  /// **'O e-mail ainda não foi confirmado. Abra o link que mandamos.'**
  String get criarLojaAindaNaoConfirmado;

  /// No description provided for @criarLojaOutraConta.
  ///
  /// In pt, this message translates to:
  /// **'Usar outra conta'**
  String get criarLojaOutraConta;

  /// No description provided for @criarLojaDadosTitulo.
  ///
  /// In pt, this message translates to:
  /// **'Sua loja'**
  String get criarLojaDadosTitulo;

  /// No description provided for @criarLojaNomeDaLoja.
  ///
  /// In pt, this message translates to:
  /// **'Nome da loja'**
  String get criarLojaNomeDaLoja;

  /// No description provided for @criarLojaEndereco.
  ///
  /// In pt, this message translates to:
  /// **'Endereço da loja'**
  String get criarLojaEndereco;

  /// No description provided for @criarLojaEnderecoComoFica.
  ///
  /// In pt, this message translates to:
  /// **'Sua loja vai ficar em {endereco}'**
  String criarLojaEnderecoComoFica(String endereco);

  /// No description provided for @criarLojaEnderecoInvalido.
  ///
  /// In pt, this message translates to:
  /// **'Comece com letra e use de 3 a 31 caracteres: letras minúsculas, números e _.'**
  String get criarLojaEnderecoInvalido;

  /// No description provided for @criarLojaNomeVazio.
  ///
  /// In pt, this message translates to:
  /// **'Dê um nome para a loja.'**
  String get criarLojaNomeVazio;

  /// No description provided for @criarLojaGratis.
  ///
  /// In pt, this message translates to:
  /// **'Os primeiros {meses} meses são grátis.'**
  String criarLojaGratis(int meses);

  /// No description provided for @criarLojaPronta.
  ///
  /// In pt, this message translates to:
  /// **'Sua loja está pronta'**
  String get criarLojaPronta;

  /// No description provided for @criarLojaProntaTexto.
  ///
  /// In pt, this message translates to:
  /// **'Ela já está no ar em {endereco}.'**
  String criarLojaProntaTexto(String endereco);

  /// No description provided for @criarLojaAbrir.
  ///
  /// In pt, this message translates to:
  /// **'Abrir minha loja'**
  String get criarLojaAbrir;

  /// No description provided for @criarLojaInforizzMonta.
  ///
  /// In pt, this message translates to:
  /// **'Prefiro que a InfoRizz monte'**
  String get criarLojaInforizzMonta;

  /// No description provided for @criarLojaSemInternet.
  ///
  /// In pt, this message translates to:
  /// **'Sem conexão. Confira a internet e tente de novo.'**
  String get criarLojaSemInternet;

  /// No description provided for @criarLojaErroGenerico.
  ///
  /// In pt, this message translates to:
  /// **'Não deu certo agora. Tente de novo em instantes.'**
  String get criarLojaErroGenerico;

  /// No description provided for @criarLojaEmailEmUso.
  ///
  /// In pt, this message translates to:
  /// **'Já existe conta com este e-mail. Toque em \"Já tenho conta\".'**
  String get criarLojaEmailEmUso;

  /// No description provided for @criarLojaSenhaFraca.
  ///
  /// In pt, this message translates to:
  /// **'A senha precisa ter pelo menos 6 caracteres.'**
  String get criarLojaSenhaFraca;

  /// No description provided for @criarLojaEmailInvalido.
  ///
  /// In pt, this message translates to:
  /// **'Confira o e-mail.'**
  String get criarLojaEmailInvalido;

  /// No description provided for @criarLojaLoginInvalido.
  ///
  /// In pt, this message translates to:
  /// **'E-mail ou senha não conferem.'**
  String get criarLojaLoginInvalido;

  /// No description provided for @criarLojaMuitasTentativas.
  ///
  /// In pt, this message translates to:
  /// **'Muitas tentativas. Espere um pouco e tente de novo.'**
  String get criarLojaMuitasTentativas;

  /// No description provided for @primeirosPassosTitulo.
  ///
  /// In pt, this message translates to:
  /// **'Primeiros passos'**
  String get primeirosPassosTitulo;

  /// No description provided for @primeirosPassosTexto.
  ///
  /// In pt, this message translates to:
  /// **'Quatro passos e a sua loja está pronta para vender.'**
  String get primeirosPassosTexto;

  /// No description provided for @primeirosPassosProduto.
  ///
  /// In pt, this message translates to:
  /// **'Cadastrar o primeiro produto'**
  String get primeirosPassosProduto;

  /// No description provided for @primeirosPassosAparencia.
  ///
  /// In pt, this message translates to:
  /// **'Aparência: cores e logotipo'**
  String get primeirosPassosAparencia;

  /// No description provided for @primeirosPassosEntrega.
  ///
  /// In pt, this message translates to:
  /// **'Entrega: onde e por quanto'**
  String get primeirosPassosEntrega;

  /// No description provided for @primeirosPassosDadosDaLoja.
  ///
  /// In pt, this message translates to:
  /// **'Dados da loja: quem vende, no rodapé'**
  String get primeirosPassosDadosDaLoja;

  /// No description provided for @primeirosPassosVerLoja.
  ///
  /// In pt, this message translates to:
  /// **'Ver a minha loja'**
  String get primeirosPassosVerLoja;

  /// No description provided for @primeirosPassosSoDono.
  ///
  /// In pt, this message translates to:
  /// **'Entre com a conta de quem criou a loja para ver os primeiros passos.'**
  String get primeirosPassosSoDono;

  /// No description provided for @criarLojaPreenchaEmailSenha.
  ///
  /// In pt, this message translates to:
  /// **'Preencha o e-mail e a senha.'**
  String get criarLojaPreenchaEmailSenha;

  /// No description provided for @criarLojaDigaSeuNome.
  ///
  /// In pt, this message translates to:
  /// **'Diga o seu nome.'**
  String get criarLojaDigaSeuNome;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'pt'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'pt':
      return AppLocalizationsPt();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
