import 'package:app_loja_digital/helpers/br_format.dart';
import 'package:app_loja_digital/models/address.dart';
import 'package:app_loja_digital/models/cart_product.dart';
import 'package:app_loja_digital/models/delivery_option.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/models/store.dart';

// L34: sem pagamento no site, a compra termina no WhatsApp da unidade que
// atende os itens. Aqui só há funções puras (nada lê nem grava o banco): a
// divisão do carrinho por unidade, a mensagem e a conferência do estoque.
// A tela só mostra e abre o link.

/// Textos decididos na ficha `LOJA-armarinhos-da-ju.md`. Não mudar.
const String textoPagamentoDesligado =
    'O pagamento pelo site ainda não está ligado nesta loja.';
const String textoCarrinhoGuardado = 'Seu carrinho fica guardado.';
const String textoEnviarPeloWhatsapp = 'Enviar pedido pelo WhatsApp';
const String textoValoresAConfirmar = 'Valores a confirmar pela loja.';

/// Unidade que não deu as opções de entrega (pedido com duas unidades).
const String textoEntregaACombinar = 'Entrega: a combinar com a loja';

/// Loja suspensa: o mesmo aviso de antes da L34.
const String textoLojaIndisponivel =
    'Esta loja está temporariamente indisponível.';

const String textoEscolhaAEntrega = 'Escolha como quer receber o pedido';
const String textoConferindo = 'Conferindo o estoque...';
const String textoSemRede =
    'Não foi possível conferir o estoque agora. Verifique a internet e '
    'tente de novo.';
const String textoTentarDeNovo = 'Tentar de novo';
const String textoAjusteNoCarrinho =
    'Volte ao carrinho para ajustar antes de enviar.';

/// Dinheiro em centavos inteiros: a soma da tela e da mensagem sempre bate
/// (10 × 0,10 = 1,00, sem 0,9999).
int centavos(num valor) => (valor * 100).round();

String dinheiro(int emCentavos) => Br.money(emCentavos / 100);

/// "Sex, 18/12" — o dia preferido da entrega, como na tela.
String diaCurto(DateTime d) {
  const dias = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
  final dia = d.day.toString().padLeft(2, '0');
  final mes = d.month.toString().padLeft(2, '0');
  return '${dias[d.weekday - 1]}, $dia/$mes';
}

/// Número no formato do wa.me, como o atendimento acha o da loja: telefone
/// da unidade com 10 dígitos ou mais, contados sem os zeros da frente (0 do
/// DDD ou de operadora). Sem "+", DDD + número (até 11 dígitos) ganha o 55.
/// Curto ou vazio: `null` (a unidade não tem WhatsApp).
String? numeroDoWhatsapp(String telefone) {
  final comPais = telefone.trim().startsWith('+');
  final d = Br.digits(telefone).replaceFirst(RegExp(r'^0+'), '');
  if (d.length < 10) return null;
  // Com "+", o código do país já está ali (+55 ou de fora): vai como está.
  if (comPais) return d;
  return d.length <= 11 ? '55$d' : d;
}

/// Motoboy sem estimativa (ou cuja estimativa falhou) chega com valor 0: não
/// é grátis, é "a calcular". O dado de hoje não distingue o zero de verdade
/// do motoboy, então motoboy com 0 é sempre "a calcular".
bool entregaACalcular(String metodo, num valor) =>
    metodo == DeliveryMethods.uber && centavos(valor) <= 0;

const String textoACalcular = 'a calcular';

/// "Grátis", "a calcular" ou o valor, na tela e na mensagem.
String rotuloDaEntrega(String metodo, num valor) {
  if (entregaACalcular(metodo, valor)) return textoACalcular;
  final c = centavos(valor);
  return c == 0 ? 'Grátis' : dinheiro(c);
}

class ItemDoPedido {
  const ItemDoPedido({
    required this.quantidade,
    required this.nome,
    required this.variante,
    required this.preco,
  });

  final int quantidade;
  final String nome;
  final String variante;

  /// Preço de uma unidade do item.
  final num preco;

  int get centavosDaLinha => centavos(preco) * quantidade;
}

/// A entrega que a pessoa escolheu para este pedido. Só o que ela escolheu:
/// forma, valor, endereço (fora a retirada) e dia preferido.
class EntregaDoPedido {
  const EntregaDoPedido({
    required this.metodo,
    required this.titulo,
    required this.valor,
    this.endereco,
    this.diaPreferido,
  });

  final String metodo;
  final String titulo;
  final num valor;
  final String? endereco;
  final DateTime? diaPreferido;

  bool get retirada => metodo == DeliveryMethods.pickup;

  bool get aCalcular => entregaACalcular(metodo, valor);
}

/// O pedido que vai para uma unidade: os itens dela e a entrega (ou `null`,
/// a combinar).
class PedidoDaUnidade {
  const PedidoDaUnidade({
    required this.unidadeId,
    required this.unidadeNome,
    required this.whatsapp,
    required this.itens,
    this.entrega,
  });

  final String unidadeId;
  final String unidadeNome;

