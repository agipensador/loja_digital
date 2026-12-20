import 'package:app_loja_digital/models/vendedor.dart';
import 'package:flutter/material.dart';

/// Rodapé da página inicial (L41): quem vende. Sem os dados (ou com o
/// documento inválido), não aparece.
class RodapeDaLoja extends StatelessWidget {
  const RodapeDaLoja(this.vendedor, {super.key});

  final Vendedor? vendedor;

  @override
  Widget build(BuildContext context) {
    final v = vendedor;
    if (v == null || !v.completo) return const SizedBox.shrink();
    final estilo = Theme.of(context).textTheme.bodySmall;
    final linhas = <String>[
      v.nome.trim(),
      v.documentoFormatado,
      v.enderecoEmLinha,
      v.contatoFormatado,
    ].where((l) => l.trim().isNotEmpty);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 32, 16, 24),
      child: Column(
        children: <Widget>[
          const Divider(),
          const SizedBox(height: 8),
          for (final l in linhas)
            Text(l, textAlign: TextAlign.center, style: estilo),
        ],
      ),
    );
  }
}
