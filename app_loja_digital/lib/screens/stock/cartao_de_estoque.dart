import 'package:app_loja_digital/common/store_image.dart';
import 'package:app_loja_digital/helpers/br_format.dart';
import 'package:app_loja_digital/models/item_size.dart';
import 'package:app_loja_digital/models/mudanca_de_estoque.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/screens/stock/historico_de_estoque.dart';
import 'package:app_loja_digital/services/estoque_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Quanto tempo o "Desfazer" fica na tela.
const tempoDoDesfazer = Duration(seconds: 5);

String _nomeDe(ItemSize s) => s.name.isEmpty ? 'Único' : s.name;

/// Grava uma mudança e mostra o resultado com "Desfazer" por 5 segundos.
///
/// Não depende do cartão: o painel reordena a lista a cada mudança (menor
/// estoque primeiro) e o cartão pode ser refeito antes do toque no
/// "Desfazer" (revisão da L39). Tudo o que o desfazer precisa (produto,
/// variante, unidade, motivo e a diferença) fica guardado aqui, e não é
/// lido da tela na hora do toque.
Future<void> gravarMudancaDeEstoque({
  required ScaffoldMessengerState mensageiro,
  required GravadorDeEstoque gravador,
  required String produtoId,
  required ItemSize tamanho,
  required String locationId,
  required MotivoDeEstoque motivo,
  int? soma,
  int? fixar,
  required VoidCallback aoMudar,
  bool desfazendo = false,
}) async {
  final MudancaFeita feita;
  try {
    feita = await gravador.mudar(
      produtoId,
      variante: tamanho.name,
      locationId: locationId,
      motivo: motivo,
      soma: soma,
      fixar: fixar,
    );
  } on RecusaDoEstoque catch (r) {
    mensageiro.hideCurrentSnackBar();
    mensageiro.showSnackBar(SnackBar(content: Text(r.mensagem)));
    return;
  }
  // O número do banco, não o da tela: pode ter vindo mudança de outro.
  tamanho.stockByLocation[locationId] = feita.depois;
  aoMudar();
  final d = feita.diferenca;
  final sinal = d > 0 ? '+$d' : '$d';
  mensageiro.hideCurrentSnackBar();
  mensageiro.showSnackBar(
    SnackBar(
      duration: tempoDoDesfazer,
      // Com botão, o SnackBar fica para sempre por padrão; o "Desfazer"
      // vale só por 5 segundos.
      persist: false,
      content: Text(
        desfazendo
            ? 'Desfeito: ${_nomeDe(tamanho)} fica com ${feita.depois}.'
            : '${motivo.rotulo} ($sinal): ${_nomeDe(tamanho)} '
                'fica com ${feita.depois}.',
      ),
      action:
          desfazendo || d == 0
              ? null
              : SnackBarAction(
                label: 'Desfazer',
                onPressed:
                    () => gravarMudancaDeEstoque(
                      mensageiro: mensageiro,
                      gravador: gravador,
                      produtoId: produtoId,
                      tamanho: tamanho,
                      locationId: feita.locationId,
                      motivo: motivo,
                      soma: -d,
                      aoMudar: aoMudar,
                      desfazendo: true,
                    ),
              ),
    ),
  );
}

/// Um produto no painel de estoque (L39): em cada variante, "Entrada",
/// "Venda" (no balcão) e "Mais" (Perda e Correção). Cada mudança vai ao
/// banco por [gravador], que soma a diferença ao número de lá; "Desfazer"
/// grava o contrário. O alerta de estoque baixo continua igual.
class CartaoDeEstoque extends StatefulWidget {
  const CartaoDeEstoque({
    super.key,
    required this.produto,
    required this.locationId,
    required this.gravador,
    required this.nomeDe,
    required this.aoMudar,
    this.mudarAlerta,
  });

  final Product produto;
  final String locationId;
  final GravadorDeEstoque gravador;

  /// Nome de quem fez um movimento (uid → "Você", nome da equipe...).
  final String Function(String uid) nomeDe;

  /// Avisa a tela de fora (contagens e ordem).
  final VoidCallback aoMudar;

  /// Grava o limite do alerta; padrão: `Product.setLowStockThreshold`.
  final Future<void> Function(int valor)? mudarAlerta;

  @override
  State<CartaoDeEstoque> createState() => _CartaoDeEstoqueState();
}

class _CartaoDeEstoqueState extends State<CartaoDeEstoque> {
  Product get p => widget.produto;
  String get loc => widget.locationId;
  bool _gravando = false;

  String _nomeDaVariante(ItemSize s) => s.name.isEmpty ? 'Único' : s.name;

  Future<void> _mudar(
    ItemSize tamanho,
    MotivoDeEstoque motivo, {
    int? soma,
    int? fixar,
  }) async {
    if (_gravando || p.id == null) return;
    setState(() => _gravando = true);
    try {
      await gravarMudancaDeEstoque(
        mensageiro: ScaffoldMessenger.of(context),
        gravador: widget.gravador,
        produtoId: p.id!,
        tamanho: tamanho,
        locationId: loc,
        motivo: motivo,
        soma: soma,
        fixar: fixar,
        aoMudar: widget.aoMudar,
      );
    } finally {
      if (mounted) setState(() => _gravando = false);
    }
  }

