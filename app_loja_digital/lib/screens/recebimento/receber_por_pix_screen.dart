import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/models/recebimento_pix.dart';
import 'package:flutter/material.dart';

/// "Receber por Pix" (L23): o dono ou sócio diz em que Pix a loja recebe.
/// A InfoRizz confere e libera no painel-mestre.
class ReceberPorPixScreen extends StatefulWidget {
  ReceberPorPixScreen({
    super.key,
    String? storeId,
    this.ler = lerPixDoBanco,
    ServicoRecebimento? servico,
  }) : storeId = storeId ?? Tenant.storeId,
       servico = servico ?? FirebaseRecebimento();

  final String storeId;
  final LerPixDaLoja ler;
  final ServicoRecebimento servico;

  @override
  State<ReceberPorPixScreen> createState() => _ReceberPorPixScreenState();
}

class _ReceberPorPixScreenState extends State<ReceberPorPixScreen> {
  late final Stream<PixDaLojaGuardado?> _pix = widget.ler(widget.storeId);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Receber por Pix'), centerTitle: true),
    body: StreamBuilder<PixDaLojaGuardado?>(
      stream: _pix,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                fraseDoErroDeLeitura(snap.error),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        // Sem `key`: o formulário guarda o que está sendo digitado; a
        // situação e o aviso de troca acompanham o documento.
        return ReceberPorPixView(
          atual: snap.data,
          guardar:
              (dados) => widget.servico.guardar(
                widget.storeId,
                tipo: dados.tipo,
                chave: dados.chave,
                recebedor: dados.recebedor,
                cidade: dados.cidade,
                whatsapp: dados.whatsapp,
              ),
        );
      },
    ),
  );
}

/// O que o lojista preencheu.
class DadosDoPix {
  const DadosDoPix({
    required this.tipo,
    required this.chave,
    required this.recebedor,
    required this.cidade,
    required this.whatsapp,
  });
  final String tipo;
  final String chave;
  final String recebedor;
  final String cidade;
  final String whatsapp;
}

/// O formulário, sem banco (montado também nos testes).
class ReceberPorPixView extends StatefulWidget {
  const ReceberPorPixView({
    super.key,
    required this.atual,
    required this.guardar,
  });

  final PixDaLojaGuardado? atual;

  /// Devolve se a loja segue liberada; recusa vem como [FalhaNoRecebimento].
  final Future<bool> Function(DadosDoPix dados) guardar;

  @override
  State<ReceberPorPixView> createState() => _ReceberPorPixViewState();
}

class _ReceberPorPixViewState extends State<ReceberPorPixView> {
  late String _tipo;
  late final TextEditingController _chave;
  late final TextEditingController _recebedor;
  late final TextEditingController _cidade;
  late final TextEditingController _whatsapp;
  bool _salvando = false;
  String? _erro;

  /// Campos em que a pessoa mexeu: os outros acompanham o documento (um
  /// sócio pode ter trocado a chave com esta tela aberta).
  final _editados = <String>{};

  void _editou(String campo) => setState(() => _editados.add(campo));

  @override
  void didUpdateWidget(ReceberPorPixView antigo) {
    super.didUpdateWidget(antigo);
    if (!identical(antigo.atual, widget.atual)) _acompanhar();
  }

  void _acompanhar() {
    final a = widget.atual;
    if (a == null) return;
    void por(String campo, TextEditingController c, String valor) {
      if (!_editados.contains(campo) && c.text != valor) c.text = valor;
    }

    // Tipo e chave são um par: mexeu em um, os dois ficam como estão.
    if (!_editados.contains('tipo') && !_editados.contains('chave')) {
      if (tiposDeChave.containsKey(a.tipo)) _tipo = a.tipo;
      por('chave', _chave, a.chave);
    }
    por('recebedor', _recebedor, a.recebedor);
    por('cidade', _cidade, a.cidade);
    por('whatsapp', _whatsapp, a.whatsapp);
  }

  @override
  void initState() {
    super.initState();
    final a = widget.atual;
    _tipo =
        a != null && tiposDeChave.containsKey(a.tipo) ? a.tipo : 'aleatoria';
    _chave = TextEditingController(text: a?.chave ?? '');
    _recebedor = TextEditingController(text: a?.recebedor ?? '');
    _cidade = TextEditingController(text: a?.cidade ?? '');
    _whatsapp = TextEditingController(text: a?.whatsapp ?? '');
  }

  @override
  void dispose() {
    _chave.dispose();
    _recebedor.dispose();
    _cidade.dispose();
    _whatsapp.dispose();
    super.dispose();
  }

