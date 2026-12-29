import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/models/cart_manager.dart';
import 'package:app_loja_digital/models/delivery_option.dart';
import 'package:app_loja_digital/models/delivery_zones_manager.dart';
import 'package:app_loja_digital/models/pedido_whatsapp.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/models/store.dart';
import 'package:app_loja_digital/models/stores_manager.dart';
import 'package:app_loja_digital/models/tenant_manager.dart';
import 'package:app_loja_digital/models/theme_manager.dart';
import 'package:app_loja_digital/screens/checkout/fim_da_compra.dart';
import 'package:app_loja_digital/screens/pagamento_pix/pagamento_pix_screen.dart';
import 'package:app_loja_digital/services/pedido_pelo_servidor.dart';
import 'package:app_loja_digital/services/shipping_quote_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// Relê os produtos do carrinho (por id); `null` = não existe mais.
typedef LerProdutos = Future<Map<String, Product?>> Function(Set<String> ids);

/// Lê do servidor, não do cache: sem rede, falha (e a tela deixa tentar de
/// novo) em vez de conferir com o estoque velho.
Future<Map<String, Product?>> lerProdutosDoServidor(Set<String> ids) async {
  final lidos = <String, Product?>{};
  await Future.wait(
    ids.map((id) async {
      final doc = await Tenant.col(
        'products',
      ).doc(id).get(const GetOptions(source: Source.server));
      lidos[id] = doc.exists ? Product.fromDocument(doc) : null;
    }),
  ).timeout(const Duration(seconds: 10));
  return lidos;
}

void abrirNoWhatsapp(String url) {
  launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}

/// Abre "Falta o pagamento" no lugar do carrinho, do endereço e da entrega.
void abrirPagamentoDoPedido(BuildContext context, String orderId) {
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute<void>(
      builder: (_) => PagamentoPixScreen(orderId: orderId),
    ),
    (r) => r.isFirst,
  );
}

/// Tela "Entrega": endereço, forma de receber e resumo. Loja com Pix
/// liberado (L24): o pedido nasce no servidor (`criarPedido`) e abre "Falta
/// o pagamento". Sem Pix liberado (L34): o pedido vai pelo WhatsApp da
/// unidade, sem gravar nada.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({
    super.key,
    this.lerProdutos = lerProdutosDoServidor,
    this.abrir = abrirNoWhatsapp,
    this.criador,
    this.abrirPagamento = abrirPagamentoDoPedido,
  });

  final LerProdutos lerProdutos;
  final void Function(String url) abrir;

  /// `null`: a função `criarPedido` de verdade.
  final CriadorDePedido? criador;
  final void Function(BuildContext context, String orderId) abrirPagamento;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  /// Estimativa do motoboy (distância loja → cliente), por unidade+CEP.
  num? _uberEstimate;
  String? _uberKey;

  void _estimateUber(Store location, String cep) {
    final key = '${location.id}|$cep';
    if (!location.offersUber || key == _uberKey) return;
    _uberKey = key;
    ShippingQuoteService.estimateUber(location, cep).then((value) {
      if (!mounted || _uberKey != key) return;
      setState(() => _uberEstimate = value);
      final cart = context.read<CartManager>();
      final chosen = cart.deliveryOption;
      if (chosen?.method == DeliveryMethods.uber) {
        cart.selectDeliveryOption(
          DeliveryOption.forLocation(
            location,
            null,
            uberEstimate: value,
          ).firstWhere((o) => o.method == DeliveryMethods.uber),
        );
      }
    });
  }

  /// Opções que a unidade que atende o pedido oferece para o endereço.
  /// Recalculadas quando unidades/áreas terminam de carregar ou mudam.
  List<DeliveryOption> _options(BuildContext context) {
    final cart = context.watch<CartManager>();
    final stores = context.watch<StoresManager>();
    final zones = context.watch<DeliveryZonesManager>();
    final address = cart.address;
    if (address == null) return [];
    final locationId =
        cart.items.isEmpty
            ? stores.currentLocationId
            : cart.items.first.locationId;
    final location = stores.locationById(locationId);
    if (location == null) return [];
    final zone = zones.zoneFor(address, stores, locationId: locationId);
    // Pix direto: o servidor cobra o motoboy pela taxa da unidade
    // (`uberFee`); a estimativa pela distância não entra no total.
    if (context.watch<TenantManager>().recebePix) {
      return DeliveryOption.forLocation(location, zone);
    }
    _estimateUber(location, address.zipCode);
    return DeliveryOption.forLocation(
      location,
      zone,
      uberEstimate: _uberEstimate,
    );
  }

  late final CriadorDePedido _criador =
      widget.criador ?? CriadorDePedidoNoServidor();

  final TentativaDeCompra _tentativa = TentativaDeCompra();

  Future<void> _fazerPedidoPix(PedidoDaUnidade pedido) async {
    final cart = context.read<CartManager>();
    final opcao = cart.deliveryOption;
    if (opcao == null) {
      throw const RecusaDoPedido('sem_entrega', textoEscolhaAEntrega);
    }
    final dia = opcao.zone == null ? null : cart.selectedDeliveryDate;
    final chave = _tentativa.chavePara(
      [
        chaveDoCarrinho(cart.items),
        cart.address?.toString(),
        opcao.method,
        opcao.zone?.id,
        dia?.toIso8601String(),
        pedido.centavosTotal,
      ].join('#'),
    );
    final criado = await _criador.criar(
      dadosDoPedido(
        storeId: Tenant.storeId,
        itens: [
          for (final cp in cart.items)
            if (cp.locationId == pedido.unidadeId) cp,
        ],
        entrega: opcao,
        endereco: cart.address,
        diaPreferido: dia,
        totalEmCentavos: pedido.centavosTotal,
        chaveDaTentativa: chave,
      ),
    );
    _tentativa.concluir();
    if (mounted) widget.abrirPagamento(context, criado.orderId);
    // O pedido já existe: limpar o carrinho que falhe não é erro de pedido.
    await cart.tirarDaUnidade(pedido.unidadeId);
  }

  /// Relê os produtos e compara com o carrinho. Passar a usar o preço atual
  /// fica no `aplicar`, que o FimDaCompra só chama se esta conferência
  /// ainda é a da vez.
  Future<Conferencia> _conferir() async {
    final cart = context.read<CartManager>();
    final itens = List.of(cart.items);
    final lidos = await widget.lerProdutos({
      for (final cp in itens) cp.productId,
    });
    return Conferencia(
      conferirEstoque(itens, lidos),
      aplicar: () => cart.atualizarProdutos(lidos),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartManager>();
    final stores = context.watch<StoresManager>();
    final tenant = context.watch<TenantManager>();
    final loja =
        tenant.store?.name.isNotEmpty == true
            ? tenant.store!.name
            : context.watch<ThemeManager>().storeName;
    final pedidos = dividirPorUnidade(
      itens: cart.items,
      unidades: stores.locations,
      entrega: cart.deliveryOption,
      endereco: cart.address,
      diaPreferido: cart.selectedDeliveryDate,
    );

    return CheckoutView(
      endereco: cart.address?.toString(),
      opcoes: _options(context),
      escolhida: cart.deliveryOption,
      onEscolher: cart.selectDeliveryOption,
      diaEscolhido: cart.selectedDeliveryDate,
      onDia: cart.setSelectedDeliveryDate,
      resumo: ResumoDoPedido(
        loja: loja,
        pedidos: pedidos,
        entregaEscolhida: cart.isDeliveryChosen,
        pix: tenant.recebePix,
      ),
      fim: FimDaCompra(
        loja: loja,
        pedidos: pedidos,
        variasUnidades: stores.isMultiLocation,
        podeVender: tenant.canSell,
        entregaEscolhida: cart.isDeliveryChosen,
        chave: chaveDoCarrinho(cart.items),
        conferir: _conferir,
        abrir: widget.abrir,
        fazerPedidoPix: tenant.recebePix ? _fazerPedidoPix : null,
      ),
    );
  }
}

