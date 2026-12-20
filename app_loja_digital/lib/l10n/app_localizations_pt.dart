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

  @override
  String get criarLojaTitulo => 'Criar minha loja';

  @override
  String get criarLojaContaTitulo => 'Primeiro, a sua conta';

  @override
  String get criarLojaContaTexto => 'É com ela que você vai cuidar da loja.';

  @override
  String get criarLojaSeuNome => 'Seu nome';

  @override
  String get criarLojaEmail => 'E-mail';

  @override
  String get criarLojaSenha => 'Senha';

  @override
  String get criarLojaAceite =>
      'Li e aceito os termos de uso e a política de privacidade.';

  @override
  String get criarLojaVerTermos => 'Termos de uso';

  @override
  String get criarLojaVerPrivacidade => 'Política de privacidade';

  @override
  String get criarLojaCriarConta => 'Criar conta';

  @override
  String get criarLojaJaTenhoConta => 'Já tenho conta';

  @override
  String get criarLojaNaoTenhoConta => 'Ainda não tenho conta';

  @override
  String get criarLojaEntrar => 'Entrar';

  @override
  String get criarLojaConfirmeTitulo => 'Confirme o seu e-mail';

  @override
  String criarLojaConfirmeTexto(String email) {
    return 'Mandamos um link para $email. Abra o link e volte aqui.';
  }

  @override
  String get criarLojaJaConfirmei => 'Já confirmei';

  @override
  String get criarLojaReenviar => 'Reenviar o link';

  @override
  String get criarLojaReenviado => 'Mandamos o link de novo.';

  @override
  String get criarLojaAindaNaoConfirmado =>
      'O e-mail ainda não foi confirmado. Abra o link que mandamos.';

  @override
  String get criarLojaOutraConta => 'Usar outra conta';

  @override
  String get criarLojaDadosTitulo => 'Sua loja';

  @override
  String get criarLojaNomeDaLoja => 'Nome da loja';

  @override
  String get criarLojaEndereco => 'Endereço da loja';

  @override
  String criarLojaEnderecoComoFica(String endereco) {
    return 'Sua loja vai ficar em $endereco';
  }

  @override
  String get criarLojaEnderecoInvalido =>
      'Comece com letra e use de 3 a 31 caracteres: letras minúsculas, números e _.';

  @override
  String get criarLojaNomeVazio => 'Dê um nome para a loja.';

  @override
  String criarLojaGratis(int meses) {
    return 'Os primeiros $meses meses são grátis.';
  }

  @override
  String get criarLojaPronta => 'Sua loja está pronta';

  @override
  String criarLojaProntaTexto(String endereco) {
    return 'Ela já está no ar em $endereco.';
  }

  @override
  String get criarLojaAbrir => 'Abrir minha loja';

  @override
  String get criarLojaInforizzMonta => 'Prefiro que a InfoRizz monte';

  @override
  String get criarLojaSemInternet =>
      'Sem conexão. Confira a internet e tente de novo.';

  @override
  String get criarLojaErroGenerico =>
      'Não deu certo agora. Tente de novo em instantes.';

  @override
  String get criarLojaEmailEmUso =>
      'Já existe conta com este e-mail. Toque em \"Já tenho conta\".';

  @override
  String get criarLojaSenhaFraca =>
      'A senha precisa ter pelo menos 6 caracteres.';

  @override
  String get criarLojaEmailInvalido => 'Confira o e-mail.';

  @override
  String get criarLojaLoginInvalido => 'E-mail ou senha não conferem.';

  @override
  String get criarLojaMuitasTentativas =>
      'Muitas tentativas. Espere um pouco e tente de novo.';

  @override
  String get primeirosPassosTitulo => 'Primeiros passos';

  @override
  String get primeirosPassosTexto =>
      'Quatro passos e a sua loja está pronta para vender.';

  @override
  String get primeirosPassosProduto => 'Cadastrar o primeiro produto';

  @override
  String get primeirosPassosAparencia => 'Aparência: cores e logotipo';

  @override
  String get primeirosPassosEntrega => 'Entrega: onde e por quanto';

  @override
  String get primeirosPassosDadosDaLoja =>
      'Dados da loja: quem vende, no rodapé';

  @override
  String get primeirosPassosVerLoja => 'Ver a minha loja';

  @override
  String get primeirosPassosSoDono =>
      'Entre com a conta de quem criou a loja para ver os primeiros passos.';

  @override
  String get criarLojaPreenchaEmailSenha => 'Preencha o e-mail e a senha.';

  @override
  String get criarLojaDigaSeuNome => 'Diga o seu nome.';
}
