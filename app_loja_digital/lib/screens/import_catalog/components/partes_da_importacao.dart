import 'package:app_loja_digital/models/importacao_do_catalogo.dart';
import 'package:app_loja_digital/services/catalog_import.dart';
import 'package:app_loja_digital/services/gravador_do_catalogo.dart';
import 'package:flutter/material.dart';

/// "Confira as colunas": cada coluna com o exemplo e o palpite, trocável.
class ConfiraAsColunas extends StatelessWidget {
  const ConfiraAsColunas({
    super.key,
    required this.resultado,
    required this.onTrocar,
  });

  final CatalogImportResult resultado;

  /// Recebe o mapa novo (campo → coluna) para ler a planilha de novo.
  final ValueChanged<Map<String, int>> onTrocar;

  @override
  Widget build(BuildContext context) {
    final mapa = resultado.mapping;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'Confira as colunas',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            if (resultado.headerLine != null)
              Text(
                'O cabeçalho está na linha ${resultado.headerLine}. '
                'Troque o que estiver errado.',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            const SizedBox(height: 8),
            for (final c in resultado.columns)
              Padding(
                key: ValueKey('coluna_${c.column}'),
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            c.header.isEmpty
                                ? 'Coluna ${letraDaColuna(c.column)}'
                                : '${letraDaColuna(c.column)} · ${c.header}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'ex.: ${resultado.exemplos[c.column] ?? '(vazia)'}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<String?>(
                      value: c.field,
                      hint: const Text('Ignorar'),
                      items: <DropdownMenuItem<String?>>[
                        const DropdownMenuItem(child: Text('Ignorar')),
                        for (final e in rotulosDosCampos.entries)
                          DropdownMenuItem(value: e.key, child: Text(e.value)),
                      ],
                      onChanged: (campo) {
                        if (campo == c.field) return;
                        onTrocar(trocarCampo(mapa, c.column, campo));
                      },
                    ),
                    SizedBox(
                      width: 20,
                      child:
                          c.confianca == Confianca.provavel
                              ? const Tooltip(
                                message: 'Palpite pelo conteúdo: confira',
                                child: Icon(
                                  Icons.help_outline,
                                  size: 16,
                                  color: Colors.orange,
                                ),
                              )
                              : null,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "Juntar fotos": quantas ligaram e as que sobraram, para ligar à mão.
class FotosSoltas extends StatelessWidget {
  const FotosSoltas({
    super.key,
    required this.fotos,
    required this.ligacoes,
    required this.produtos,
    required this.onLigar,
    required this.onTirar,
  });

  final List<FotoSolta> fotos;

  /// Para cada foto, a `key` do produto (ou `null`).
  final List<String?> ligacoes;
  final List<ImportedProduct> produtos;
  final void Function(int foto, String? produto) onLigar;
  final ValueChanged<int> onTirar;

  @override
  Widget build(BuildContext context) {
    String? ligacao(int i) => i < ligacoes.length ? ligacoes[i] : null;
    final ligadas = ligacoes.whereType<String>().length;
    final soltas = [
      for (var i = 0; i < fotos.length; i++)
        if (ligacao(i) == null) i,
    ];
    final nomes = {for (final p in produtos) p.key: p.name};
    // As soltas primeiro; as ligadas também aparecem, para trocar ou tirar
    // uma que o nome do arquivo ligou errado.
    final ordem = [
      ...soltas,
      for (var i = 0; i < fotos.length; i++)
        if (ligacao(i) != null) i,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          ligadas == 1
              ? '1 foto ligada pelo nome do arquivo'
              : '$ligadas fotos ligadas pelo nome do arquivo',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        if (soltas.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              soltas.length == 1
                  ? '1 foto não achou produto. Escolha de qual é:'
                  : '${soltas.length} fotos não acharam produto. Escolha de '
                      'qual é cada uma:',
              style: const TextStyle(color: Colors.orange),
            ),
          ),
        for (final i in ordem)
          Row(
            key: ValueKey('foto_$i'),
            children: <Widget>[
              SizedBox(
                width: 48,
                height: 48,
                child: Image.memory(
                  fotos[i].bytes,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  fotos[i].nome,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ligacao(i) == null ? Colors.orange : null,
                  ),
                ),
              ),
              DropdownButton<String>(
                value: nomes.containsKey(ligacao(i)) ? ligacao(i) : null,
                hint: const Text('Produto'),
                items: [
                  for (final e in nomes.entries)
                    DropdownMenuItem(
                      value: e.key,
                      child: SizedBox(
                        width: 160,
                        child: Text(e.value, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                ],
                onChanged: (k) => onLigar(i, k),
              ),
              IconButton(
                tooltip: 'Tirar esta foto',
                icon: const Icon(Icons.close),
                onPressed: () => onTirar(i),
              ),
            ],
          ),
      ],
    );
  }
}

/// A prévia: nada foi gravado ainda.
class PreviaDaImportacao extends StatelessWidget {
  const PreviaDaImportacao({
    super.key,
    required this.plano,
    this.problemasDeLinha = const [],
  });

  final PlanoDaImportacao plano;

  /// Linhas que o leitor já recusou (sem nome, sem preço…).
  final List<RowProblem> problemasDeLinha;

  @override
  Widget build(BuildContext context) {
    final novos = plano.novos;
    final atualiza = plano.atualizados;
    final problemas = plano.problemas;
    final comProblema = problemas.length + problemasDeLinha.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'Prévia (nada foi gravado ainda)',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            Text(
              resumoDaImportacao(
                novos: novos.length,
                atualizados: atualiza.length,
                comProblema: comProblema,
              ),
            ),
            if (novos.isNotEmpty)
              _Grupo(
                titulo: 'Novos (${novos.length})',
                cor: Colors.green,
                linhas: [for (final i in novos) i.importado.name],
              ),
            if (atualiza.isNotEmpty)
              _Grupo(
                titulo: 'Atualiza (${atualiza.length})',
                cor: Colors.blue,
                linhas: [for (final i in atualiza) i.importado.name],
              ),
            if (comProblema > 0)
              _Grupo(
                titulo: 'Com problema ($comProblema)',
                cor: Colors.red,
                linhas: [
                  for (final i in problemas) '${i.importado.name}: ${i.motivo}',
                  for (final p in problemasDeLinha) '$p',
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Grupo extends StatelessWidget {
  const _Grupo({required this.titulo, required this.cor, required this.linhas});

  final String titulo;
  final Color cor;
  final List<String> linhas;

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(titulo, style: TextStyle(color: cor)),
      children: <Widget>[
        for (final l in linhas.take(200))
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('• $l', style: const TextStyle(fontSize: 13)),
            ),
          ),
        if (linhas.length > 200)
          Text(
            'e mais ${linhas.length - 200}',
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
      ],
    );
  }
}

/// O fim: "X novos, Y atualizados, Z com problema" e "Tentar os que faltaram".
class FimDaImportacao extends StatelessWidget {
  const FimDaImportacao({
    super.key,
    required this.resultado,
    required this.foraDaGravacao,
    required this.onTentarDeNovo,
    required this.onConcluir,
  });

  final ResultadoDaGravacao resultado;

  /// Os que nem foram para a gravação (problemas da prévia e de linha).
  final List<String> foraDaGravacao;
  final VoidCallback? onTentarDeNovo;
  final VoidCallback onConcluir;

  @override
  Widget build(BuildContext context) {
    final falhas = resultado.falhas;
    final comProblema = falhas.length + foraDaGravacao.length;
    return Card(
      color: comProblema == 0 ? Colors.green[50] : Colors.orange[50],
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'Importação concluída',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            Text(
              resumoDaImportacao(
                novos: resultado.novos,
                atualizados: resultado.atualizados,
                comProblema: comProblema,
              ),
            ),
            for (final f in falhas.take(20))
              Text(
                '• ${f.item.importado.name}: ${f.motivo}',
                style: const TextStyle(fontSize: 13, color: Colors.red),
              ),
            for (final l in foraDaGravacao.take(20))
              Text(
                '• $l',
                style: const TextStyle(fontSize: 13, color: Colors.black54),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: <Widget>[
                if (falhas.isNotEmpty)
                  ElevatedButton.icon(
                    icon: const Icon(Icons.refresh),
                    label: const Text('Tentar os que faltaram'),
                    onPressed: onTentarDeNovo,
                  ),
                OutlinedButton(
                  onPressed: onConcluir,
                  child: const Text('Concluir'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
