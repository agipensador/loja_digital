import 'package:app_loja_digital/l10n/app_localizations.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Onde a loja recém-criada abre (`/<slug>#/primeiros_passos`, L8): os três
/// primeiros passos do dono — produto, aparência, entrega e dados da loja.
class PrimeirosPassosScreen extends StatelessWidget {
  const PrimeirosPassosScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final tema = Theme.of(context);
    final usuarios = context.watch<UserManager>();
    final dono = usuarios.masterEnabled;
    // Sessão no aparelho, perfil ainda a caminho: espera em vez de pedir login.
    final carregando =
        !usuarios.isLoggedIn && usuarios.auth.currentUser != null;
    return Scaffold(
      appBar: AppBar(title: Text(t.primeirosPassosTitulo)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                if (carregando)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (!dono) ...[
                  Text(
                    t.primeirosPassosSoDono,
                    style: tema.textTheme.bodyLarge,
                  ),
                  // Outro aparelho, sem sessão: entra por aqui mesmo.
                  if (!usuarios.isLoggedIn) ...[
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed:
                          () => Navigator.of(context).pushNamed('/login'),
                      child: Text(t.criarLojaEntrar),
                    ),
                  ],
                ] else ...[
                  Text(t.primeirosPassosTexto, style: tema.textTheme.bodyLarge),
                  const SizedBox(height: 16),
                  _Passo(
                    numero: 1,
                    texto: t.primeirosPassosProduto,
                    icone: Icons.add_box_outlined,
                    rota: '/edit_product',
                  ),
                  _Passo(
                    numero: 2,
                    texto: t.primeirosPassosAparencia,
                    icone: Icons.palette_outlined,
                    rota: '/appearance',
                  ),
                  _Passo(
                    numero: 3,
                    texto: t.primeirosPassosEntrega,
                    icone: Icons.local_shipping_outlined,
                    rota: '/delivery_zones',
                  ),
                  _Passo(
                    numero: 4,
                    texto: t.primeirosPassosDadosDaLoja,
                    icone: Icons.badge_outlined,
                    rota: '/dados_da_loja',
                  ),
                ],
                const SizedBox(height: 24),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: Text(t.primeirosPassosVerLoja),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Passo extends StatelessWidget {
  const _Passo({
    required this.numero,
    required this.texto,
    required this.icone,
    required this.rota,
  });

  final int numero;
  final String texto;
  final IconData icone;
  final String rota;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(child: Text('$numero')),
        title: Text(texto),
        trailing: Icon(icone),
        onTap: () => Navigator.of(context).pushNamed(rota),
      ),
    );
  }
}
