import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/models/staff_member.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:app_loja_digital/screens/clientes/cliente_pedidos_screen.dart';
import 'package:app_loja_digital/screens/clientes/clientes_screen.dart';
import 'package:app_loja_digital/screens/start_store/criar_loja_screen.dart'
    show dominioDoSiteUnico;
import 'package:app_loja_digital/services/clientes_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Liga a tela "Clientes" ao Firestore e à permissão, que é observada: se o
/// dono tirar "Ver clientes" com a tela aberta, ela mostra o aviso.
class RotaDeClientes extends StatefulWidget {
  const RotaDeClientes({super.key});

  @override
  State<RotaDeClientes> createState() => _RotaDeClientesState();
}

class _RotaDeClientesState extends State<RotaDeClientes> {
  final _fonte = ClientesFirestore();

  @override
  Widget build(BuildContext context) {
    final podeVer = context.watch<UserManager>().can(Perm.customers);
    return ClientesScreen(
      fonte: _fonte,
      enderecoDaLoja: 'https://$dominioDoSiteUnico/${Tenant.storeId}',
      podeVer: podeVer,
      aoAbrirCliente:
          (c) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder:
                  (_) => ClientePedidosScreen(
                    cliente: c,
                    carregar:
                        (uid) => pedidosDoCliente(
                          uid,
                          unidades:
                              context.read<UserManager>().restrictedLocationIds,
                        ),
                  ),
            ),
          ),
    );
  }
}
