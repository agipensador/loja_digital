import 'package:app_loja_digital/helpers/br_format.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// O mapa `pagamento` do pedido (L22/L24, ficha `LOJA-pix-direto.md`):
/// gravado pela função `criarPedido`, lido aqui. Pedido antigo não tem.
class PagamentoDoPedido {
  const PagamentoDoPedido({
    required this.forma,
    required this.situacao,
    required this.valor,
    required this.venceEm,
    required this.identificador,
    required this.copiaECola,
    required this.recebedor,
    required this.whatsappDaLoja,
    this.clienteAvisouEm,
    this.confirmadoEm,
  });

  /// `null` quando o pedido não tem o mapa (pedido de antes do Pix direto).
  static PagamentoDoPedido? deMapa(Object? bruto) {
    if (bruto is! Map) return null;
    final m = Map<String, dynamic>.from(bruto);
    DateTime? hora(Object? v) => v is Timestamp ? v.toDate() : null;
    String texto(Object? v) => v is String ? v : '';
    final valor = m['valor'];
    return PagamentoDoPedido(
      forma: texto(m['forma']),
      situacao: texto(m['situacao']),
      valor: valor is num ? valor : 0,
      venceEm: hora(m['venceEm']),
      identificador: texto(m['identificador']),
      copiaECola: texto(m['copiaECola']),
      recebedor: texto(m['recebedor']),
      whatsappDaLoja: texto(m['whatsappDaLoja']),
      clienteAvisouEm: hora(m['clienteAvisouEm']),
      confirmadoEm: hora(m['confirmadoEm']),
    );
  }

  /// 'pix_loja'.
  final String forma;

  /// 'aguardando' ou 'confirmado'.
  final String situacao;

  /// Em reais.
  final num valor;
  final DateTime? venceEm;

  /// O identificador do Pix (ex.: `AAL41`): o que o lojista confere no banco.
  final String identificador;
  final String copiaECola;
  final String recebedor;

  /// Só dígitos, com 55.
  final String whatsappDaLoja;
  final DateTime? clienteAvisouEm;
  final DateTime? confirmadoEm;

  bool get confirmado => situacao == 'confirmado';
  bool get aguardando => situacao == 'aguardando';

  bool vencido(DateTime agora) =>
      aguardando && venceEm != null && !agora.isBefore(venceEm!);
}

String _dois(int n) => n.toString().padLeft(2, '0');

/// "DD/MM às HH:MM", na hora local de quem vê.
String diaEHora(DateTime d) {
  final l = d.toLocal();
  return '${_dois(l.day)}/${_dois(l.month)} às ${_dois(l.hour)}:${_dois(l.minute)}';
}

/// "DD/MM HH:MM", na hora local de quem vê.
String diaHora(DateTime d) {
  final l = d.toLocal();
  return '${_dois(l.day)}/${_dois(l.month)} ${_dois(l.hour)}:${_dois(l.minute)}';
}

// L28: "Meus pedidos" e "Já paguei".
const String textoVerComoPagar = 'Ver como pagar';
const String textoPrazoVencido = 'Prazo vencido';
const String textoJaPaguei = 'Já paguei';
const String textoAvisoNaoFoi =
    'Não deu para avisar a loja agora. Tente de novo.';

/// Sem rede o Firestore guarda o aviso e manda quando a conexão volta.
const String textoAvisoNaFila =
    'Sem internet agora. O aviso chega à loja assim que a conexão voltar.';

String textoVoceAvisou(DateTime em) => 'Você avisou a loja em ${diaHora(em)}';

String textoPagueAteCurto(DateTime venceEm) => 'Pague até ${diaEHora(venceEm)}';

// Textos da ficha `LOJA-pix-direto.md` ("Textos da tela"). Agente não muda.
const String textoFormaPix = 'Pix direto para a loja';
const String textoFormaPixDetalhe =
    'Você paga por Pix para a loja e ela confirma o pagamento.';
const String textoLojaNaoVendePeloSite = 'Esta loja ainda não vende pelo site.';
const String textoDepoisDePagar =
    'Depois de pagar, envie o comprovante para a loja.';
const String textoSemPagamentoNoPrazo =
    'Sem pagamento até o prazo, a loja pode cancelar o pedido.';
const String textoAguardandoPagamento = 'Aguardando pagamento';
const String textoPagamentoConfirmado = 'Pagamento confirmado';
const String textoCopiarCodigoPix = 'Copiar código Pix';
const String textoEnviarComprovante = 'Enviar comprovante pelo WhatsApp';
const String textoValorMudou = 'O valor mudou, confira.';

String tituloFaltaOPagamento(String numero) =>
    'Pedido nº $numero recebido. Falta o pagamento.';

String textoPagueAte(num valor, DateTime venceEm) =>
    'Pague ${Br.money(valor)} por Pix até ${diaEHora(venceEm)}.';

String textoRecebedor(String nome) => 'Recebedor: $nome';

/// O link do "Enviar comprovante": `wa.me` com o número do pedido.
String linkDoComprovante(String whatsapp, String numero) {
  final texto = Uri.encodeComponent('Pedido nº $numero — segue o comprovante');
  return 'https://wa.me/$whatsapp?text=$texto';
}
