import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/l10n/app_localizations.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/screens/product/product_screen.dart';
import 'package:flutter/material.dart';

/// Produto aberto pelo endereço (`/<slug>#/produto/<id>`: link colado ou
/// página recarregada), sem o objeto da tela anterior: lê da loja atual.
class ProdutoPeloEndereco extends StatefulWidget {
  const ProdutoPeloEndereco(this.id, {super.key});

  final String id;

  @override
  State<ProdutoPeloEndereco> createState() => _ProdutoPeloEnderecoState();
}

class _ProdutoPeloEnderecoState extends State<ProdutoPeloEndereco> {
  late final Future<Product?> _produto = _ler();

  Future<Product?> _ler() async {
    final doc = await Tenant.col('products').doc(widget.id).get();
    if (!doc.exists) return null;
    final produto = Product.fromDocument(doc);
    // Apagado pela loja: some da vitrine, e o link também não abre.
    return produto.deleted ? null : produto;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Product?>(
      future: _produto,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final produto = snap.data;
        if (produto != null) return ProductScreen(produto);
        return Scaffold(
          appBar: AppBar(),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                snap.hasError
                    ? AppLocalizations.of(context).erroAoAbrirLoja
                    : AppLocalizations.of(context).produtoNaoEncontrado,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        );
      },
    );
  }
}
