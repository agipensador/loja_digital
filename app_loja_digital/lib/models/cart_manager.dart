import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/models/address.dart';
import 'package:app_loja_digital/models/cadastro_na_loja.dart';
import 'package:app_loja_digital/models/cart_product.dart';
import 'package:app_loja_digital/models/delivery_option.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:app_loja_digital/services/banco_do_cadastro.dart';
import 'package:app_loja_digital/services/pedido_pelo_servidor.dart'
    show TentativaDeCompra;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Onde as linhas do carrinho ficam gravadas: `stores/{loja}/customers/
/// {uid}/cart` no Firestore; um falso nos testes.
abstract class LinhasDoCarrinho {
  Future<List<CartProduct>> ler(String loja, String uid);

  /// Grava a linha nova e devolve o id do documento.
  Future<String> criar(String loja, String uid, Map<String, dynamic> linha);
  Future<void> mudarQuantidade(String loja, String uid, String id, int qtd);
  Future<void> apagar(String loja, String uid, String id);
}

class LinhasNoFirestore implements LinhasDoCarrinho {
  const LinhasNoFirestore();

  CollectionReference<Map<String, dynamic>> _cart(String loja, String uid) =>
      colecaoDoCliente(loja, uid, 'cart');

  @override
  Future<List<CartProduct>> ler(String loja, String uid) async {
    final snap = await _cart(loja, uid).get();
    return snap.docs.map((d) => CartProduct.fromDocument(d)).toList();
  }

  @override
  Future<String> criar(
    String loja,
    String uid,
    Map<String, dynamic> linha,
  ) async => (await _cart(loja, uid).add(linha)).id;

  @override
  Future<void> mudarQuantidade(String loja, String uid, String id, int qtd) =>
      _cart(loja, uid).doc(id).update({'quantity': qtd});

  @override
  Future<void> apagar(String loja, String uid, String id) =>
      _cart(loja, uid).doc(id).delete();
}

class CartManager extends ChangeNotifier {
  CartManager({LinhasDoCarrinho linhas = const LinhasNoFirestore()})
    : _linhas = linhas;

  final LinhasDoCarrinho _linhas;

  final List<CartProduct> items = [];

  String? _userId;
  String? get userId => _userId;

  /// Conta e loja do carrinho na tela (L31): cada troca joga fora as
  /// respostas atrasadas da anterior.
  final ContaDaVez _conta = ContaDaVez();

  Address? address;
  Address? get deliveryAddress => address;

  /// Forma de receber escolhida pelo cliente no checkout (retirada, entrega
  /// da loja, Uber, Correios). A loja pode propor outra depois.
  DeliveryOption? deliveryOption;

  num get deliveryPrice => deliveryOption?.fee ?? 0;

  /// Data preferida pelo cliente (entrega própria); a loja define a final.
  DateTime? selectedDeliveryDate;

  void selectDeliveryOption(DeliveryOption? option) {
    deliveryOption = option;
    final dates = option?.zone?.nextDates(count: 1) ?? [];
    selectedDeliveryDate = dates.isEmpty ? null : dates.first;
    notifyListeners();
  }

  /// A mesma forma de entrega com a taxa ou a área de agora (a loja mudou
  /// enquanto o cliente estava na tela). O dia escolhido fica, se ainda há
  /// área.
  void trocarEntregaMantendoODia(DeliveryOption option) {
    deliveryOption = option;
    if (option.zone == null) {
      selectedDeliveryDate = null;
    } else if (selectedDeliveryDate == null) {
      final dates = option.zone!.nextDates(count: 1);
      selectedDeliveryDate = dates.isEmpty ? null : dates.first;
    }
    notifyListeners();
  }

  /// Chave da compra em andamento (L24): sobrevive a sair da tela Entrega e
  /// voltar; troca de conta ou de loja começa outra.
  final TentativaDeCompra tentativa = TentativaDeCompra();

  void setSelectedDeliveryDate(DateTime date) {
    selectedDeliveryDate = date;
    notifyListeners();
  }

  /// Chamado pelo ChangeNotifierProxyProvider a cada aviso do UserManager.
  /// Só recarrega quando muda a conta ou a loja (L31): o carrinho é de cada
  /// loja, em `stores/{loja}/customers/{uid}/cart`.
  CartManager updateUser(UserManager userManager) {
    trocarConta(userManager.user?.id);
    return this;
  }

  /// Carrega o carrinho de [uid] nesta loja (ou esvazia, sem conta).
  void trocarConta(String? uid) {
    if (!_conta.trocar(uid, Tenant.storeId)) return;

    _userId = uid;
    tentativa.concluir();
    items.clear();
    address = null;
    deliveryOption = null;
    selectedDeliveryDate = null;

    if (_userId != null) {
      _loadCartItems(_conta.vez);
    } else {
      notifyListeners();
    }
  }

  Future<void> _loadCartItems(int vez) async {
    try {
      final lidas = await _linhas.ler(Tenant.storeId, _userId!);
      // Trocou de conta enquanto lia: este carrinho é da anterior.
      if (!_conta.valeAinda(vez)) return;
      items
        ..clear()
        ..addAll(lidas);
      notifyListeners();
    } catch (e) {
      debugPrint('Erro ao carregar o carrinho: $e');
    }
  }

