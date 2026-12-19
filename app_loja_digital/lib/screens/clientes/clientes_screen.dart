import 'dart:async';

import 'package:app_loja_digital/models/clientes_da_loja.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Clientes da loja (L33): quem tocou em "Entrar" nesta loja, a última
/// visita mais recente primeiro, de 30 em 30. Só o dono e o funcionário com
/// "Ver clientes" chegam aqui; se a permissão cair com a tela aberta,
/// [podeVer] vira `false` e a lista some.
class ClientesScreen extends StatefulWidget {
  const ClientesScreen({
    super.key,
    required this.fonte,
    required this.enderecoDaLoja,
    required this.podeVer,
    this.aoAbrirCliente,
  });

  final FonteDeClientes fonte;

  /// `https://lojas.inforizz.com/<loja>`, para o botão de copiar.
  final String enderecoDaLoja;
  final bool podeVer;

  /// Tocar num cliente: abre os pedidos dele nesta loja.
  final void Function(ClienteDaLoja cliente)? aoAbrirCliente;

  @override
  State<ClientesScreen> createState() => _ClientesScreenState();
}

enum _Estado { carregando, pronto, semRede, semPermissao }

class _ClientesScreenState extends State<ClientesScreen> {
  final _busca = TextEditingController();
  final _rolagem = ScrollController();

  _Estado _estado = _Estado.carregando;
  final List<ClienteDaLoja> _clientes = [];
  Object? _cursor;
  bool _temMais = false;
  bool _carregandoMais = false;
  int? _total;

  /// Na busca, a tela traz até [tetoDaBusca] de uma vez e filtra aqui.
  bool _buscaCompleta = false;

  /// Muda a cada recarga: resposta de uma carga antiga é jogada fora (senão
  /// a página velha entra depois da limpeza e duplica clientes).
  int _geracao = 0;

  @override
  void initState() {
    super.initState();
    _rolagem.addListener(_aoRolar);
    _busca.addListener(_aoBuscar);
    if (widget.podeVer) _recarregar();
  }

  @override
  void didUpdateWidget(ClientesScreen antigo) {
    super.didUpdateWidget(antigo);
    if (!antigo.podeVer && widget.podeVer) _recarregar();
  }

  @override
  void dispose() {
    _busca.dispose();
    _rolagem.dispose();
    super.dispose();
  }

  Future<void> _recarregar() async {
    final geracao = ++_geracao;
    setState(() {
      _carregandoMais = false;
      _estado = _Estado.carregando;
      _clientes.clear();
      _cursor = null;
      _temMais = false;
      _buscaCompleta = false;
      _total = null;
    });
    try {
      final pagina = await widget.fonte.pagina(limite: clientesPorPagina);
      if (!mounted || geracao != _geracao) return;
      setState(() {
        _clientes.addAll(pagina.clientes);
        _cursor = pagina.cursor;
        _temMais = pagina.cursor != null;
        _estado = _Estado.pronto;
      });
      unawaited(_contar());
      if (_busca.text.trim().isNotEmpty) unawaited(_completarParaBusca());
    } on SemPermissao {
      if (mounted && geracao == _geracao) {
        setState(() => _estado = _Estado.semPermissao);
      }
    } catch (_) {
      if (mounted && geracao == _geracao) {
        setState(() => _estado = _Estado.semRede);
      }
    }
  }

  Future<void> _contar() async {
    try {
      final n = await widget.fonte.total();
      if (mounted) setState(() => _total = n);
    } catch (_) {
      // Sem total, a lista continua; o topo mostra só o que carregou.
    }
  }