  /// Loja liberada e o lojista mexeu no que a função trata como troca
  /// (tipo, chave ou recebedor).
  bool get _vaiSuspender {
    final a = widget.atual;
    if (a == null || !a.liberado) return false;
    return a.tipo != _tipo ||
        a.chave != _chave.text.trim() ||
        a.recebedor != _recebedor.text.trim();
  }

  Future<void> _salvar() async {
    final antes = widget.atual;
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      final liberado = await widget.guardar(
        DadosDoPix(
          tipo: _tipo,
          chave: _chave.text.trim(),
          recebedor: _recebedor.text.trim(),
          cidade: _cidade.text.trim(),
          whatsapp: _whatsapp.text.trim(),
        ),
      );
      if (!mounted) return;
      // Regravar o mesmo Pix numa loja suspensa não tira a suspensão.
      final segueSuspenso =
          antes?.situacao == SituacaoDoPix.suspenso &&
          antes!.tipo == _tipo &&
          antes.chave == _chave.text.trim() &&
          antes.recebedor == _recebedor.text.trim();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            liberado
                ? 'Salvo. O recebimento segue liberado.'
                : segueSuspenso
                ? 'Salvo. $textoSuspenso.'
                : 'Salvo. $textoAguardandoLiberacao.',
          ),
        ),
      );
      // Daqui em diante vale o que o servidor gravou (chave e WhatsApp
      // voltam normalizados). O documento pode já ter chegado.
      _editados.clear();
      if (!identical(antes, widget.atual)) setState(_acompanhar);
    } on FalhaNoRecebimento catch (e) {
      if (mounted) setState(() => _erro = e.frase);
    } catch (_) {
      if (mounted) setState(() => _erro = FirebaseRecebimento.frasePadrao);
    }
    if (mounted) setState(() => _salvando = false);
  }

  @override
  Widget build(BuildContext context) {
    final situacao = situacaoDe(widget.atual);
    final cor = switch (situacao) {
      SituacaoDoPix.liberado => Colors.green,
      SituacaoDoPix.suspenso => Colors.red,
      _ => Colors.orange.shade800,
    };
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Text(
          fraseDaSituacao(widget.atual),
          key: const ValueKey('situacao-pix'),
          style: TextStyle(color: cor, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        const Text(textoAvisoChavePublica),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          key: const ValueKey('tipo-chave'),
          initialValue: _tipo,
          decoration: const InputDecoration(labelText: 'Tipo da chave'),
          items: [
            for (final t in tiposDeChave.entries)
              DropdownMenuItem(value: t.key, child: Text(t.value)),
          ],
          onChanged:
              _salvando
                  ? null
                  : (v) {
                    _tipo = v ?? _tipo;
                    _editou('tipo');
                  },
        ),
        TextField(
          key: const ValueKey('chave'),
          controller: _chave,
          onChanged: (_) => _editou('chave'),
          enabled: !_salvando,
          decoration: const InputDecoration(labelText: 'Chave Pix'),
        ),
        TextField(
          key: const ValueKey('recebedor'),
          controller: _recebedor,
          onChanged: (_) => _editou('recebedor'),
          enabled: !_salvando,
          maxLength: 25,
          decoration: const InputDecoration(
            labelText: 'Nome de quem recebe',
            helperText: 'Como aparece no banco de quem paga',
          ),
        ),
        TextField(
          key: const ValueKey('cidade'),
          controller: _cidade,
          onChanged: (_) => _editou('cidade'),
          enabled: !_salvando,
          maxLength: 15,
          decoration: const InputDecoration(labelText: 'Cidade'),
        ),
        TextField(
          key: const ValueKey('whatsapp'),
          controller: _whatsapp,
          onChanged: (_) => _editou('whatsapp'),
          enabled: !_salvando,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'WhatsApp para o comprovante',
            hintText: '(11) 91234-5678',
          ),
        ),
        if (_vaiSuspender) ...[
          const SizedBox(height: 12),
          const Text(
            textoAvisoTrocarChave,
            key: ValueKey('aviso-troca'),
            style: TextStyle(color: Colors.red, fontWeight: FontWeight.w600),
          ),
        ],
        if (_erro != null) ...[
          const SizedBox(height: 12),
          Text(_erro!, style: const TextStyle(color: Colors.red)),
        ],
        const SizedBox(height: 16),
        ElevatedButton(
          key: const ValueKey('salvar-pix'),
          onPressed: _salvando ? null : _salvar,
          child: Text(_salvando ? 'Salvando...' : 'Salvar'),
        ),
      ],
    );
  }
}
