import 'dart:async';

import 'package:app_loja_digital/helpers/br_format.dart';
import 'package:app_loja_digital/models/acoes_do_pedido.dart';
import 'package:app_loja_digital/models/pagamento_do_pedido.dart';
import 'package:flutter/material.dart';

// L25: o Pix no painel de pedidos (ficha `LOJA-pix-direto.md`, fatia 7).

/// Cliente, valor, identificador e prazo do Pix esperando conferência.
/// O prazo se refaz a cada minuto, mesmo sem a lista mudar.
class PagamentoNoPainel extends StatefulWidget {
  const PagamentoNoPainel({
    super.key,
    required this.pagamento,
    required this.cliente,
    this.agora = DateTime.now,
  });

  final PagamentoDoPedido pagamento;
  final String cliente;
  final DateTime Function() agora;

  @override
  State<PagamentoNoPainel> createState() => _PagamentoNoPainelState();
}

class _PagamentoNoPainelState extends State<PagamentoNoPainel> {
  Timer? _relogio;

  @override
  void initState() {
    super.initState();
    if (widget.pagamento.venceEm != null) {
      _relogio = Timer.periodic(
        const Duration(minutes: 1),
        (_) => setState(() {}),
      );
    }
  }

  @override
  void dispose() {
    _relogio?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.pagamento;
    final cliente = widget.cliente;
    final prazo =
        p.venceEm == null ? null : textoDoPrazo(p.venceEm!, widget.agora());
    final vencido = prazo == 'prazo vencido';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.orange.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '$textoAguardandoPagamento · ${Br.money(p.valor)}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (cliente.isNotEmpty) Text('Cliente: $cliente'),
          if (p.identificador.isNotEmpty)
            Text('Identificador: ${p.identificador}'),
          if (prazo != null)
            Text(prazo, style: TextStyle(color: vencido ? Colors.red : null)),
          if (p.clienteAvisouEm != null)
            Text(
              'Cliente avisou que pagou em ${diaHora(p.clienteAvisouEm!)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
        ],
      ),
    );
  }
}

/// "Confira no seu banco": só confirma com a caixa marcada.
class ConfirmarPagamentoDialog extends StatefulWidget {
  const ConfirmarPagamentoDialog({
    super.key,
    required this.valor,
    required this.identificador,
    required this.cliente,
  });

  final num valor;
  final String identificador;
  final String cliente;

  static Future<bool> show(
    BuildContext context, {
    required num valor,
    required String identificador,
    required String cliente,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder:
            (_) => ConfirmarPagamentoDialog(
              valor: valor,
              identificador: identificador,
              cliente: cliente,
            ),
      ) ??
      false;

  @override
  State<ConfirmarPagamentoDialog> createState() =>
      _ConfirmarPagamentoDialogState();
}

class _ConfirmarPagamentoDialogState extends State<ConfirmarPagamentoDialog> {
  bool _conferi = false;

  @override
  Widget build(BuildContext context) {
    final partes = <String>[
      Br.money(widget.valor),
      if (widget.identificador.isNotEmpty) widget.identificador,
      if (widget.cliente.isNotEmpty) widget.cliente,
    ];
    return AlertDialog(
      title: const Text('Confirmar pagamento'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Confira no seu banco: ${partes.join(' · ')}'),
          const SizedBox(height: 8),
          CheckboxListTile(
            key: const ValueKey('conferi'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _conferi,
            onChanged: (v) => setState(() => _conferi = v ?? false),
            title: const Text('Conferi que o valor caiu'),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Voltar'),
        ),
        ElevatedButton(
          key: const ValueKey('confirmar-pagamento-ok'),
          onPressed: _conferi ? () => Navigator.of(context).pop(true) : null,
          child: const Text('Confirmar'),
        ),
      ],
    );
  }
}

/// "Cancelar o pedido?": diz que o estoque volta.
Future<bool> confirmarCancelamento(BuildContext context, String numero) async =>
    await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text('Cancelar o pedido nº $numero?'),
            content: const Text(
              'O estoque de todos os itens volta para a unidade. '
              'Isto não devolve dinheiro ao cliente.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Voltar'),
              ),
              TextButton(
                key: const ValueKey('cancelar-pedido-ok'),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text(
                  'Cancelar pedido',
                  style: TextStyle(color: Colors.red),
                ),
              ),
            ],
          ),
    ) ??
    false;
