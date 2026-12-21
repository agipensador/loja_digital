import 'dart:math';

import 'package:app_loja_digital/models/item_size.dart';

/// Motivo de uma mudança de estoque, gravado junto com `sizes` em
/// `mudanca {id, motivo}` (L38: o servidor lê e guarda a história).
enum MotivoDeEstoque {
  entrada('entrada', 'Entrada'),
  vendaBalcao('venda_balcao', 'Venda no balcão'),
  perda('perda', 'Perda'),
  correcao('correcao', 'Correção'),
  importacao('importacao', 'Importação'),
  vendaSite('venda_site', 'Venda no site'),
  cancelamento('cancelamento', 'Cancelamento');

  const MotivoDeEstoque(this.codigo, this.rotulo);

  /// Como vai para o banco.
  final String codigo;

  /// Como aparece na tela.
  final String rotulo;

  static MotivoDeEstoque? doCodigo(String? codigo) {
    for (final m in values) {
      if (m.codigo == codigo) return m;
    }
    return null;
  }
}

/// Rótulo dos motivos que só o servidor põe (L38).
String rotuloDoMotivo(String? codigo) {
  final m = MotivoDeEstoque.doCodigo(codigo);
  if (m != null) return m.rotulo;
  switch (codigo) {
    case 'produto_excluido':
      return 'Produto excluído';
    case 'produto_restaurado':
      return 'Produto restaurado';
    default:
      return 'Mudança';
  }
}

final Random _sorteio = Random.secure();
const String _letras =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';

/// `mudanca` com um `id` novo: o servidor trata `id` repetido como correção.
Map<String, String> novaMudanca(MotivoDeEstoque motivo) => {
  'id':
      List.generate(
        20,
        (_) => _letras[_sorteio.nextInt(_letras.length)],
      ).join(),
  'motivo': motivo.codigo,
};

/// Recusa de uma mudança de estoque, com a frase para a tela.
class RecusaDoEstoque implements Exception {
  const RecusaDoEstoque(this.mensagem);
  final String mensagem;

  @override
  String toString() => mensagem;
}

/// A variante (ou o produto) foi apagada por outra pessoa no meio.
const varianteApagada = RecusaDoEstoque(
  'Esta variante foi apagada por outra pessoa. Abra o produto de novo.',
);

/// Sem rede: a mudança não foi gravada.
const semConexao = RecusaDoEstoque(
  'Sem conexão. A mudança não foi gravada; tente de novo.',
);

/// O servidor não respondeu a tempo: a mudança pode ter gravado ou não.
const semResposta = RecusaDoEstoque(
  'O servidor não respondeu. Confira no Histórico se a mudança entrou '
  'antes de lançar de novo.',
);

/// O que uma mudança fez numa variante e unidade.
class MudancaFeita {
  const MudancaFeita({
    required this.variante,
    required this.locationId,
    required this.motivo,
    required this.antes,
    required this.depois,
  });

  final String variante;
  final String locationId;
  final MotivoDeEstoque motivo;
  final int antes;
  final int depois;

  int get diferenca => depois - antes;
}

/// Aplica a mudança na lista `sizes` **lida do banco** e devolve a lista nova
/// e o que mudou. [soma] soma ao estoque de agora (entrada positiva, venda
/// e perda negativas): assim duas pessoas mexendo juntas somam as
/// diferenças, e não vale a última tela. [fixar] grava o número certo
/// (correção). Estoque nunca fica negativo: recusa com "Só há N em estoque".
(List<Map<String, dynamic>>, MudancaFeita) aplicarMudanca(
  List<dynamic>? sizes, {
  required String variante,
  required String locationId,
  required MotivoDeEstoque motivo,
  int? soma,
  int? fixar,
}) {
  assert((soma == null) != (fixar == null), 'soma ou fixar, um só');
  final lista = [
    for (final s in sizes ?? const <dynamic>[])
      Map<String, dynamic>.from(s as Map),
  ];
  final i = lista.indexWhere((s) => (s['name'] ?? '') == variante);
  if (i < 0) throw varianteApagada;
  final tamanho = ItemSize.fromMap(lista[i]);
  final antes = tamanho.stockAt(locationId);
  final depois = fixar ?? antes + soma!;
  if (depois < 0) {
    throw RecusaDoEstoque('Só há $antes em estoque.');
  }
  tamanho.stockByLocation[locationId] = depois;
  lista[i] = tamanho.toMap();
  return (
    lista,
    MudancaFeita(
      variante: variante,
      locationId: locationId,
      motivo: motivo,
      antes: antes,
      depois: depois,
    ),
  );
}
