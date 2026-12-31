import 'package:app_loja_digital/models/recebimento_pix.dart';
import 'package:flutter/material.dart';

// L23: o painel-mestre confere o Pix da loja e libera ou suspende a venda.

/// A célula "Pix" de uma loja na tabela do painel-mestre.
class ColunaPix extends StatefulWidget {
  const ColunaPix({super.key, required this.storeId, this.ler = lerPixDoBanco});

  final String storeId;
  final LerPixDaLoja ler;

  @override
  State<ColunaPix> createState() => _ColunaPixState();
}

class _ColunaPixState extends State<ColunaPix> {
  // Uma leitura por célula, não uma a cada redesenho da tabela.
  late final Stream<PixDaLojaGuardado?> _pix = widget.ler(widget.storeId);

  @override
  Widget build(BuildContext context) => StreamBuilder<PixDaLojaGuardado?>(
    stream: _pix,
    builder: (_, snap) {
      if (snap.hasError) return const Text('—');
      if (!snap.hasData && snap.connectionState == ConnectionState.waiting) {
        return const Text('…');
      }
      final pix = snap.data;
      final s = situacaoDe(pix);
      final em = pix?.liberadoEm;
      final rotulo = rotuloNoPainel(s);
      return Text(
        s == SituacaoDoPix.liberado && em != null
            ? '$rotulo\n${diaMes(em)}'
            : rotulo,
        style: TextStyle(
          color: switch (s) {
            SituacaoDoPix.liberado => Colors.green,
            SituacaoDoPix.aguardando => Colors.orange.shade800,
            SituacaoDoPix.suspenso => Colors.red,
            SituacaoDoPix.semChave => null,
          },
        ),
      );
    },
  );
}

/// "Liberar recebimento…": mostra chave, recebedor e WhatsApp para conferir.
class LiberarRecebimentoDialog extends StatefulWidget {
  LiberarRecebimentoDialog({
    super.key,
    required this.storeId,
    required this.nome,
    this.ler = lerPixDoBanco,
    ServicoRecebimento? servico,
  }) : servico = servico ?? FirebaseRecebimento();

  final String storeId;
  final String nome;
  final LerPixDaLoja ler;
  final ServicoRecebimento servico;

  @override
  State<LiberarRecebimentoDialog> createState() =>
      _LiberarRecebimentoDialogState();
}

class _LiberarRecebimentoDialogState extends State<LiberarRecebimentoDialog> {
  late final Stream<PixDaLojaGuardado?> _pix = widget.ler(widget.storeId);
  bool _indo = false;
  String? _erro;

  /// O Pix que está sendo conferido. Só muda quando a pessoa diz que viu.
  PixDaLojaGuardado? _conferindo;

  Future<void> _liberar(PixDaLojaGuardado conferido) async {
    setState(() {
      _indo = true;
      _erro = null;
    });
    try {
      await widget.servico.liberar(
        widget.storeId,
        liberar: true,
        conferido: conferido,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        SnackBar(content: Text('${widget.nome}: recebimento liberado.')),
      );
      return;
    } on FalhaNoRecebimento catch (e) {
      if (mounted) setState(() => _erro = e.frase);
    } catch (_) {
      if (mounted) setState(() => _erro = FirebaseRecebimento.frasePadrao);
    }
    if (mounted) setState(() => _indo = false);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<PixDaLojaGuardado?>(
    stream: _pix,
    builder: (context, snap) {
      final pix = snap.data;
      _conferindo ??= pix;
      final mudou = pix != null && !pix.mesmoPix(_conferindo!);
      final carregando =
          !snap.hasData &&
          !snap.hasError &&
          snap.connectionState == ConnectionState.waiting;
      // Não fecha no meio da liberação: a recusa precisa aparecer.
      return PopScope(
        canPop: !_indo,
        child: AlertDialog(
          title: Text('Liberar recebimento — ${widget.nome}'),
          content:
              carregando
                  ? const SizedBox(
                    height: 60,
                    child: Center(child: CircularProgressIndicator()),
                  )
                  : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (snap.hasError)
                        const Text('Não deu para ler o Pix da loja agora.')
                      else if (pix == null)
                        const Text(textoSemChave)
                      else ...[
                        if (mudou)
                          const Text(
                            textoPixMudou,
                            style: TextStyle(
                              color: Colors.red,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        Text(fraseDaSituacao(pix)),
                        const SizedBox(height: 8),
                        Text('Tipo: ${pix.tipoLegivel}'),
                        SelectableText('Chave: ${pix.chave}'),
                        Text('Recebedor: ${pix.recebedor}'),
                        Text('Cidade: ${pix.cidade}'),
                        Text('WhatsApp: ${pix.whatsapp}'),
                        const SizedBox(height: 8),
                        const Text(
                          'Confira se a chave é da loja antes de liberar.',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                      if (_erro != null) ...[
                        const SizedBox(height: 8),
                        Text(_erro!, style: const TextStyle(color: Colors.red)),
                      ],
                    ],
                  ),
          actions: <Widget>[
            TextButton(
              onPressed: _indo ? null : () => Navigator.of(context).pop(),
              child: const Text('Fechar'),
            ),
            if (mudou)
              ElevatedButton(
                key: const ValueKey('conferi-pix-novo'),
                onPressed:
                    _indo
                        ? null
                        : () => setState(() {
                          _conferindo = pix;
                          _erro = null;
                        }),
                child: const Text('Conferi o novo'),
              )
            else
              ElevatedButton(
                key: const ValueKey('liberar-pix'),
                onPressed:
                    _indo || pix == null || pix.liberado
                        ? null
                        : () => _liberar(pix),
                child: Text(_indo ? 'Liberando...' : 'Liberar'),
              ),
          ],
        ),
      );
    },
  );
}

/// "Suspender recebimento": pergunta e desliga a venda por Pix da loja.
Future<void> suspenderRecebimento(
  BuildContext context, {
  required String storeId,
  required String nome,
  ServicoRecebimento? servico,
}) async {
  final ok =
      await showDialog<bool>(
        context: context,
        builder:
            (context) => AlertDialog(
              title: Text('Suspender o recebimento de $nome?'),
              content: const Text(
                'A loja deixa de vender pelo site com Pix até nova liberação.',
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Voltar'),
                ),
                TextButton(
                  key: const ValueKey('suspender-pix-ok'),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text(
                    'Suspender',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              ],
            ),
      ) ??
      false;
  if (!ok || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await (servico ?? FirebaseRecebimento()).liberar(storeId, liberar: false);
    messenger?.showSnackBar(
      SnackBar(content: Text('$nome: recebimento suspenso.')),
    );
  } on FalhaNoRecebimento catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.frase)));
  } catch (_) {
    messenger?.showSnackBar(
      const SnackBar(content: Text(FirebaseRecebimento.frasePadrao)),
    );
  }
}