  /// Número pronto para o wa.me, ou `null` quando a unidade não tem.
  final String? whatsapp;
  final List<ItemDoPedido> itens;
  final EntregaDoPedido? entrega;

  int get centavosDosItens =>
      itens.fold(0, (soma, i) => soma + i.centavosDaLinha);

  /// Entrega "a calcular" não soma nada no total.
  int get centavosDaEntrega =>
      entrega == null || entrega!.aCalcular ? 0 : centavos(entrega!.valor);
  int get centavosTotal => centavosDosItens + centavosDaEntrega;
}

/// Um pedido por unidade, na ordem em que as unidades aparecem no carrinho.
/// A entrega escolhida vale para a unidade que deu as opções (a do primeiro
/// item); nas outras, a entrega é combinada com a loja.
List<PedidoDaUnidade> dividirPorUnidade({
  required List<CartProduct> itens,
  required List<Store> unidades,
  DeliveryOption? entrega,
  Address? endereco,
  DateTime? diaPreferido,
}) {
  final porUnidade = <String, List<CartProduct>>{};
  for (final item in itens) {
    porUnidade.putIfAbsent(item.locationId, () => []).add(item);
  }

  Store? unidade(String id) {
    for (final u in unidades) {
      if (u.id == id) return u;
    }
    return null;
  }

  final pedidos = <PedidoDaUnidade>[];
  for (final MapEntry(key: id, value: daUnidade) in porUnidade.entries) {
    final u = unidade(id);
    final primeira = pedidos.isEmpty;
    pedidos.add(
      PedidoDaUnidade(
        unidadeId: id,
        unidadeNome: u?.name ?? '',
        whatsapp: u == null ? null : numeroDoWhatsapp(u.phone),
        itens: [
          for (final cp in daUnidade)
            ItemDoPedido(
              quantidade: cp.quantity,
              nome: cp.product?.name ?? '',
              variante: cp.size,
              preco: cp.unitPrice,
            ),
        ],
        entrega:
            primeira && entrega != null
                ? _entregaEscolhida(entrega, endereco, diaPreferido)
                : null,
      ),
    );
  }
  return pedidos;
}

EntregaDoPedido _entregaEscolhida(
  DeliveryOption opcao,
  Address? endereco,
  DateTime? diaPreferido,
) {
  final retirada = opcao.method == DeliveryMethods.pickup;
  return EntregaDoPedido(
    metodo: opcao.method,
    titulo: opcao.title,
    valor: opcao.fee,
    endereco: retirada ? null : endereco?.toString(),
    // O dia preferido só existe na entrega da loja (por área).
    diaPreferido: opcao.zone == null ? null : diaPreferido,
  );
}

/// "Armarinhos da Ju (Centro)" quando a loja tem mais de uma unidade.
String nomeParaOPedido(
  String loja,
  PedidoDaUnidade pedido,
  bool variasUnidades,
) {
  if (!variasUnidades || pedido.unidadeNome.isEmpty) return loja;
  return '$loja (${pedido.unidadeNome})';
}

String _linhaDoItem(ItemDoPedido i) {
  final variante = i.variante.trim().isEmpty ? '' : ' (${i.variante.trim()})';
  final cada = i.quantidade > 1 ? ' (${dinheiro(centavos(i.preco))} cada)' : '';
  return '${i.quantidade}x ${i.nome}$variante — '
      '${dinheiro(i.centavosDaLinha)}$cada';
}

/// Mensagem da ficha: saudação, uma linha por item (quantidade, nome,
/// variante, preço), entrega, total e "Valores a confirmar pela loja."
String montarMensagem({
  required String loja,
  required PedidoDaUnidade pedido,
  bool variasUnidades = false,
}) {
  final linhas = <String>[
    'Olá! Quero este pedido da ${nomeParaOPedido(loja, pedido, variasUnidades)}:',
    '',
    for (final i in pedido.itens) _linhaDoItem(i),
    '',
  ];
  final e = pedido.entrega;
  if (e == null) {
    linhas.add(textoEntregaACombinar);
  } else {
    final titulo =
        e.retirada && pedido.unidadeNome.isNotEmpty
            ? 'Retirada na loja (${pedido.unidadeNome})'
            : e.titulo;
    linhas.add('Entrega: $titulo — ${rotuloDaEntrega(e.metodo, e.valor)}');
    if (e.endereco != null && e.endereco!.isNotEmpty) {
      linhas.add('Endereço: ${e.endereco}');
    }
    if (e.diaPreferido != null) {
      linhas.add('Dia preferido: ${diaCurto(e.diaPreferido!)}');
    }
  }
  linhas
    ..add('Total: ${dinheiro(pedido.centavosTotal)}')
    ..add('')
    ..add(textoValoresAConfirmar);
  return linhas.join('\n');
}

