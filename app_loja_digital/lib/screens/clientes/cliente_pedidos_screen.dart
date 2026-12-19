import 'package:app_loja_digital/models/clientes_da_loja.dart';
import 'package:app_loja_digital/models/order.dart';
import 'package:app_loja_digital/screens/orders/components/order_tile.dart';
import 'package:flutter/material.dart';

/// Os pedidos de um cliente nesta loja (L33, item 4). A regra deixa ver os
/// pedidos a quem tem "Gerenciar pedidos" nas unidades dele. Visão da
/// equipe (`showControls`), como na tela de pedidos: a de cliente mostraria
/// "Aceitar" numa troca de entrega, e a equipe aceitaria pelo cliente.
class ClientePedidosScreen extends StatefulWidget {
  const ClientePedidosScreen({
    super.key,
    required this.cliente,
    required this.carregar,
  });

  final ClienteDaLoja cliente;
  final Future<List<Order>> Function(String uid) carregar;

  @override
  State<ClientePedidosScreen> createState() => _ClientePedidosScreenState();
}

class _ClientePedidosScreenState extends State<ClientePedidosScreen> {
  late Future<List<Order>> _pedidos;

  @override
  void initState() {
    super.initState();
    _pedidos = widget.carregar(widget.cliente.uid);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.cliente.titulo)),
      body: FutureBuilder<List<Order>>(
        future: _pedidos,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            final texto =
                snap.error is SemPermissao
                    ? textoPedidosSemPermissao
                    : textoSemRede;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(texto, textAlign: TextAlign.center),
                    if (snap.error is! SemPermissao)
                      TextButton(
                        onPressed:
                            () => setState(
                              () =>
                                  _pedidos = widget.carregar(
                                    widget.cliente.uid,
                                  ),
                            ),
                        child: const Text('Tentar de novo'),
                      ),
                  ],
                ),
              ),
            );
          }
          final pedidos = snap.data ?? const [];
          if (pedidos.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(textoSemPedidos, textAlign: TextAlign.center),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              for (final p in pedidos) OrderTile(p, showControls: true),
            ],
          );
        },
      ),
    );
  }
}