/// O corpo da tela, sem provider nem banco (montado também nos testes).
class CheckoutView extends StatelessWidget {
  const CheckoutView({
    super.key,
    required this.endereco,
    required this.opcoes,
    required this.escolhida,
    required this.onEscolher,
    required this.diaEscolhido,
    required this.onDia,
    required this.resumo,
    required this.fim,
  });

  final String? endereco;
  final List<DeliveryOption> opcoes;
  final DeliveryOption? escolhida;
  final ValueChanged<DeliveryOption> onEscolher;
  final DateTime? diaEscolhido;
  final ValueChanged<DateTime> onDia;
  final Widget resumo;
  final Widget fim;

  @override
  Widget build(BuildContext context) {
    final zona = escolhida?.zone;
    return Scaffold(
      appBar: AppBar(title: const Text('Entrega'), centerTitle: true),
      body: ListView(
        children: <Widget>[
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'Seu endereço',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  Text(endereco ?? '—'),
                ],
              ),
            ),
          ),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Text(
                      'Como você quer receber?',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  if (opcoes.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'A loja ainda não configurou formas de '
                        'entrega para este endereço.',
                      ),
                    ),
                  for (final option in opcoes)
                    _OptionTile(
                      option: option,
                      selected: escolhida?.method == option.method,
                      onTap: () => onEscolher(option),
                    ),
                  if (zona != null)
                    _PreferredDate(
                      dates: zona.nextDates(count: 4),
                      chosen: diaEscolhido,
                      onDia: onDia,
                    ),
                ],
              ),
            ),
          ),
          resumo,
          fim,
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final DeliveryOption option;
  final bool selected;
  final VoidCallback onTap;

  IconData get _icon {
    switch (option.method) {
      case DeliveryMethods.ownDelivery:
        return Icons.local_shipping;
      case DeliveryMethods.pickup:
        return Icons.storefront;
      case DeliveryMethods.uber:
        return Icons.sports_motorsports;
      default:
        return Icons.markunread_mailbox;
    }
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).primaryColor;
    return ListTile(
      onTap: onTap,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        color: selected ? primaryColor : Colors.grey,
      ),
      title: Row(
        children: <Widget>[
          Icon(_icon, size: 18, color: primaryColor),
          const SizedBox(width: 6),
          Expanded(child: Text(option.title)),
        ],
      ),
      subtitle: Text(option.detail),
      trailing: Text(
        rotuloDaEntrega(option.method, option.fee),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Entrega da loja: o cliente indica o dia preferido; a loja confirma a
/// data final (ou propõe outra) depois.
class _PreferredDate extends StatelessWidget {
  const _PreferredDate({
    required this.dates,
    required this.chosen,
    required this.onDia,
  });

  final List<DateTime> dates;
  final DateTime? chosen;
  final ValueChanged<DateTime> onDia;

  bool _same(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text('Dia preferido (a loja confirma):'),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: <Widget>[
              for (final d in dates)
                ChoiceChip(
                  label: Text(diaCurto(d)),
                  selected: chosen != null && _same(chosen!, d),
                  onSelected: (_) => onDia(d),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
