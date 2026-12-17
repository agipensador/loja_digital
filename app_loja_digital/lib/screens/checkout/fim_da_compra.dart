import 'package:app_loja_digital/models/pedido_whatsapp.dart';
import 'package:app_loja_digital/models/theme_manager.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

/// Itens, entrega e total da tela de entrega (L34). Sem pagamento no site,
/// não há taxa da plataforma: itens + entrega = total, igual à mensagem.
/// Com mais de uma unidade, mostra o total de cada pedido que sai (e qual
/// não vai, por falta de WhatsApp).
class ResumoDoPedido extends StatelessWidget {
  const ResumoDoPedido({
    super.key,
    required this.loja,
    required this.pedidos,
    required this.entregaEscolhida,
  });

  final String loja;
  final List<PedidoDaUnidade> pedidos;
  final bool entregaEscolhida;

  static const String textoNaoVai = 'não vai (sem WhatsApp)';

  String _entrega() {
    final e = pedidos.isEmpty ? null : pedidos.first.entrega;
    if (!entregaEscolhida || e == null) return 'Escolha acima';
    return rotuloDaEntrega(e.metodo, e.valor);
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).primaryColor;
    final varios = pedidos.length > 1;
    final saem = pedidos.where((p) => p.whatsapp != null).toList();
    // Com várias unidades, o total é o dos pedidos que saem (se algum sai).
    final contam = varios && saem.isNotEmpty ? saem : pedidos;
    final total = contam.fold(0, (s, p) => s + p.centavosTotal);
    final itens = pedidos.fold(0, (s, p) => s + p.centavosDosItens);