  double get productsPrice {
    double total = 0.0;
    for (final cp in items) {
      total += (cp.unitPrice * cp.quantity);
    }
    return total;
  }

  num get subtotalPrice => productsPrice;

  num get totalPrice => productsPrice + deliveryPrice;

  bool get isCartValid {
    if (items.isEmpty) return false;
    // todos os itens precisam de tamanho selecionado e estoque suficiente
    for (final cp in items) {
      if (!cp.hasStock) return false;
    }
    return true;
  }

  bool get isAddressValid => address != null;

  bool get isDeliveryChosen => deliveryOption != null;

  // ---------------------------------------------------------------------------
  // Endereço / entrega
  // ---------------------------------------------------------------------------

  /// Novo endereço invalida a forma de entrega (as opções dependem dele).
  void setAddress(Address value) {
    address = value;
    selectDeliveryOption(null);
  }

  void removeAddress() {
    address = null;
    selectDeliveryOption(null);
  }

  /// Põe o produto no carrinho. A linha nova entra na tela na hora, antes de
  /// a gravação voltar: um segundo toque (rede lenta) soma nela em vez de
  /// criar outra igual. Quando o documento nasce, grava a quantidade que a
  /// linha tem agora (nenhum toque se perde); se a gravação falhar, a linha
  /// sai da tela (não fica item fantasma) e devolve `false`.
  Future<bool> addToCart(Product product, {required String locationId}) async {
    final uid = _userId;
    if (uid == null) {
      throw StateError('Usuário não logado');
    }
    final loja = Tenant.storeId;

    for (final existing in items) {
      if (!existing.stackable(product, locationId)) continue;
      existing.increment();
      notifyListeners();
      // Linha ainda nascendo: a quantidade vai quando o documento existir.
      if (existing.id == null) return true;
      try {
        await _linhas.mudarQuantidade(
          loja,
          uid,
          existing.id!,
          existing.quantity,
        );
        return true;
      } catch (e) {
        // Não gravou: a tela volta à quantidade que está no banco.
        debugPrint('Erro ao mudar a quantidade no carrinho: $e');
        existing.decrement();
        notifyListeners();
        return false;
      }
    }

    final vez = _conta.vez;
    final nova = CartProduct.fromProduct(product, locationId: locationId);
    items.add(nova);
    notifyListeners();
    try {
      final id = await _linhas.criar(loja, uid, nova.toCartItemMap());
      if (!_conta.valeAinda(vez)) return false;
      nova.id = id;
      if (!items.contains(nova)) {
        // Tirada do carrinho enquanto nascia: apaga o documento também.
        await _linhas.apagar(loja, uid, id);
      } else if (nova.quantity != 1) {
        await _linhas.mudarQuantidade(loja, uid, id, nova.quantity);
      }
      return true;
    } catch (e) {
      debugPrint('Erro ao pôr no carrinho: $e');
      if (!_conta.valeAinda(vez)) return false;
      if (nova.id == null) {
        items.remove(nova);
      } else {
        // O documento nasceu com 1; a soma dos outros toques não gravou.
        nova.quantity = 1;
      }
      notifyListeners();
      return false;
    }
  }

  Future<void> increment(CartProduct cp) async {
    cp.increment();
    if (_userId != null && cp.id != null) {
      await _linhas.mudarQuantidade(
        Tenant.storeId,
        _userId!,
        cp.id!,
        cp.quantity,
      );
    }
    notifyListeners();
  }

  Future<void> decrement(CartProduct cp) async {
    cp.decrement();
    if (cp.quantity <= 0) {
      if (_userId != null && cp.id != null) {
        await _linhas.apagar(Tenant.storeId, _userId!, cp.id!);
      }
      items.remove(cp);
    } else {
      if (_userId != null && cp.id != null) {
        await _linhas.mudarQuantidade(
          Tenant.storeId,
          _userId!,
          cp.id!,
          cp.quantity,
        );
      }
    }
    notifyListeners();
  }

  /// Tira do carrinho os itens da unidade [locationId] (L24: o pedido dela
  /// já foi criado no servidor). Saem da tela na hora; se apagar no banco
  /// falhar, não é erro do pedido: devolve `false` e a linha volta na
  /// próxima carga do carrinho.
  Future<bool> tirarDaUnidade(String locationId) async {
    final uid = _userId;
    final saem = items.where((cp) => cp.locationId == locationId).toList();
    items.removeWhere((cp) => cp.locationId == locationId);
    notifyListeners();
    if (uid == null) return true;
    final loja = Tenant.storeId;
    try {
      await Future.wait([
        for (final cp in saem)
          if (cp.id != null) _linhas.apagar(loja, uid, cp.id!),
      ]);
      return true;
    } catch (e) {
      debugPrint('Pedido criado, mas o carrinho não limpou: $e');
      return false;
    }
  }

  /// Troca os produtos dos itens pelos relidos agora (L34: conferência do
  /// estoque antes de enviar). Assim a tela e a mensagem usam o preço atual.
  /// Produto que sumiu ([lidos] com `null`) fica como estava: a tela já
  /// avisou e segura o envio.
  void atualizarProdutos(Map<String, Product?> lidos) {
    for (final cp in items) {
      final agora = lidos[cp.productId];
      if (agora != null) cp.product = agora;
    }
    notifyListeners();
  }
}
