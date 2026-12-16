import 'package:app_loja_digital/common/botao_google.dart';
import 'package:app_loja_digital/common/entrar_com_google_na_tela.dart';
import 'package:app_loja_digital/helpers/validators.dart';
import 'package:flutter/material.dart';
import 'package:app_loja_digital/models/user.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:provider/provider.dart';

class SignupScreen extends StatefulWidget {
  SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final GlobalKey<FormState> formKey = GlobalKey<FormState>();

  final User user = User(
    name: '',
    email: '',
    password: '',
    confirmPassword: '',
    id: '',
  );

  bool _acceptedTerms = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Criar conta'), centerTitle: true),
      body: Center(
        child: Card(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          child: Form(
            key: formKey,
            child: Consumer<UserManager>(
              builder: (_, userManager, __) {
                return ListView(
                  padding: const EdgeInsets.all(16),
                  shrinkWrap: true,
                  children: <Widget>[
                    TextFormField(
                      decoration: const InputDecoration(
                        hintText: 'Nome Completo',
                      ),
                      enabled: !userManager.loading,
                      validator: (String? name) {
                        if (name == null || name.isEmpty) {
                          return 'Campo obrigatório';
                        } else if (name.trim().split(' ').length <= 1) {
                          return 'Preencha seu Nome Completo';
                        }
                        return null;
                      },
                      onSaved: (name) => user.name = name ?? '',
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      decoration: const InputDecoration(hintText: 'E-mail'),
                      keyboardType: TextInputType.emailAddress,
                      enabled: !userManager.loading,
                      validator: (String? email) {
                        if (email == null || email.isEmpty) {
                          return 'Campo obrigatório';
                        } else if (!emailValid(email)) {
                          return 'Email inválido';
                        }
                        return null;
                      },
                      onSaved: (email) => user.email = email ?? '',
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      decoration: const InputDecoration(hintText: 'Senha'),
                      obscureText: true,
                      enabled: !userManager.loading,
                      validator: (String? pass) {
                        if (pass == null || pass.isEmpty) {
                          return 'Campo obrigatório';
                        } else if (pass.length < 6) {
                          return 'Senha muito curta (o mínimo 6)';
                        }
                        return null;
                      },
                      onSaved: (pass) => user.password = pass ?? '',
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      decoration: const InputDecoration(
                        hintText: 'Repita a Senha',
                      ),
                      obscureText: true,
                      enabled: !userManager.loading,
                      validator: (String? pass) {
                        if (pass == null || pass.isEmpty) {
                          return 'Campo obrigatório';
                        } else if (pass.length < 6) {
                          return 'Senha muito curta (o mínimo 6)';
                        }
                        return null;
                      },
                      onSaved: (pass) => user.confirmPassword = pass ?? '',
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      value: _acceptedTerms,
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      onChanged:
                          userManager.loading
                              ? null
                              : (value) => setState(
                                () => _acceptedTerms = value ?? false,
                              ),
                      title: Wrap(
                        children: <Widget>[
                          const Text('Li e aceito os '),
                          GestureDetector(
                            onTap:
                                () => Navigator.of(context).pushNamed('/terms'),
                            child: Text(
                              'Termos de Uso',
                              style: TextStyle(
                                color: Theme.of(context).primaryColor,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                          const Text(' e a '),
                          GestureDetector(
                            onTap:
                                () =>
                                    Navigator.of(context).pushNamed('/privacy'),
                            child: Text(
                              'Política de Privacidade',
                              style: TextStyle(
                                color: Theme.of(context).primaryColor,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 44,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Theme.of(context).primaryColor,
                          disabledBackgroundColor: Theme.of(
                            context,
                          ).primaryColor.withAlpha(100),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onPressed:
                            userManager.loading || !_acceptedTerms
                                ? null
                                : () {
                                  if (formKey.currentState!.validate()) {
                                    formKey.currentState!.save();

                                    if (user.password != user.confirmPassword) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Senhas não coincidem!',
                                          ),
                                          backgroundColor: Colors.red,
                                        ),
                                      );
                                      return;
                                    }

                                    userManager.signUp(
                                      user: user,
                                      onSuccess: () {
                                        Navigator.of(context).pop();
                                      },
                                      onFail: (e) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Falha ao cadastrar: $e',
                                            ),
                                            backgroundColor: Colors.red,
                                          ),
                                        );
                                      },
                                    );
                                  }
                                },
                        child:
                            userManager.loading
                                ? const CircularProgressIndicator(
                                  valueColor: AlwaysStoppedAnimation(
                                    Colors.white,
                                  ),
                                )
                                : const Text(
                                  'Criar conta',
                                  style: TextStyle(fontSize: 18),
                                ),
                      ),
                    ),
                    // L32: só no site. A caixa já marcada vale como aceite.
                    if (userManager.googleDisponivel) ...[
                      const SizedBox(height: 16),
                      BotaoEntrarComGoogle(
                        visivel: true,
                        ocupado: userManager.loading,
                        aoTocar:
                            () => entrarComGoogleNaTela(
                              context,
                              jaAceitou: _acceptedTerms,
                            ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
