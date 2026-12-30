import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/models/item_size.dart';
import 'package:app_loja_digital/models/mudanca_de_estoque.dart';
import 'package:app_loja_digital/models/order.dart';
import 'package:cloud_firestore/cloud_firestore.dart' hide Order;

// L25 (ficha `LOJA-pix-direto.md`, fatia 7): o painel confirma o Pix e
// cancela devolvendo o estoque, cada um numa transação só.

/// O pedido já não está como a tela mostrava (outro funcionário mexeu).
class PedidoJaMudou implements Exception {
  const PedidoJaMudou(this.frase);
  final String frase;
  @override
  String toString() => frase;
}

const String textoJaConfirmado = 'Este pagamento já foi confirmado.';
const String textoJaCancelado = 'Este pedido já foi cancelado.';
const String textoNaoAguardaPagamento =
    'Este pedido não está aguardando pagamento.';

/// Cancelar devolve o estoque, e a regra de `products` só deixa quem tem
/// estoque (ou editar produto) gravar nele.
const String textoCancelarPrecisaEstoque =
    'Para cancelar, é preciso a permissão de estoque. Peça ao dono da loja.';

/// Ordem no painel: aguardando pagamento primeiro (quem avisou "Já paguei"
/// no topo), depois o resto; dentro de cada grupo, o mais novo primeiro.
int grupoNoPainel(Status status, {required bool clienteAvisou}) {
  if (status != Status.pendingPayment) return 2;
  return clienteAvisou ? 0 : 1;
}

int compararNoPainel(Order a, Order b) {
  final ga = grupoNoPainel(
    a.status,
    clienteAvisou: a.pagamento?.clienteAvisouEm != null,
  );
  final gb = grupoNoPainel(
    b.status,
    clienteAvisou: b.pagamento?.clienteAvisouEm != null,
  );
  if (ga != gb) return ga.compareTo(gb);
  final da = a.date?.millisecondsSinceEpoch ?? 0;
  final db = b.date?.millisecondsSinceEpoch ?? 0;
  return db.compareTo(da);
}

/// Entra na soma do mês: nem cancelado nem aguardando pagamento.
bool contaNaSoma(Status status) =>
    status != Status.canceled && status != Status.pendingPayment;

/// O que gravar ao confirmar o Pix, conferindo o pedido lido na transação.
Map<String, Object> gravacaoDaConfirmacao(
  Map<String, dynamic>? pedido,
  String uid,
) {
  if (pedido == null) throw const PedidoJaMudou('Pedido não encontrado.');
  final status = pedido['status'];
  final pagamento = pedido['pagamento'];
  final situacao = pagamento is Map ? pagamento['situacao'] : null;
  if (situacao == 'confirmado') throw const PedidoJaMudou(textoJaConfirmado);
  if (status == Status.canceled.index) {
    throw const PedidoJaMudou(textoJaCancelado);
  }
  if (status != Status.pendingPayment.index || situacao != 'aguardando') {
    throw const PedidoJaMudou(textoNaoAguardaPagamento);
  }
  return <String, Object>{
    'status': Status.preparing.index,
    'pagamento.situacao': 'confirmado',
    'pagamento.confirmadoPor': uid,
    'pagamento.confirmadoEm': FieldValue.serverTimestamp(),
  };
}

/// Um item a devolver.
class ItemDevolvido {
  const ItemDevolvido(this.size, this.quantity, this.locationId);
  final String size;
  final int quantity;
  final String locationId;
}

/// Os itens do pedido agrupados por produto (um produto, uma gravação).
Map<String, List<ItemDevolvido>> itensPorProduto(
  List<Map<String, dynamic>> itens,
) {
  final porProduto = <String, List<ItemDevolvido>>{};
  for (final item in itens) {
    final pid = item['pid'];
    final size = item['size'];
    final quantity = item['quantity'];
    if (pid is! String || size is! String || quantity is! num) continue;
    if (quantity <= 0) continue;
    final locationId = item['locationId'];
    porProduto
        .putIfAbsent(pid, () => <ItemDevolvido>[])
        .add(
          ItemDevolvido(
            size,
            quantity.toInt(),
            locationId is String && locationId.isNotEmpty
                ? locationId
                : kDefaultLocationId,
          ),
        );
  }
  return porProduto;
}

/// `sizes` do produto com o estoque devolvido. Tamanho que sumiu do
/// produto é pulado.
List<Map<String, dynamic>> sizesComDevolucao(
  Map<String, dynamic> produto,
  List<ItemDevolvido> itens,
) {
  final sizes = List<Map<String, dynamic>>.from(
    (produto['sizes'] as List<dynamic>? ?? const []).map(
      (e) => Map<String, dynamic>.from(e as Map),
    ),
  );
  for (final item in itens) {
    for (var i = 0; i < sizes.length; i++) {
      if (sizes[i]['name'] != item.size) continue;
      final s = ItemSize.fromMap(sizes[i]);
      s.setStockAt(item.locationId, s.stockAt(item.locationId) + item.quantity);
      sizes[i] = s.toMap();
      break;
    }
  }
  return sizes;
}

/// Confirma o Pix: status 1, situação "confirmado", quem e quando.
Future<void> confirmarPagamentoNoBanco(String orderId, String uid) {
  final ref = Tenant.col('orders').doc(orderId);
  return FirebaseFirestore.instance.runTransaction((tx) async {
    final snap = await tx.get(ref);
    tx.update(ref, gravacaoDaConfirmacao(snap.data(), uid));
  });
}

/// Cancela e devolve o estoque de todos os itens, numa transação só.
/// Produto apagado depois do pedido é pulado.
Future<void> cancelarPedidoNoBanco(String orderId) {
  final ref = Tenant.col('orders').doc(orderId);
  return FirebaseFirestore.instance.runTransaction((tx) async {
    final snap = await tx.get(ref);
    final pedido = snap.data();
    if (pedido == null) throw const PedidoJaMudou('Pedido não encontrado.');
    if (pedido['status'] == Status.canceled.index) {
      throw const PedidoJaMudou(textoJaCancelado);
    }
    final itens = List<Map<String, dynamic>>.from(
      (pedido['items'] as List<dynamic>? ?? const []).map(
        (e) => Map<String, dynamic>.from(e as Map),
      ),
    );
    final porProduto = itensPorProduto(itens);
    // Transação: todas as leituras antes de qualquer gravação.
    final produtos = <String, DocumentSnapshot<Map<String, dynamic>>>{};
    for (final pid in porProduto.keys) {
      produtos[pid] = await tx.get(Tenant.col('products').doc(pid));
    }
    for (final entrada in porProduto.entries) {
      final produto = produtos[entrada.key]!;
      final dados = produto.data();
      if (!produto.exists || dados == null) continue;
      tx.update(produto.reference, {
        'sizes': sizesComDevolucao(dados, entrada.value),
        'updatedAt': FieldValue.serverTimestamp(),
        'mudanca': novaMudanca(MotivoDeEstoque.cancelamento),
      });
    }
    tx.update(ref, {'status': Status.canceled.index});
  });
}

/// "vence em 3 h", "vence em 40 min" ou "prazo vencido".
String textoDoPrazo(DateTime venceEm, DateTime agora) {
  final falta = venceEm.difference(agora);
  if (falta <= Duration.zero) return 'prazo vencido';
  if (falta.inHours >= 1) return 'vence em ${falta.inHours} h';
  final min = falta.inMinutes < 1 ? 1 : falta.inMinutes;
  return 'vence em $min min';
}
