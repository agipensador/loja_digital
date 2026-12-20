import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Os três passos para pôr alguém na equipe, com o endereço da loja para
/// copiar (L43). A regra não muda: a pessoa precisa ter entrado na loja com
/// o e-mail confirmado (ver `TenantManager.addMemberByEmail`).
class ComoPorNaEquipe extends StatelessWidget {
  const ComoPorNaEquipe({super.key, required this.endereco});

  final String endereco;

  static const passo1 = '1. Mande o endereço da loja para a pessoa:';
  static const passo2 =
      '2. Ela abre, entra (com o Google é mais rápido) e toca em "Entrar".';
  static const passo3 =
      '3. Digite aqui o e-mail com que ela entrou e escolha '
      'o papel.';

  @override
  Widget build(BuildContext context) {
    const estilo = TextStyle(fontSize: 12, color: Colors.black54);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Text(passo1, style: estilo),
        Row(
          children: <Widget>[
            Expanded(
              child: SelectableText(
                endereco,
                style: const TextStyle(fontSize: 12),
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copiar endereço'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: endereco));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Endereço copiado.')),
                );
              },
            ),
          ],
        ),
        const Text(passo2, style: estilo),
        const Text(passo3, style: estilo),
      ],
    );
  }
}
