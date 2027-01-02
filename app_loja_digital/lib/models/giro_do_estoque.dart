import 'package:app_loja_digital/models/product.dart';

/// Contas dos gráficos de estoque (L40), sem Firebase nem tela. Os números
/// vêm de `stockMonths` e `stockMoves`, que o servidor grava (L38). Um mês é
/// o texto `aaaa-mm`, no horário de São Paulo, igual ao do servidor.

/// Quantos meses os gráficos mostram.
const int mesesNoGiro = 6;

/// Sem venda por este tempo, com estoque: "Parados".
const Duration tempoParado = Duration(days: 60);

/// A soma de um mês da loja (`stockMonths/{aaaa-mm}`).
class SomaDoMes {
  const SomaDoMes(
    this.mes, {
    this.entrou = 0,
    this.vendeu = 0,
    this.perdeu = 0,
    this.variacaoEmCentavos = 0,
  });

  factory SomaDoMes.doMapa(String mes, Map<String, dynamic> d) => SomaDoMes(
    mes,
    entrou: _inteiro(d['entrou']),
    vendeu: _inteiro(d['vendeu']),
    perdeu: _inteiro(d['perdeu']),
    variacaoEmCentavos: _inteiro(d['variacaoDoValorEmCentavos']),
  );

  final String mes;
  final int entrou;

  /// Pode ser negativo: cancelar em janeiro uma venda de dezembro desconta
  /// de janeiro.
  final int vendeu;
  final int perdeu;

  /// Quanto o valor do estoque mudou no mês.
  final int variacaoEmCentavos;
}

/// A soma de um produto num mês (`stockMonths/{aaaa-mm}/produtos/{pid}`).
class SomaDoProduto {
  const SomaDoProduto(this.id, {this.nome = '', this.vendeu = 0});

  factory SomaDoProduto.doMapa(String id, Map<String, dynamic> d) =>
      SomaDoProduto(
        id,
        nome: d['nome'] is String ? d['nome'] as String : '',
        vendeu: _inteiro(d['vendeu']),
      );

  final String id;
  final String nome;
  final int vendeu;
}

/// Um movimento do estoque (`stockMoves`), só com o que "Parados" usa.
class MovimentoDoGiro {
  const MovimentoDoGiro(this.productId, this.delta, {this.venda = false});

  factory MovimentoDoGiro.doMapa(Map<String, dynamic> d) => MovimentoDoGiro(
    d['productId'] is String ? d['productId'] as String : '',
    _inteiro(d['delta']),
    venda: d['motivo'] == 'venda_balcao' || d['motivo'] == 'venda_site',
  );

  final String productId;
  final int delta;
  final bool venda;
}

/// O que os gráficos leem do banco. A tela recebe por parâmetro, para o
/// teste usar um banco falso.
abstract class FonteDoGiro {
  /// As somas de [desde] (`aaaa-mm`) em diante; mês sem registro não vem.
  Future<List<SomaDoMes>> meses(String desde);

  /// A hora do primeiro movimento da loja; `null` = ainda não houve.
  Future<DateTime?> primeiroMovimento();

  /// Os [limite] que mais venderam em [mes], do maior para o menor.
  Future<List<SomaDoProduto>> maisVendidos(String mes, {int limite});

  /// Todos os movimentos da loja de [desde] em diante.
  Future<List<MovimentoDoGiro>> movimentosDesde(DateTime desde);

  /// Os produtos como estão **no banco** agora, sem os excluídos.
  Future<List<Product>> produtos();
}

/// O que não deu para ler, com a frase para a tela.
class FalhaDoGiro implements Exception {
  const FalhaDoGiro(this.mensagem);
  final String mensagem;

  @override
  String toString() => mensagem;
}

int _inteiro(Object? v) => v is num && v.isFinite ? v.toInt() : 0;

/// Brasília é UTC−3 o ano todo desde 2019 (sem horário de verão). Não usa o
/// fuso do aparelho: o mês tem de ser o mesmo do servidor.
DateTime _emSaoPaulo(DateTime d) =>
    d.toUtc().subtract(const Duration(hours: 3));

String _dois(int n) => n.toString().padLeft(2, '0');

String mesDeSaoPaulo(DateTime d) {
  final l = _emSaoPaulo(d);
  return '${l.year}-${_dois(l.month)}';
}

/// dd/mm/aaaa em São Paulo.
String diaDeSaoPaulo(DateTime d) {
  final l = _emSaoPaulo(d);
  return '${_dois(l.day)}/${_dois(l.month)}/${l.year}';
}

/// O mês [quantos] depois (negativo = antes) de [mes].
String somarMeses(String mes, int quantos) {
  final d = DateTime.utc(_ano(mes), _numero(mes) + quantos);
  return '${d.year}-${_dois(d.month)}';
}

int _ano(String mes) => int.parse(mes.substring(0, 4));
int _numero(String mes) => int.parse(mes.substring(5));

