import 'package:app_loja_digital/models/product_manager.dart';
import 'package:app_loja_digital/models/staff_member.dart';
import 'package:app_loja_digital/models/stores_manager.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:app_loja_digital/screens/giro/giro_do_estoque_screen.dart';
import 'package:app_loja_digital/services/giro_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Liga "Giro do estoque" ao Firestore, ao catálogo e à permissão, que é
/// observada: se o dono a tirar com a tela aberta, ela mostra o aviso.
class RotaDoGiro extends StatefulWidget {
  const RotaDoGiro({super.key});

  @override
  State<RotaDoGiro> createState() => _RotaDoGiroState();
}

class _RotaDoGiroState extends State<RotaDoGiro> {
  final _fonte = GiroFirestore();

  @override
  Widget build(BuildContext context) {
    final catalogo = context.read<ProductManager>();
    return GiroDoEstoqueScreen(
      fonte: _fonte,
      podeVer: context.watch<UserManager>().can(Perm.stock),
      variasUnidades: context.watch<StoresManager>().isMultiLocation,
      // O valor de hoje tem de ser o do banco: outro aparelho pode ter
      // vendido depois que esta loja abriu.
      lerProdutos: () async {
        await catalogo.refresh();
        return catalogo.allProducts;
      },
    );
  }
}
