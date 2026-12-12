import 'package:app_loja_digital/common/store_image.dart';
import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/helpers/br_format.dart';
import 'package:app_loja_digital/models/a2_offer.dart';
import 'package:app_loja_digital/models/a2_publish_manager.dart';
import 'package:app_loja_digital/models/conexao_a2.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/models/product_manager.dart';
import 'package:app_loja_digital/models/tenant_manager.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

class A2PublishScreen extends StatefulWidget {
  const A2PublishScreen({super.key, this.servico});

  /// Para teste; o padrão chama as funções da Loja.
  final ServicoConexaoA2? servico;

  @override
  State<A2PublishScreen> createState() => _A2PublishScreenState();
}

class _A2PublishScreenState extends State<A2PublishScreen> {
  late final ServicoConexaoA2 _servico = widget.servico ?? FirebaseConexaoA2();
  bool _ocupado = false;
  EstadoA2? _ultimoEstado;

  /// As ofertas são lidas uma vez (o gerente nasce com o app). Ao abrir já
  /// conectada, ou quando a loja passa a conectada (o painel pode ter
  /// desconectado e reconectado por trás), lê de novo.
  void _recarregarSeConectou(ConexaoA2 conexao) {
    final antes = _ultimoEstado;
    _ultimoEstado = conexao.estado;
    if (!conexao.conectada || antes == EstadoA2.conectada) return;
    final a2 = context.read<A2PublishManager>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) a2.recarregar();
    });
  }

  Future<void> _rodar(Future<String> Function() passo) async {
    setState(() => _ocupado = true);
    final aviso = ScaffoldMessenger.of(context);
    try {
      final frase = await passo();
      aviso.showSnackBar(SnackBar(content: Text(frase)));
    } on FalhaNaConexaoA2 catch (e) {
      aviso.showSnackBar(SnackBar(content: Text(e.frase)));
    } catch (_) {
      aviso.showSnackBar(
        const SnackBar(content: Text(FirebaseConexaoA2.frasePadrao)),
      );
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  void _pedir() => _rodar(() async {
    await _servico.pedir(Tenant.storeId);
    return 'Pedido enviado. A InfoRizz conecta a sua loja ao A2.';
  });

  Future<void> _desconectar() async {
    final sim = await showDialog<bool>(
      context: context,
      builder:
          (c) => AlertDialog(
            title: const Text('Desconectar do A2?'),
            content: const Text(
              'Os produtos publicados saem do app A2. Para voltar, é preciso '
              'pedir a conexão de novo.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(c).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(c).pop(true),
                child: const Text('Desconectar'),
              ),
            ],
          ),
    );
    if (sim != true || !mounted) return;
    final a2 = context.read<A2PublishManager>();
    await _rodar(() async {
      final n = await _servico.desconectar(Tenant.storeId);
      await a2.recarregar();
      return n == 0
          ? 'Loja desconectada do A2.'
          : 'Loja desconectada do A2. $n produto(s) saindo de lá.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final conexao =
        context.watch<TenantManager>().store?.conexaoA2 ?? const ConexaoA2();
    _recarregarSeConectou(conexao);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Publicar no A2'),
        centerTitle: true,
        actions: [
          if (conexao.conectada)
            PopupMenuButton<String>(
              enabled: !_ocupado,
              onSelected: (_) => _desconectar(),
              itemBuilder:
                  (_) => const [
                    PopupMenuItem(
                      value: 'desconectar',
                      child: Text('Desconectar do A2'),
                    ),
                  ],
            ),
        ],
      ),
      body:
          conexao.conectada
              ? const _ListaDeProdutos()
              : PainelDeConexaoA2(
                conexao: conexao,
                ocupado: _ocupado,
                onPedir: _pedir,
              ),
    );
  }
}

/// Loja ainda não conectada: pedir, ou esperar a InfoRizz (L11).
class PainelDeConexaoA2 extends StatelessWidget {
  const PainelDeConexaoA2({
    super.key,
    required this.conexao,
    required this.ocupado,
    required this.onPedir,
  });

  final ConexaoA2 conexao;
  final bool ocupado;
  final VoidCallback onPedir;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context).textTheme;
    final quando =
        conexao.em == null
            ? ''
            : ' em ${DateFormat('dd/MM/yyyy').format(conexao.em!)}';
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(Icons.favorite_border, size: 48),
        const SizedBox(height: 16),
        Text(
          'Seus produtos no app A2',
          style: tema.titleLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        if (conexao.estado == EstadoA2.pedido) ...[
          Text(
            'Pedido enviado$quando. A InfoRizz confere e conecta a sua loja '
            'ao A2. Depois disso, você escolhe aqui os produtos que vão para '
            'lá.',
            textAlign: TextAlign.center,
          ),
        ] else ...[
          Text(
            conexao.estado == EstadoA2.desconectada
                ? 'A loja foi desconectada do A2$quando. Para voltar, peça de '
                    'novo.'
                : 'O A2 é o app dos casais. Para mostrar seus produtos lá, a '
                    'InfoRizz conecta a sua loja. Cada produto passa pela '
                    'análise do A2 antes de aparecer.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: ocupado ? null : onPedir,
            child:
                ocupado
                    ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                    : const Text('Conectar ao A2'),
          ),
        ],
      ],
    );
  }
}

class _ListaDeProdutos extends StatelessWidget {
  const _ListaDeProdutos();

  Color _statusColor(A2Status s) {
    switch (s) {
      case A2Status.approved:
        return Colors.green;
      case A2Status.rejected:
        return Colors.red;
      case A2Status.pending:
        return Colors.orange;
    }
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).primaryColor;
    return Consumer2<A2PublishManager, ProductManager>(
      builder: (_, a2, productManager, __) {
        final products = productManager.allProducts;
        return Column(
          children: <Widget>[
            Container(
              width: double.infinity,
              color: primaryColor.withAlpha(20),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '${a2.count} de ${A2PublishManager.maxOffers} produtos publicados',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Escolha até 10 produtos para enviar ao app A2. '
                    'Cada envio entra "Em análise" — o A2 aprova ou rejeita '
                    'o que aparece lá. A loja continua independente.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: products.length,
                itemBuilder: (_, index) {
                  final Product product = products[index];
                  final bool published = a2.isPublished(product.id!);
                  final offer = a2.offerFor(product.id!);
                  final bool canToggleOn = published || a2.canPublishMore;

                  return ListTile(
                    leading:
                        product.images.isNotEmpty
                            ? SizedBox(
                              width: 48,
                              height: 48,
                              child: StoreImage(product.coverThumb),
                            )
                            : const Icon(Icons.image_not_supported),
                    title: Text(product.name),
                    subtitle:
                        published && offer != null
                            ? Row(
                              children: <Widget>[
                                Icon(
                                  Icons.circle,
                                  size: 10,
                                  color: _statusColor(offer.status),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  offer.statusLabel,
                                  style: TextStyle(
                                    color: _statusColor(offer.status),
                                  ),
                                ),
                              ],
                            )
                            : Text(Br.money(product.basePrice)),
                    trailing: Switch(
                      value: published,
                      onChanged:
                          canToggleOn
                              ? (v) {
                                if (v) {
                                  a2.publish(product);
                                } else {
                                  a2.unpublish(product.id!);
                                }
                              }
                              : null,
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
