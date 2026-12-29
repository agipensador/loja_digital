import 'dart:async';

import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/models/order.dart';
import 'package:app_loja_digital/models/pagamento_do_pedido.dart';
import 'package:app_loja_digital/models/theme_manager.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:app_loja_digital/screens/checkout/checkout_screen.dart'
    show abrirNoWhatsapp;
import 'package:cloud_firestore/cloud_firestore.dart' show FieldValue;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// O que a tela de pagamento precisa do pedido.
class PedidoParaPagar {
  const PedidoParaPagar({
    required this.numero,
    required this.userId,
    required this.pagamento,
    this.cancelado = false,
    this.aguardandoPagamento = true,
  });

  PedidoParaPagar.doPedido(Order o)
    : numero = o.orderId,
      userId = o.userId,
      pagamento = o.pagamento,
      cancelado = o.status == Status.canceled,
      aguardandoPagamento = o.status == Status.pendingPayment;

  final String numero;
  final String userId;
  final PagamentoDoPedido? pagamento;
  final bool cancelado;

  /// Status 4: só então o cliente pode avisar "Já paguei" (regra L28).
  final bool aguardandoPagamento;
}

/// "Já paguei" (L28): marca a hora do aviso, com a hora do servidor. A
/// regra só deixa uma vez, com o pedido aguardando pagamento.
typedef AvisarQuePaguei = Future<void> Function(String orderId);

Future<void> avisarQuePagueiNoBanco(String orderId) => Tenant.col('orders')
    .doc(orderId)
    .update({'pagamento.clienteAvisouEm': FieldValue.serverTimestamp()})
    .timeout(const Duration(seconds: 10));

/// Lê o pedido em tempo real (`null` = não existe).
typedef LerPedido = Stream<PedidoParaPagar?> Function(String orderId);

Stream<PedidoParaPagar?> lerPedidoDoBanco(String orderId) => Tenant.col(
      'orders',
    )
    .doc(orderId)
    .snapshots()
    .map(
      (d) => d.exists ? PedidoParaPagar.doPedido(Order.fromDocument(d)) : null,
    );

/// A conta logada agora (o `watch` faz a tela ouvir as trocas).
String? contaLogada(BuildContext context) =>
    context.watch<UserManager>().user?.id;

/// "Falta o pagamento" (L24, ficha `LOJA-pix-direto.md`): valor, prazo, QR,
/// copiar o código, recebedor e o comprovante pelo WhatsApp da loja.
///
/// Mostra um pedido da conta que abriu a tela: trocou de conta com ela
/// aberta, volta para o início.
class PagamentoPixScreen extends StatefulWidget {
  const PagamentoPixScreen({
    super.key,
    required this.orderId,
    this.lerPedido = lerPedidoDoBanco,
    this.abrir = abrirNoWhatsapp,
    this.agora = DateTime.now,
    this.contaDaVez = contaLogada,
    this.avisar = avisarQuePagueiNoBanco,
  });

  final String orderId;
  final LerPedido lerPedido;
  final AvisarQuePaguei avisar;
  final void Function(String url) abrir;
  final DateTime Function() agora;
  final String? Function(BuildContext context) contaDaVez;

  @override
  State<PagamentoPixScreen> createState() => _PagamentoPixScreenState();
}

class _PagamentoPixScreenState extends State<PagamentoPixScreen> {
  late final Stream<PedidoParaPagar?> _pedido = widget.lerPedido(
    widget.orderId,
  );
  String? _contaDaAbertura;
  bool _abriu = false;
  bool _saindo = false;

  void _voltarAoInicio() {
    if (_saindo) return;
    _saindo = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
    });
  }

  @override
  Widget build(BuildContext context) {
    final conta = widget.contaDaVez(context);
    if (!_abriu) {
      _abriu = true;
      _contaDaAbertura = conta;
    } else if (conta != _contaDaAbertura) {
      _voltarAoInicio();
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Pagamento'), centerTitle: true),
      body: StreamBuilder<PedidoParaPagar?>(
        stream: _pedido,
        builder: (context, snap) {
          if (snap.hasError) {
            return const _Aviso(
              'Não deu para abrir o pedido agora. Veja em Meus pedidos.',
            );
          }
          if (snap.connectionState == ConnectionState.waiting &&
              !snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final pedido = snap.data;
          if (pedido == null ||
              _contaDaAbertura == null ||
              pedido.userId != _contaDaAbertura) {
            return const _Aviso('Pedido não encontrado.');
          }
          return PagamentoPixView(
            numero: pedido.numero,
            pagamento: pedido.pagamento,
            cancelado: pedido.cancelado,
            agora: widget.agora(),
            abrir: widget.abrir,
            avisarQuePaguei:
                pedido.aguardandoPagamento
                    ? () => widget.avisar(pedido.numero)
                    : null,
          );
        },
      ),
    );
  }
}

