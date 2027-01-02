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
  const SomaDoProduto(
    this.id, {
    this.nome = '',
    this.entrou = 0,
    this.vendeu = 0,
  });

  factory SomaDoProduto.doMapa(String id, Map<String, dynamic> d) =>
      SomaDoProduto(
        id,
        nome: d['nome'] is String ? d['nome'] as String : '',
        entrou: _inteiro(d['entrou']),
        vendeu: _inteiro(d['vendeu']),
      );

  final String id;
  final String nome;
  final int entrou;
  final int vendeu;
}

/// O primeiro movimento gravado, da loja ou de um produto.
class PrimeiroMovimento {
  const PrimeiroMovimento({required this.em, required this.antes});
  final DateTime em;

  /// O estoque antes dele.
  final int antes;
}

/// O que os gráficos leem do banco. A tela recebe por parâmetro, para o
/// teste usar um banco falso.
abstract class FonteDoGiro {
  /// As somas de [desde] (`aaaa-mm`) em diante; mês sem registro não vem.
  Future<List<SomaDoMes>> meses(String desde);

  /// O primeiro movimento da loja; `null` = a história não começou.
  Future<PrimeiroMovimento?> primeiroDaLoja();

  /// Os [limite] que mais venderam em [mes], do maior para o menor.
  Future<List<SomaDoProduto>> maisVendidos(String mes, {int limite});

  /// Todos os produtos que mexeram em [mes].
  Future<List<SomaDoProduto>> produtosDoMes(String mes);

  /// Quanto o produto vendeu de [desde] em diante.
  Future<int> vendidoDesde(String productId, DateTime desde);

  Future<PrimeiroMovimento?> primeiroDoProduto(String productId);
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

/// Dia em que "Parados" passa a valer, ou `null` se já vale.
DateTime? paradosSoEm(DateTime inicio, DateTime agora) {
  final dia = inicio.add(tempoParado);
  return dia.isAfter(agora) ? dia : null;
}

/// Produtos com estoque e sem venda há [tempoParado], do que tem mais
/// dinheiro parado ao que tem menos. Só chame com a história completa (ver
/// [paradosSoEm]).
///
/// As somas por mês resolvem quase todos. Sobram duas dúvidas, perguntadas
/// só para quem precisa: a venda do mês em que os 60 dias começam foi antes
/// ou depois do dia, e quem teve entrada já existia ou chegou agora.
Future<List<Product>> acharParados(
  FonteDoGiro fonte,
  List<Product> produtos,
  DateTime agora,
) async {
  final corte = agora.subtract(tempoParado);
  final mesDoCorte = mesDeSaoPaulo(corte);
  final mesDeAgora = mesDeSaoPaulo(agora);
  final meses = [
    for (var m = mesDoCorte; m.compareTo(mesDeAgora) <= 0; m = somarMeses(m, 1))
      m,
  ];
  final somas = await Future.wait(meses.map(fonte.produtosDoMes));

  final vendeuDepois = <String>{};
  final vendeuNoCorte = <String>{};
  final teveEntrada = <String>{};
  for (var i = 0; i < meses.length; i++) {
    for (final s in somas[i]) {
      if (s.vendeu > 0) (i == 0 ? vendeuNoCorte : vendeuDepois).add(s.id);
      if (s.entrou > 0) teveEntrada.add(s.id);
    }
  }

  Future<bool> parado(Product p) async {
    final id = p.id!;
    if (vendeuNoCorte.contains(id) && await fonte.vendidoDesde(id, corte) > 0) {
      return false;
    }
    if (teveEntrada.contains(id)) {
      final primeiro = await fonte.primeiroDoProduto(id);
      // Chegou há menos de 60 dias: é novo, não parado.
      if (primeiro != null &&
          !primeiro.em.isBefore(corte) &&
          primeiro.antes == 0) {
        return false;
      }
    }
    return true;
  }

  final candidatos = [
    for (final p in produtos)
      if (p.id != null && p.hasStock && !vendeuDepois.contains(p.id)) p,
  ];
  final parados = <Product>[];
  // De 20 em 20, para uma loja grande não abrir centenas de consultas juntas.
  const lote = 20;
  for (var i = 0; i < candidatos.length; i += lote) {
    final grupo = candidatos.skip(i).take(lote).toList();
    final respostas = await Future.wait(grupo.map(parado));
    for (var j = 0; j < grupo.length; j++) {
      if (respostas[j]) parados.add(grupo[j]);
    }
  }
  parados.sort((a, b) {
    final valor = valorEmCentavos(b).compareTo(valorEmCentavos(a));
    return valor != 0 ? valor : a.name.compareTo(b.name);
  });
  return parados;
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
