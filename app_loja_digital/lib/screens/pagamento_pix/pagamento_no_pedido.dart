import 'package:app_loja_digital/models/pagamento_do_pedido.dart';
import 'package:flutter/material.dart';

/// O pagamento no cartão do pedido em "Meus pedidos" (L28): aguardando
/// (com o prazo e "Ver como pagar"), prazo vencido ou confirmado. Pedido
/// cancelado ou sem `pagamento` não mostra nada (a linha do tempo já diz).
class PagamentoNoPedido extends StatelessWidget {
  const PagamentoNoPedido({
    super.key,
    required this.pagamento,
    required this.aguardandoPagamento,
    required this.cancelado,
    required this.agora,
    required this.verComoPagar,
  });

  final PagamentoDoPedido? pagamento;

  /// O pedido está no status 4 (aguardando pagamento).
  final bool aguardandoPagamento;
  final bool cancelado;
  final DateTime agora;
  final VoidCallback verComoPagar;

  @override
  Widget build(BuildContext context) {
    final p = pagamento;
    if (p == null || cancelado) return const SizedBox.shrink();

    if (p.confirmado) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Row(
          children: <Widget>[
            Icon(Icons.check_circle, color: Colors.green, size: 18),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                textoPagamentoConfirmado,
                style: TextStyle(
                  color: Colors.green,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (!p.aguardando || !aguardandoPagamento) return const SizedBox.shrink();

    final vencido = p.vencido(agora);
    final cor = vencido ? Colors.red : Colors.orange.shade800;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            textoAguardandoPagamento,
            style: TextStyle(color: cor, fontWeight: FontWeight.w600),
          ),
          if (vencido)
            const Text(textoPrazoVencido, style: TextStyle(color: Colors.red))
          else if (p.venceEm != null)
            Text(textoPagueAteCurto(p.venceEm!)),
          if (p.clienteAvisouEm != null)
            Text(
              textoVoceAvisou(p.clienteAvisouEm!),
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('ver-como-pagar'),
              onPressed: verComoPagar,
              icon: const Icon(Icons.pix, size: 18),
              label: const Text(textoVerComoPagar),
            ),
          ),
        ],
      ),
    );
  }
}