/// O corpo da tela, sem banco (montado também nos testes).
class PagamentoPixView extends StatelessWidget {
  const PagamentoPixView({
    super.key,
    required this.numero,
    required this.pagamento,
    required this.cancelado,
    required this.agora,
    required this.abrir,
    this.avisarQuePaguei,
  });

  final String numero;
  final PagamentoDoPedido? pagamento;
  final bool cancelado;
  final DateTime agora;
  final void Function(String url) abrir;

  /// `null`: o pedido não está no status 4 (sem "Já paguei").
  final Future<void> Function()? avisarQuePaguei;

  @override
  Widget build(BuildContext context) {
    final p = pagamento;
    if (p == null) {
      return const _Aviso(
        'Este pedido não tem pagamento por Pix. Fale com a loja.',
      );
    }
    final vencido = p.vencido(agora);
    final podePagar = p.aguardando && !vencido && !cancelado;
    final primary = Theme.of(context).primaryColor;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Text(
          p.aguardando && !cancelado
              ? tituloFaltaOPagamento(numero)
              : 'Pedido nº $numero',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        if (cancelado)
          const Text(
            'Pedido cancelado.',
            style: TextStyle(color: Colors.red, fontWeight: FontWeight.w600),
          )
        else if (p.confirmado)
          const Text(
            textoPagamentoConfirmado,
            style: TextStyle(color: Colors.green, fontWeight: FontWeight.w600),
          )
        else if (vencido)
          Text(
            'Prazo vencido em ${diaEHora(p.venceEm!)}. '
            'Fale com a loja antes de pagar.',
            style: const TextStyle(color: Colors.red),
          )
        else if (p.venceEm != null)
          Text(
            textoPagueAte(p.valor, p.venceEm!),
            style: const TextStyle(fontSize: 16),
          ),
        if (podePagar && p.copiaECola.isNotEmpty) ...[
          const SizedBox(height: 16),
          Center(
            child: Semantics(
              label: 'QR do Pix do pedido $numero',
              child: Container(
                color: Colors.white,
                padding: const EdgeInsets.all(8),
                child: QrImageView(
                  data: p.copiaECola,
                  size: 220,
                  backgroundColor: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            key: const ValueKey('copiar-pix'),
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: ThemeManager.onColor(primary),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            icon: const Icon(Icons.copy, size: 18),
            label: const Text(textoCopiarCodigoPix),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: p.copiaECola));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Código Pix copiado.')),
              );
            },
          ),
        ],
        const SizedBox(height: 16),
        if (p.recebedor.isNotEmpty) Text(textoRecebedor(p.recebedor)),
        if (p.identificador.isNotEmpty)
          Text('Identificador: ${p.identificador}'),
        if (!cancelado && !p.confirmado) ...[
          const SizedBox(height: 12),
          const Text(textoDepoisDePagar),
          const SizedBox(height: 8),
          if (p.whatsappDaLoja.isNotEmpty)
            OutlinedButton.icon(
              key: const ValueKey('comprovante'),
              icon: const FaIcon(FontAwesomeIcons.whatsapp, size: 18),
              label: const Text(textoEnviarComprovante),
              onPressed:
                  () => abrir(linkDoComprovante(p.whatsappDaLoja, numero)),
            ),
          if (p.clienteAvisouEm != null) ...[
            const SizedBox(height: 8),
            Text(
              textoVoceAvisou(p.clienteAvisouEm!),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ] else if (p.aguardando && avisarQuePaguei != null) ...[
            const SizedBox(height: 8),
            _BotaoJaPaguei(avisar: avisarQuePaguei!),
          ],
          const SizedBox(height: 12),
          const Text(
            textoSemPagamentoNoPrazo,
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ],
    );
  }
}

/// "Já paguei": grava o aviso e espera; a frase "Você avisou a loja em…"
/// chega pelo próprio pedido, quando o servidor devolve a hora.
class _BotaoJaPaguei extends StatefulWidget {
  const _BotaoJaPaguei({required this.avisar});

  final Future<void> Function() avisar;

  @override
  State<_BotaoJaPaguei> createState() => _BotaoJaPagueiState();
}

class _BotaoJaPagueiState extends State<_BotaoJaPaguei> {
  bool _indo = false;

  /// Sem rede: o aviso ficou na fila do Firestore e vai sozinho quando a
  /// conexão voltar. O botão fica desligado para não enfileirar outro.
  bool _naFila = false;

  Future<void> _avisar() async {
    setState(() => _indo = true);
    try {
      await widget.avisar();
    } on TimeoutException {
      if (!mounted) return;
      _naFila = true;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(textoAvisoNaFila)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(textoAvisoNaoFoi)));
    }
    if (mounted) setState(() => _indo = false);
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    key: const ValueKey('ja-paguei'),
    icon:
        _indo
            ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
            : const Icon(Icons.check, size: 18),
    label: const Text(textoJaPaguei),
    onPressed: _indo || _naFila ? null : _avisar,
  );
}

class _Aviso extends StatelessWidget {
  const _Aviso(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(texto, textAlign: TextAlign.center),
    ),
  );
}