const List<String> _nomes = [
  'Janeiro',
  'Fevereiro',
  'Março',
  'Abril',
  'Maio',
  'Junho',
  'Julho',
  'Agosto',
  'Setembro',
  'Outubro',
  'Novembro',
  'Dezembro',
];

/// "Janeiro de 2027".
String nomeDoMes(String mes) => '${_nomes[_numero(mes) - 1]} de ${_ano(mes)}';

/// "jan".
String mesCurto(String mes) =>
    _nomes[_numero(mes) - 1].substring(0, 3).toLowerCase();

/// Quando a história começou: o primeiro movimento, ou o começo do primeiro
/// mês com soma, se for antes (mudança só de preço soma no valor e não tem
/// movimento). `null` = ainda não começou.
DateTime? inicioDaHistoria(DateTime? primeiro, List<SomaDoMes> somas) {
  if (somas.isEmpty) return primeiro;
  final mes = somas
      .map((s) => s.mes)
      .reduce((a, b) => a.compareTo(b) < 0 ? a : b);
  if (primeiro != null && mesDeSaoPaulo(primeiro).compareTo(mes) <= 0) {
    return primeiro;
  }
  return DateTime.utc(_ano(mes), _numero(mes), 1, 3);
}

/// Os meses do gráfico, do mais velho ao de agora: no máximo [mesesNoGiro],
/// a partir de [inicio]. Mês sem movimento entra com zero; mês de antes de a
/// história começar não entra, porque zero ali seria mentira.
List<SomaDoMes> mesesDoGiro(
  List<SomaDoMes> somas, {
  required DateTime inicio,
  required DateTime agora,
}) {
  final porMes = {for (final s in somas) s.mes: s};
  final ultimo = mesDeSaoPaulo(agora);
  final comeco = mesDeSaoPaulo(inicio);
  return [
    for (var i = mesesNoGiro - 1; i >= 0; i--)
      if (i == 0 || somarMeses(ultimo, -i).compareTo(comeco) >= 0)
        porMes[somarMeses(ultimo, -i)] ?? SomaDoMes(somarMeses(ultimo, -i)),
  ];
}

/// Preço × quantidade, em centavos, com a mesma conta do servidor
/// (`valorEmCentavos` da L38): arredonda o preço, depois multiplica.
int valorEmCentavos(Product p) {
  var total = 0;
  for (final s in p.sizes) {
    total += (s.price * 100).round() * s.stock;
  }
  return total;
}

/// O valor do estoque no fim de cada um dos [meses] (o último é agora): o de
/// hoje menos o que mudou nos meses seguintes.
List<int> valorNoFimDeCadaMes(List<SomaDoMes> meses, int hojeEmCentavos) {
  final valores = List<int>.filled(meses.length, 0);
  var valor = hojeEmCentavos;
  for (var i = meses.length - 1; i >= 0; i--) {
    valores[i] = valor;
    valor -= meses[i].variacaoEmCentavos;
  }
  return valores;
}

/// Dia em que "Parados" passa a valer, ou `null` se já vale. [primeiro] é o
/// primeiro movimento gravado: antes dele não se sabe o que vendeu.
DateTime? paradosSoEm(DateTime? primeiro, DateTime agora) {
  final dia = (primeiro ?? agora).add(tempoParado);
  return dia.isAfter(agora) ? dia : null;
}

/// Produtos que já tinham estoque há [tempoParado], ainda têm e não venderam
/// desde então; primeiro o que tem mais dinheiro parado.
///
/// [movimentos] são todos os desde aquele dia. O estoque de lá é o de agora
/// menos o que mudou: assim produto novo, ou que estava zerado e foi
/// reposto, não conta como parado, e um antigo que ganhou uma cor nova
/// continua contando.
List<Product> acharParados(
  List<Product> produtos,
  List<MovimentoDoGiro> movimentos,
) {
  final mudou = <String, int>{};
  final vendeu = <String, int>{};
  for (final m in movimentos) {
    mudou[m.productId] = (mudou[m.productId] ?? 0) + m.delta;
    // "Desfazer" grava o mesmo motivo ao contrário: a venda volta a zero.
    if (m.venda) vendeu[m.productId] = (vendeu[m.productId] ?? 0) - m.delta;
  }
  return [
    for (final p in produtos)
      if (p.hasStock &&
          p.totalStock - (mudou[p.id] ?? 0) > 0 &&
          (vendeu[p.id] ?? 0) <= 0)
        p,
  ]..sort((a, b) {
    final valor = valorEmCentavos(b).compareTo(valorEmCentavos(a));
    return valor != 0 ? valor : a.name.compareTo(b.name);
  });
}

/// Passo "redondo" (1, 2 ou 5 × 10ⁿ) para até 4 linhas no eixo até [maximo].
double passoDoEixo(num maximo) {
  if (maximo <= 4) return 1;
  var base = 1.0;
  while (base * 10 <= maximo / 4) {
    base *= 10;
  }
  for (final m in [1, 2, 5]) {
    if (base * m * 4 >= maximo) return base * m;
  }
  return base * 10;
}