/// Link do WhatsApp da unidade com a mensagem pronta; `null` sem número.
/// Nunca cai no número da plataforma: o pedido é da loja. O número já vem
/// pronto de [numeroDoWhatsapp] e não ganha 55 de novo (o de fora fica).
String? linkDoPedido({
  required String loja,
  required PedidoDaUnidade pedido,
  bool variasUnidades = false,
}) {
  final numero = pedido.whatsapp;
  if (numero == null) return null;
  final texto = montarMensagem(
    loja: loja,
    pedido: pedido,
    variasUnidades: variasUnidades,
  );
  return 'https://wa.me/$numero?text=${Uri.encodeComponent(texto)}';
}

/// Pedido com mais de uma unidade em que esta não tem número (texto do Head).
String avisoUnidadeSemWhatsapp(String loja, PedidoDaUnidade pedido) =>
    '${nomeParaOPedido(loja, pedido, true)}: esta unidade ainda não tem '
    'WhatsApp. Estes itens não vão no pedido.';

// ---------------------------------------------------------------------------
// Conferência do estoque antes de liberar o envio
// ---------------------------------------------------------------------------

enum ProblemaDoItem { saiuDaLoja, opcaoSumiu, semEstoque, precoMudou }

class AvisoDoItem {
  const AvisoDoItem({
    required this.nome,
    required this.variante,
    required this.problema,
    this.pedido = 0,
    this.disponivel = 0,
    this.precoAntes = 0,
    this.precoAgora = 0,
  });

  final String nome;
  final String variante;
  final ProblemaDoItem problema;
  final int pedido;
  final int disponivel;
  final num precoAntes;
  final num precoAgora;

  /// Preço novo só avisa (a mensagem sai com ele); o resto segura o envio.
  bool get seguraOEnvio => problema != ProblemaDoItem.precoMudou;

  String get texto {
    final v = variante.trim().isEmpty ? '' : ' (${variante.trim()})';
    final item = '$nome$v';
    switch (problema) {
      case ProblemaDoItem.saiuDaLoja:
        return '$item: não está mais à venda.';
      case ProblemaDoItem.opcaoSumiu:
        return '$item: esta opção não existe mais.';
      case ProblemaDoItem.semEstoque:
        return disponivel <= 0
            ? '$item: sem estoque.'
            : '$item: só há $disponivel (você pediu $pedido).';
      case ProblemaDoItem.precoMudou:
        return '$item: o preço mudou de ${dinheiro(centavos(precoAntes))} '
            'para ${dinheiro(centavos(precoAgora))}.';
    }
  }
}

/// Compara o carrinho com os produtos relidos agora ([lidos], por id; `null`
/// = não existe mais). Linhas do mesmo produto, opção e unidade somam as
/// quantidades antes de comparar com o estoque, e dão um aviso só. Não
/// altera nada: quem chama troca os produtos depois.
List<AvisoDoItem> conferirEstoque(
  List<CartProduct> itens,
  Map<String, Product?> lidos,
) {
  final grupos = <String, List<CartProduct>>{};
  for (final cp in itens) {
    grupos
        .putIfAbsent('${cp.productId}|${cp.size}|${cp.locationId}', () => [])
        .add(cp);
  }

  final avisos = <AvisoDoItem>[];
  for (final linhas in grupos.values) {
    final cp = linhas.first;
    final quantidade = linhas.fold(0, (s, l) => s + l.quantity);
    final agora = lidos[cp.productId];
    final nome = agora?.name ?? cp.product?.name ?? '';
    if (agora == null || agora.deleted) {
      avisos.add(
        AvisoDoItem(
          nome: nome,
          variante: cp.size,
          problema: ProblemaDoItem.saiuDaLoja,
        ),
      );
      continue;
    }
    final opcao = agora.findSize(cp.size);
    if (opcao == null) {
      avisos.add(
        AvisoDoItem(
          nome: nome,
          variante: cp.size,
          problema: ProblemaDoItem.opcaoSumiu,
        ),
      );
      continue;
    }
    final disponivel = opcao.stockAt(cp.locationId);
    if (disponivel < quantidade) {
      avisos.add(
        AvisoDoItem(
          nome: nome,
          variante: cp.size,
          problema: ProblemaDoItem.semEstoque,
          pedido: quantidade,
          disponivel: disponivel,
        ),
      );
    }
    final antes = cp.itemSize?.price;
    if (antes != null && centavos(antes) != centavos(opcao.price)) {
      avisos.add(
        AvisoDoItem(
          nome: nome,
          variante: cp.size,
          problema: ProblemaDoItem.precoMudou,
          precoAntes: antes,
          precoAgora: opcao.price,
        ),
      );
    }
  }
  return avisos;
}

/// Resultado de uma conferência: os avisos e como passar o carrinho para os
/// produtos relidos. A tela só chama [aplicar] se esta ainda é a conferência
/// da vez (resposta atrasada não troca os produtos do carrinho).
class Conferencia {
  const Conferencia(this.avisos, {this.aplicar});

  final List<AvisoDoItem> avisos;
  final void Function()? aplicar;
}

/// Muda quando o carrinho muda (item, opção, unidade ou quantidade): a tela
/// confere o estoque de novo.
String chaveDoCarrinho(List<CartProduct> itens) => [
  for (final cp in itens)
    '${cp.productId}|${cp.size}|${cp.locationId}|${cp.quantity}',
].join(',');
