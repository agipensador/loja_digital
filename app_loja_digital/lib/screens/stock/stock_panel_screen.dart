import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/models/product_manager.dart';
import 'package:app_loja_digital/models/stores_manager.dart';
import 'package:app_loja_digital/models/tenant_manager.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:app_loja_digital/screens/stock/cartao_de_estoque.dart';
import 'package:app_loja_digital/services/estoque_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

enum _StockFilter { all, low, out }

class StockPanelScreen extends StatefulWidget {
  const StockPanelScreen({super.key, this.initialLocationId, this.gravador});

  /// Abre direto numa unidade (ex.: vindo do alerta de estoque baixo).
  final String? initialLocationId;

  /// Banco do estoque; o teste passa um falso.
  final GravadorDeEstoque? gravador;

  @override
  State<StockPanelScreen> createState() => _StockPanelScreenState();
}

class _StockPanelScreenState extends State<StockPanelScreen> {
  _StockFilter _filter = _StockFilter.all;
  late String? _locationId = widget.initialLocationId;
  late final GravadorDeEstoque _gravador =
      widget.gravador ?? EstoqueFirestore();

  /// Quem fez um movimento: "Você", o nome na equipe (o dono vê a lista)
  /// ou "Equipe".
  String _nomeDe(String uid) {
    if (uid.isEmpty) return 'Equipe';
    if (uid == context.read<UserManager>().user?.id) return 'Você';
    for (final s in context.read<TenantManager>().staff) {
      if (s.uid == uid && s.name.isNotEmpty) return s.name;
    }
    return 'Equipe';
  }

  @override
  Widget build(BuildContext context) {
    final stores = context.watch<StoresManager>();
    final allowed = context.watch<UserManager>().allowedLocations(stores);
    if (allowed.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Controle de estoque')),
        body: const Center(child: Text('Sem acesso a nenhuma unidade.')),
      );
    }
    final locationId =
        allowed.any((l) => l.id == _locationId)
            ? _locationId!
            : allowed.first.id!;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Estoque'),
        centerTitle: true,
        actions: <Widget>[
          IconButton(
            tooltip: 'Fornecedores',
            icon: const Icon(Icons.contacts),
            onPressed: () => Navigator.of(context).pushNamed('/suppliers'),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            icon: const Icon(Icons.chat),
            label: const Text('Pedir reposição'),
            onPressed:
                () => Navigator.of(
                  context,
                ).pushNamed('/restock', arguments: locationId),
          ),
        ],
      ),
      body: Consumer<ProductManager>(
        builder: (_, productManager, __) {
          final all = productManager.allProducts;
          final low = all.where((p) => p.isLowStockAt(locationId)).toList();
          final out = all.where((p) => !p.hasStockAt(locationId)).toList();

          List<Product> visible;
          switch (_filter) {
            case _StockFilter.low:
              visible = low;
              break;
            case _StockFilter.out:
              visible = out;
              break;
            case _StockFilter.all:
              visible = List.of(all);
          }
          // Menor estoque primeiro: o que está acabando aparece no topo.
          visible.sort(
            (a, b) => a.stockAt(locationId).compareTo(b.stockAt(locationId)),
          );

          return Column(
            children: <Widget>[
              if (allowed.length > 1)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: DropdownButtonFormField<String>(
                    initialValue: locationId,
                    decoration: const InputDecoration(
                      labelText: 'Unidade',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items:
                        allowed
                            .map(
                              (l) => DropdownMenuItem(
                                value: l.id,
                                child: Text(l.name),
                              ),
                            )
                            .toList(),
                    onChanged: (v) => setState(() => _locationId = v),
                  ),
                ),
              _Summary(
                total: all.length,
                low: low.length,
                out: out.length,
                filter: _filter,
                onFilter: (f) => setState(() => _filter = f),
              ),
              Expanded(
                child:
                    visible.isEmpty
                        ? const Center(child: Text('Nenhum produto aqui.'))
                        : ListView.builder(
                          itemCount: visible.length,
                          // A lista reordena a cada mudança (menor estoque
                          // primeiro): achar o cartão pela chave mantém o
                          // mesmo cartão (aberto) quando ele muda de lugar.
                          findChildIndexCallback: (chave) {
                            final i = visible.indexWhere(
                              (p) => ValueKey(p.id) == chave,
                            );
                            return i < 0 ? null : i;
                          },
                          itemBuilder:
                              (_, i) => CartaoDeEstoque(
                                key: ValueKey(visible[i].id),
                                produto: visible[i],
                                locationId: locationId,
                                gravador: _gravador,
                                nomeDe: _nomeDe,
                                aoMudar: () {
                                  if (mounted) setState(() {});
                                },
                              ),
                        ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.total,
    required this.low,
    required this.out,
    required this.filter,
    required this.onFilter,
  });

  final int total;
  final int low;
  final int out;
  final _StockFilter filter;
  final ValueChanged<_StockFilter> onFilter;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).primaryColor.withAlpha(15),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: <Widget>[
          _Chip(
            'Todos',
            total,
            Colors.blueGrey,
            filter == _StockFilter.all,
            () => onFilter(_StockFilter.all),
          ),
          const SizedBox(width: 8),
          _Chip(
            'Estoque baixo',
            low,
            Colors.orange,
            filter == _StockFilter.low,
            () => onFilter(_StockFilter.low),
          ),
          const SizedBox(width: 8),
          _Chip(
            'Esgotado',
            out,
            Colors.red,
            filter == _StockFilter.out,
            () => onFilter(_StockFilter.out),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, this.count, this.color, this.selected, this.onTap);
  final String label;
  final int count;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? color : color.withAlpha(30),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            children: <Widget>[
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: selected ? Colors.white : color,
                ),
              ),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  color: selected ? Colors.white : color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