    Widget linha(String rotulo, String valor, {TextStyle? estilo}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(rotulo, style: estilo)),
          const SizedBox(width: 8),
          Text(valor, style: estilo),
        ],
      ),
    );

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text(
              'Resumo do pedido',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
            ),
            const SizedBox(height: 8),
            if (!varios) ...[
              linha('Itens', dinheiro(itens)),
              linha('Entrega', _entrega()),
            ] else ...[
              for (final p in pedidos)
                linha(
                  'Pedido ${nomeParaOPedido(loja, p, true)}',
                  p.whatsapp == null ? textoNaoVai : dinheiro(p.centavosTotal),
                ),
              linha(
                'Entrega (${nomeParaOPedido(loja, pedidos.first, true)})',
                _entrega(),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Nas outras unidades, a entrega é combinada com a loja.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
            ],
            const Divider(),
            linha(
              varios && saem.isNotEmpty && saem.length < pedidos.length
                  ? 'Total que vai pelo WhatsApp'
                  : 'Total',
              dinheiro(total),
              estilo: TextStyle(
                color: primary,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _Estado { conferindo, semRede, pronto }

/// Fim da compra sem pagamento (L34): os textos da ficha e um botão
/// "Enviar pedido pelo WhatsApp" por unidade que tem número.
///
/// O estoque é conferido ao abrir (e quando o carrinho muda), antes de o
/// botão aparecer: o toque abre o WhatsApp na hora, sem espera entre o
/// toque e a abertura (o navegador bloquearia a janela).
class FimDaCompra extends StatefulWidget {
  const FimDaCompra({
    super.key,
    required this.loja,
    required this.pedidos,
    required this.variasUnidades,
    required this.podeVender,
    required this.entregaEscolhida,
    required this.chave,
    required this.conferir,
    required this.abrir,
  });

  final String loja;
  final List<PedidoDaUnidade> pedidos;
  final bool variasUnidades;

  /// Loja suspensa: só o aviso, sem botão.
  final bool podeVender;
  final bool entregaEscolhida;

  /// [chaveDoCarrinho]: mudou, confere de novo.
  final String chave;

  /// Relê os produtos e devolve os avisos; erro = sem rede. O `aplicar` só
  /// roda se esta ainda é a conferência da vez.
  final Future<Conferencia> Function() conferir;
  final void Function(String url) abrir;

  @override
  State<FimDaCompra> createState() => _FimDaCompraState();
}

class _FimDaCompraState extends State<FimDaCompra> {
  _Estado _estado = _Estado.conferindo;
  List<AvisoDoItem> _avisos = const [];
  int _vez = 0;

  @override
  void initState() {
    super.initState();
    if (widget.podeVender) _comecar();
  }

  @override
  void didUpdateWidget(FimDaCompra antes) {
    super.didUpdateWidget(antes);
    final voltouAVender = widget.podeVender && !antes.podeVender;
    if (widget.podeVender && (widget.chave != antes.chave || voltouAVender)) {
      _comecar();
    }
  }

  /// Sem setState: chamado no initState, no didUpdateWidget (o build vem em
  /// seguida) e dentro do setState do "Tentar de novo".
  void _comecar() {
    _estado = _Estado.conferindo;
    _avisos = const [];
    _rodar(++_vez);
  }

  Future<void> _rodar(int vez) async {
    try {
      final resultado = await widget.conferir();
      // Resposta de uma conferência antiga (o carrinho mudou no meio): não
      // mostra os avisos nem troca os produtos do carrinho.
      if (!mounted || vez != _vez) return;
      resultado.aplicar?.call();
      setState(() {
        _avisos = resultado.avisos;
        _estado = _Estado.pronto;
      });
    } catch (_) {
      if (!mounted || vez != _vez) return;
      setState(() => _estado = _Estado.semRede);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text(
              textoPagamentoDesligado,
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
            ),
            const SizedBox(height: 4),
            const Text(textoCarrinhoGuardado),
            const SizedBox(height: 12),
            ..._acoes(context),
          ],
        ),
      ),
    );
  }

  List<Widget> _acoes(BuildContext context) {
    if (!widget.podeVender) {
      return const [
        Text(textoLojaIndisponivel, style: TextStyle(color: Colors.red)),
      ];
    }
    switch (_estado) {
      case _Estado.conferindo:
        return const [
          Row(
            children: <Widget>[
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Expanded(child: Text(textoConferindo)),
            ],
          ),
        ];
      case _Estado.semRede:
        return [
          const Text(textoSemRede, style: TextStyle(color: Colors.red)),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => setState(_comecar),
            child: const Text(textoTentarDeNovo),
          ),
        ];
      case _Estado.pronto:
        return _pronto();
    }
  }

  List<Widget> _pronto() {
    final segura = _avisos.any((a) => a.seguraOEnvio);
    final mostrarUnidade = widget.variasUnidades || widget.pedidos.length > 1;
    final links = [
      for (final p in widget.pedidos)
        linkDoPedido(
          loja: widget.loja,
          pedido: p,
          variasUnidades: widget.variasUnidades,
        ),
    ];
    return <Widget>[
      for (final a in _avisos)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                a.seguraOEnvio ? Icons.error_outline : Icons.info_outline,
                size: 18,
                color: a.seguraOEnvio ? Colors.red : Colors.orange,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(a.texto)),
            ],
          ),
        ),
      if (segura)
        const Text(
          textoAjusteNoCarrinho,
          style: TextStyle(fontWeight: FontWeight.w600),
        )
      else ...[
        if (!widget.entregaEscolhida && links.any((l) => l != null))
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(textoEscolhaAEntrega),
          ),
        for (var i = 0; i < widget.pedidos.length; i++)
          if (links[i] != null) ...[
            if (mostrarUnidade)
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Text(
                  '${nomeParaOPedido(widget.loja, widget.pedidos[i], true)}: '
                  '${dinheiro(widget.pedidos[i].centavosTotal)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ElevatedButton.icon(
              key: ValueKey('enviar-${widget.pedidos[i].unidadeId}'),
              // Ação principal: preenchido com a cor da loja, como o
              // "Escolher a entrega", e texto que contrasta com ela.
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).primaryColor,
                foregroundColor: ThemeManager.onColor(
                  Theme.of(context).primaryColor,
                ),
                disabledBackgroundColor: Theme.of(
                  context,
                ).primaryColor.withAlpha(100),
                disabledForegroundColor: ThemeManager.onColor(
                  Theme.of(context).primaryColor,
                ).withAlpha(180),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              icon: const FaIcon(FontAwesomeIcons.whatsapp, size: 18),
              label: const Text(textoEnviarPeloWhatsapp),
              // Sem await: o link já está pronto e abre no próprio toque.
              onPressed:
                  widget.entregaEscolhida
                      ? () => widget.abrir(links[i]!)
                      : null,
            ),
          ] else if (widget.pedidos.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Text(
                avisoUnidadeSemWhatsapp(widget.loja, widget.pedidos[i]),
                style: const TextStyle(color: Colors.red),
              ),
            ),
      ],
    ];
  }
}
