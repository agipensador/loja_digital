import 'package:app_loja_digital/common/botao_google.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// O toque em "Entrar com Google" no login e no cadastro da loja (L32).
/// A janela abre na hora; o aceite dos Termos aparece só se a conta ainda
/// não tem ([jaAceitou]: a caixa do cadastro já marcada vale como aceite).
/// Deu certo: fecha a tela, como o login por e-mail.
void entrarComGoogleNaTela(BuildContext context, {bool jaAceitou = false}) {
  final navegador = Navigator.of(context);
  final avisos = ScaffoldMessenger.of(context);
  context.read<UserManager>().signInWithGoogle(
    pedirAceite: () async {
      if (jaAceitou) return true;
      if (!context.mounted) return false;
      return pedirAceiteDosTermos(
        context,
        aoVerTermos: () => navegador.pushNamed('/terms'),
        aoVerPrivacidade: () => navegador.pushNamed('/privacy'),
      );
    },
    onFail:
        (frase) => avisos.showSnackBar(
          SnackBar(content: Text(frase), backgroundColor: Colors.red),
        ),
    onSuccess: (_) {
      if (context.mounted) navegador.pop();
    },
  );
}
