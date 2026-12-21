import 'package:app_loja_digital/models/mudanca_de_estoque.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/services/estoque_firestore.dart';
import 'package:flutter/material.dart';

/// Os últimos 30 movimentos de um produto (L39), gravados pelo servidor
/// (L38): motivo, quanto, variante, quem e quando.
class HistoricoDeEstoque extends StatelessWidget {
  const HistoricoDeEstoque({
    super.key,
    required this.produto,
    required this.gravador,
    required this.nomeDe,
  });

  final Product produto;
  final GravadorDeEstoque gravador;
  final String Function(String uid) nomeDe;

  static String _data(DateTime? d) {
    if (d == null) return 'agora';
    final l = d.toLocal();
    String dois(int n) => n.toString().padLeft(2, '0');
    return '${dois(l.day)}/${dois(l.month)} ${dois(l.hour)}:${dois(l.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Histórico · ${produto.name}')),
      body: StreamBuilder<List<MovimentoDeEstoque>>(
        stream: gravador.historico(produto.id ?? ''),
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Não deu para abrir o histórico. Confira a conexão.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final lista = snap.data!;
          if (lista.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Nenhuma mudança registrada ainda. O histórico começa a '
                  'contar quando o estoque muda.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView.separated(
            itemCount: lista.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final m = lista[i];
              final sinal = m.delta > 0 ? '+${m.delta}' : '${m.delta}';
              final variante = m.variante.isEmpty ? 'Único' : m.variante;
              return ListTile(
                dense: true,
                title: Text('${rotuloDoMotivo(m.motivo)} · $sinal'),
                subtitle: Text(
                  '$variante · fica com ${m.depois} · ${nomeDe(m.por)}',
                ),
                trailing: Text(_data(m.em)),
              );
            },
          );
        },
      ),
    );
  }
}