  Future<void> _pedirQuantidade(
    ItemSize tamanho,
    MotivoDeEstoque motivo,
  ) async {
    final correcao = motivo == MotivoDeEstoque.correcao;
    final atual = tamanho.stockAt(loc);
    final n = await showDialog<int>(
      context: context,
      builder:
          (_) => _DialogoDeQuantidade(
            titulo: '${motivo.rotulo} · ${_nomeDaVariante(tamanho)}',
            rotulo: correcao ? 'Número certo em estoque' : 'Quantidade',
            ajuda: 'Hoje: $atual',
            inicial: correcao ? '$atual' : '1',
            aceitaZero: correcao,
          ),
    );
    if (n == null || !mounted) return;
    switch (motivo) {
      case MotivoDeEstoque.entrada:
        await _mudar(tamanho, motivo, soma: n);
      case MotivoDeEstoque.correcao:
        await _mudar(tamanho, motivo, fixar: n);
      default:
        await _mudar(tamanho, motivo, soma: -n);
    }
  }

  Future<void> _mudarAlerta(int delta) async {
    final valor = p.lowStockThreshold + delta;
    final gravar = widget.mudarAlerta ?? p.setLowStockThreshold;
    await gravar(valor < 0 ? 0 : valor);
    if (widget.mudarAlerta != null) p.lowStockThreshold = valor < 0 ? 0 : valor;
    if (!mounted) return;
    setState(() {});
    widget.aoMudar();
  }

  void _abrirHistorico() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => HistoricoDeEstoque(
              produto: p,
              gravador: widget.gravador,
              nomeDe: widget.nomeDe,
            ),
      ),
    );
  }

  Widget _etiqueta() {
    if (!p.hasStockAt(loc)) return const _Etiqueta('Esgotado', Colors.red);
    if (p.isLowStockAt(loc)) {
      return const _Etiqueta('Estoque baixo', Colors.orange);
    }
    return const _Etiqueta('OK', Colors.green);
  }

  @override
  Widget build(BuildContext context) {
    final cor = Theme.of(context).primaryColor;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: ExpansionTile(
        leading: SizedBox(
          width: 44,
          height: 44,
          child: StoreImage(p.coverThumb),
        ),
        title: Text(p.name),
        // Wrap e não Row: em 360 px o total e a etiqueta não cabem lado a lado.
        subtitle: Wrap(
          spacing: 8,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[Text('Total: ${p.stockAt(loc)}'), _etiqueta()],
        ),
        children: <Widget>[
          for (final tamanho in p.sizes)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '${_nomeDaVariante(tamanho)} · ${Br.money(tamanho.price)}',
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                      Text(
                        '${tamanho.stockAt(loc)}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 4,
                    children: <Widget>[
                      TextButton.icon(
                        icon: const Icon(Icons.add_circle_outline),
                        label: const Text('Entrada'),
                        style: TextButton.styleFrom(foregroundColor: cor),
                        onPressed:
                            _gravando
                                ? null
                                : () => _pedirQuantidade(
                                  tamanho,
                                  MotivoDeEstoque.entrada,
                                ),
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.point_of_sale),
                        label: const Text('Venda no balcão'),
                        onPressed:
                            _gravando
                                ? null
                                : () => _pedirQuantidade(
                                  tamanho,
                                  MotivoDeEstoque.vendaBalcao,
                                ),
                      ),
                      PopupMenuButton<MotivoDeEstoque>(
                        enabled: !_gravando,
                        tooltip: 'Mais',
                        onSelected: (m) => _pedirQuantidade(tamanho, m),
                        itemBuilder:
                            (_) => const [
                              PopupMenuItem(
                                value: MotivoDeEstoque.perda,
                                child: Text('Perda'),
                              ),
                              PopupMenuItem(
                                value: MotivoDeEstoque.correcao,
                                child: Text('Correção'),
                              ),
                            ],
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 12,
                          ),
                          child: Text('Mais'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            child: Row(
              children: <Widget>[
                const Expanded(child: Text('Alertar quando o total ficar ≤')),
                IconButton(
                  tooltip: 'Diminuir o alerta',
                  icon: const Icon(Icons.remove),
                  onPressed: () => _mudarAlerta(-1),
                ),
                Text(
                  '${p.lowStockThreshold}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  tooltip: 'Aumentar o alerta',
                  icon: const Icon(Icons.add),
                  onPressed: () => _mudarAlerta(1),
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: TextButton.icon(
                icon: const Icon(Icons.history),
                label: const Text('Histórico'),
                onPressed: _abrirHistorico,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DialogoDeQuantidade extends StatefulWidget {
  const _DialogoDeQuantidade({
    required this.titulo,
    required this.rotulo,
    required this.ajuda,
    required this.inicial,
    required this.aceitaZero,
  });

  final String titulo;
  final String rotulo;
  final String ajuda;
  final String inicial;
  final bool aceitaZero;

  @override
  State<_DialogoDeQuantidade> createState() => _DialogoDeQuantidadeState();
}

class _DialogoDeQuantidadeState extends State<_DialogoDeQuantidade> {
  late final TextEditingController _campo = TextEditingController(
    text: widget.inicial,
  );
  String? _erro;

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  void _confirmar() {
    final n = int.tryParse(_campo.text.trim());
    final minimo = widget.aceitaZero ? 0 : 1;
    if (n == null || n < minimo) {
      setState(
        () =>
            _erro =
                widget.aceitaZero
                    ? 'Digite um número, 0 ou mais.'
                    : 'Digite um número, 1 ou mais.',
      );
      return;
    }
    Navigator.of(context).pop(n);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.titulo),
      content: TextField(
        key: const ValueKey('quantidade'),
        controller: _campo,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: widget.rotulo,
          helperText: widget.ajuda,
          errorText: _erro,
        ),
        onSubmitted: (_) => _confirmar(),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _confirmar, child: const Text('Gravar')),
      ],
    );
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto, this.cor);
  final String texto;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: cor.withAlpha(40),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        texto,
        style: TextStyle(color: cor, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }
}
