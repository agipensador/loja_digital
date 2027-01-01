import 'package:app_loja_digital/common/entrar_na_loja.dart';
import 'package:app_loja_digital/helpers/br_format.dart';
import 'package:app_loja_digital/models/staff_member.dart';
import 'package:app_loja_digital/common/location_availability.dart';
import 'package:app_loja_digital/models/cart_manager.dart';
import 'package:app_loja_digital/models/stores_manager.dart';
import 'package:app_loja_digital/models/favorites_manager.dart';
import 'package:app_loja_digital/screens/product/components/product_images_carousel.dart';
import 'package:app_loja_digital/screens/product/components/size_widget.dart';
import 'package:flutter/material.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/models/product_manager.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:provider/provider.dart';

class ProductScreen extends StatelessWidget {
  const ProductScreen(this.product, {super.key});

  final Product product;

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).primaryColor;

    return ChangeNotifierProvider.value(
      value: product,
      child: Scaffold(
        appBar: AppBar(
          title: Text(product.name),
          centerTitle: true,
          actions: <Widget>[
            Consumer2<UserManager, FavoritesManager>(
              builder: (_, userManager, favorites, __) {
                final bool fav =
                    product.id != null && favorites.isFavorite(product.id!);
                return IconButton(
                  icon: Icon(fav ? Icons.favorite : Icons.favorite_border),
                  color: fav ? Colors.redAccent : null,
                  tooltip: 'Favoritar',
                  onPressed: () async {
                    // L31: favoritar pede o cadastro nesta loja.
                    if (!await garantirClienteDaLoja(context)) return;
                    if (product.id != null) favorites.toggle(product.id!);
                  },
                );
              },
            ),
            Consumer<UserManager>(
              builder: (_, userManager, __) {
                if ((userManager.can(Perm.productsEdit) ||
                        userManager.can(Perm.productsDelete)) &&
                    !product.deleted) {
                  return IconButton(
                    icon: const Icon(Icons.edit),
                    onPressed: () {
                      // O da lista: esta tela pode estar com um mais velho.
                      final atual = context
                          .read<ProductManager>()
                          .findProductById(product.id ?? '');
                      Navigator.of(context).pushNamed(
                        '/edit_product',
                        arguments: atual ?? product,
                      );
                    },
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          ],
        ),
        backgroundColor: Colors.white,
        body: ListView(
          children: <Widget>[
            ProductImagesCarousel(product.images),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    product.name,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'A partir de',
                      style: TextStyle(color: Colors.grey[600], fontSize: 13),
                    ),
                  ),
                  Text(
                    Br.money(product.basePrice),
                    style: TextStyle(
                      fontSize: 22.0,
                      fontWeight: FontWeight.bold,
                      color: primaryColor,
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 16, bottom: 8),
                    child: Text(
                      'Descrição',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Text(
                    product.description,
                    style: const TextStyle(fontSize: 16),
                  ),
                  const SizedBox(height: 12),
                  LocationAvailability(product),
                ],
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: product.sizes.map((s) => SizeWidget(size: s)).toList(),
            ),
            const SizedBox(height: 20),
            if (product.hasStock)
              Consumer2<UserManager, Product>(
                builder: (_, userManager, product, __) {
                  return SizedBox(
                    height: 44,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryColor,
                        foregroundColor: Colors.white,
                      ),
                      onPressed:
                          product.selectedSize != null
                              ? () async {
                                // L31: pôr no carrinho pede o cadastro nesta
                                // loja (sem login, vai para o login).
                                if (!await garantirClienteDaLoja(context) ||
                                    !context.mounted) {
                                  return;
                                }
                                final size = product.selectedSize;
                                if (size == null) return;
                                final locationId = context
                                    .read<StoresManager>()
                                    .fulfillingLocationFor(size);
                                // Sem esperar: vai já para o carrinho; se a
                                // gravação falhar, o aviso aparece lá.
                                avisarSeNaoEntrou(
                                  context.read<CartManager>().addToCart(
                                    product,
                                    locationId: locationId,
                                  ),
                                  ScaffoldMessenger.of(context),
                                );
                                Navigator.of(context).pushNamed('/cart');
                              }
                              : null,
                      child: Text(
                        userManager.isLoggedIn
                            ? 'Adicionar ao Carrinho'
                            : 'Entre para Comprar',
                        style: const TextStyle(fontSize: 18),
                      ),
                    ),
                  );
                },
              ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}

const String textoNaoEntrouNoCarrinho =
    'Não deu para pôr no carrinho. Confira a internet e tente de novo.';

/// Mostra [textoNaoEntrouNoCarrinho] quando a gravação devolve `false`. O
/// [messenger] é o do app (pego antes de navegar): o aviso aparece na tela
/// que estiver aberta, inclusive no carrinho.
Future<void> avisarSeNaoEntrou(
  Future<bool> gravacao,
  ScaffoldMessengerState messenger,
) async {
  final entrou = await gravacao.catchError((Object _) => false);
  if (entrou || !messenger.mounted) return;
  messenger.showSnackBar(
    const SnackBar(content: Text(textoNaoEntrouNoCarrinho)),
  );
}