  Future<void> _maisUmaPagina({int limite = clientesPorPagina}) async {
    if (!_temMais || _carregandoMais) return;
    final geracao = _geracao;
    setState(() => _carregandoMais = true);
    try {
      final pagina = await widget.fonte.pagina(cursor: _cursor, limite: limite);
      if (!mounted || geracao != _geracao) return;
      setState(() {
        _clientes.addAll(pagina.clientes);
        _cursor = pagina.cursor;
        _temMais = pagina.cursor != null;
      });
    } on SemPermissao {
      if (mounted) setState(() => _estado = _Estado.semPermissao);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(textoSemRede)));
      }
    } finally {
      if (mounted && geracao == _geracao) {
        setState(() => _carregandoMais = false);
      }
    }
  }

  void _aoRolar() {
    if (_busca.text.trim().isNotEmpty) return;
    if (_rolagem.position.extentAfter < 300) _maisUmaPagina();
  }

  void _aoBuscar() {
    setState(() {});
    if (_busca.text.trim().isNotEmpty) _completarParaBusca();
  }

  /// A busca olha todos os carregados; antes, traz o resto (até o teto).
  Future<void> _completarParaBusca() async {
    if (_buscaCompleta || _estado != _Estado.pronto) return;
    _buscaCompleta = true;
    while (_temMais && _clientes.length < tetoDaBusca && mounted) {
      final antes = _clientes.length;
      await _maisUmaPagina(limite: 100);
      if (_clientes.length == antes) break; // erro: não insiste
    }
  }

  Future<void> _copiarEndereco() async {
    await Clipboard.setData(ClipboardData(text: widget.enderecoDaLoja));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Endereço copiado.')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Clientes'), centerTitle: true),
      body: _corpo(context),
    );
  }

  Widget _corpo(BuildContext context) {
    if (!widget.podeVer || _estado == _Estado.semPermissao) {
      return const _Aviso(texto: textoSemPermissao, icone: Icons.lock_outline);
    }
    switch (_estado) {
      case _Estado.carregando:
        return const Center(child: CircularProgressIndicator());
      case _Estado.semRede:
        return _Aviso(
          texto: textoSemRede,
          icone: Icons.wifi_off,
          botao: TextButton(
            onPressed: _recarregar,
            child: const Text('Tentar de novo'),
          ),
        );
      case _Estado.semPermissao:
      case _Estado.pronto:
        break;
    }
    if (_clientes.isEmpty) {
      return _Aviso(
        texto: textoVazia,
        icone: Icons.storefront_outlined,
        detalhe: widget.enderecoDaLoja,
        botao: FilledButton.icon(
          onPressed: _copiarEndereco,
          icon: const Icon(Icons.copy),
          label: const Text('Copiar endereço'),
        ),
      );
    }

    final busca = _busca.text.trim();
    final lista = ordenarPorVisita(
      _clientes.where((c) => combinaComBusca(c, busca)),
    );
    final total = _total ?? _clientes.length;

    return RefreshIndicator(
      onRefresh: _recarregar,
      child: ListView.builder(
        controller: _rolagem,
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: lista.length + 2,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    textoDoTotal(total),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _busca,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Buscar por nome ou e-mail',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            );
          }
          if (i == lista.length + 1) {
            if (_carregandoMais) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (busca.isNotEmpty && lista.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Text(textoBuscaVazia, textAlign: TextAlign.center),
              );
            }
            return const SizedBox(height: 24);
          }
          final c = lista[i - 1];
          return _LinhaDoCliente(
            cliente: c,
            aoTocar:
                widget.aoAbrirCliente == null
                    ? null
                    : () => widget.aoAbrirCliente!(c),
          );
        },
      ),
    );
  }
}

class _LinhaDoCliente extends StatelessWidget {
  const _LinhaDoCliente({required this.cliente, this.aoTocar});

  final ClienteDaLoja cliente;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    final datas = linhaDeDatas(cliente);
    final sub = [
      if (cliente.subtitulo != null) cliente.subtitulo!,
      if (datas.isNotEmpty) datas,
    ].join('\n');
    return ListTile(
      leading: CircleAvatar(
        foregroundImage:
            cliente.photoUrl == null ? null : NetworkImage(cliente.photoUrl!),
        onForegroundImageError: cliente.photoUrl == null ? null : (_, _) {},
        child: Text(cliente.inicial),
      ),
      title: Text(cliente.titulo),
      subtitle: sub.isEmpty ? null : Text(sub),
      isThreeLine: cliente.subtitulo != null && datas.isNotEmpty,
      trailing: aoTocar == null ? null : const Icon(Icons.chevron_right),
      onTap: aoTocar,
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({
    required this.texto,
    required this.icone,
    this.detalhe,
    this.botao,
  });

  final String texto;
  final IconData icone;
  final String? detalhe;
  final Widget? botao;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icone, size: 48, color: Colors.grey),
            const SizedBox(height: 16),
            Text(texto, textAlign: TextAlign.center),
            if (detalhe != null) ...[
              const SizedBox(height: 8),
              SelectableText(
                detalhe!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
            if (botao != null) ...[const SizedBox(height: 16), botao!],
          ],
        ),
      ),
    );
  }
}
