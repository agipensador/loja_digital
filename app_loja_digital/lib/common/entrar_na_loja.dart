import 'package:app_loja_digital/models/cadastro_na_loja.dart';
import 'package:app_loja_digital/models/tenant_manager.dart';
import 'package:app_loja_digital/models/theme_manager.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// O nome da loja aberta como o cliente vê.
String nomeDaLojaAberta(BuildContext context) {
  final nome = context.read<TenantManager>().store?.name.trim() ?? '';
  return nome.isNotEmpty ? nome : context.read<ThemeManager>().storeName;
}

/// Antes de pôr no carrinho ou favoritar (L31): quem não está logado vai ao
/// login; quem está logado mas não entrou nesta loja vê "Entrar na (loja)
/// como (nome)?". `true` quando já pode seguir. Nunca cadastra sem o toque.
Future<bool> garantirClienteDaLoja(BuildContext context) async {
  final userManager = context.read<UserManager>();
  final user = userManager.user;
  if (user == null) {
    Navigator.of(context).pushNamed('/login');
    return false;
  }
  // Leitura que falhou (`null`) também pergunta: entrar de novo só renova.
  if (!precisaPerguntar(userManager.clienteDaLoja)) return true;
  final entrou = await showDialog<bool>(
    context: context,
    builder:
        (_) => DialogoEntrarNaLoja(
          loja: nomeDaLojaAberta(context),
          nome: nomeParaPergunta(user.name, user.email),
          aoEntrar: userManager.entrarNaLoja,
        ),
  );
  return entrou == true;
}

/// A pergunta, com os textos da ficha. [aoEntrar] devolve `null` quando deu
/// certo, ou a frase do problema (que aparece aqui, com a pergunta aberta,
/// para tentar de novo). "Agora não" fecha e deixa navegar.
class DialogoEntrarNaLoja extends StatefulWidget {
  const DialogoEntrarNaLoja({
    super.key,
    required this.loja,
    required this.nome,
    required this.aoEntrar,
  });

  final String loja;
  final String nome;
  final Future<String?> Function() aoEntrar;

  @override
  State<DialogoEntrarNaLoja> createState() => _DialogoEntrarNaLojaState();
}

class _DialogoEntrarNaLojaState extends State<DialogoEntrarNaLoja> {
  bool _entrando = false;
  String? _erro;

  Future<void> _entrar() async {
    setState(() {
      _entrando = true;
      _erro = null;
    });
    final erro = await widget.aoEntrar();
    if (!mounted) return;
    if (erro == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _entrando = false;
      _erro = erro;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(perguntaDeEntrar(widget.loja, widget.nome)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(avisoDeEntrar),
          if (_erro != null) ...[
            const SizedBox(height: 12),
            Text(_erro!, style: const TextStyle(color: Colors.red)),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _entrando ? null : () => Navigator.of(context).pop(false),
          child: const Text(botaoAgoraNao),
        ),
        ElevatedButton(
          onPressed: _entrando ? null : _entrar,
          child:
              _entrando
                  ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                  : const Text(botaoEntrar),
        ),
      ],
    );
  }
}

/// O mesmo convite no Perfil, como cartão (o Perfil é uma aba e abre sem
/// toque nenhum: a pergunta aparece, mas só o "Entrar" cadastra).
class CartaoEntrarNaLoja extends StatefulWidget {
  const CartaoEntrarNaLoja({
    super.key,
    required this.loja,
    required this.nome,
    required this.aoEntrar,
    required this.aoAgoraNao,
  });

  final String loja;
  final String nome;
  final Future<String?> Function() aoEntrar;
  final VoidCallback aoAgoraNao;

  @override
  State<CartaoEntrarNaLoja> createState() => _CartaoEntrarNaLojaState();
}

class _CartaoEntrarNaLojaState extends State<CartaoEntrarNaLoja> {
  bool _entrando = false;
  String? _erro;

  Future<void> _entrar() async {
    setState(() {
      _entrando = true;
      _erro = null;
    });
    final erro = await widget.aoEntrar();
    if (!mounted) return;
    setState(() {
      _entrando = false;
      _erro = erro;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              perguntaDeEntrar(widget.loja, widget.nome),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(avisoDeEntrar),
            if (_erro != null) ...[
              const SizedBox(height: 8),
              Text(_erro!, style: const TextStyle(color: Colors.red)),
            ],
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                TextButton(
                  onPressed: _entrando ? null : widget.aoAgoraNao,
                  child: const Text(botaoAgoraNao),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _entrando ? null : _entrar,
                  child:
                      _entrando
                          ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                          : const Text(botaoEntrar),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
