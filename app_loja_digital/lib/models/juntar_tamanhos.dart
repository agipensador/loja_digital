import 'dart:math';

import 'package:app_loja_digital/models/item_size.dart';
import 'package:app_loja_digital/models/mudanca_de_estoque.dart';

/// Um tamanho como está na tela ([agora]) e como estava quando a edição
/// abriu ([origem]; nulo = criado nesta edição).
class TamanhoEditado {
  const TamanhoEditado(this.agora, this.origem);
  final ItemSize agora;
  final ItemSize? origem;
}

/// O que sobrou no banco e o que a pessoa precisa saber.
class TamanhosJuntos {
  const TamanhosJuntos(this.tamanhos, this.avisos);
  final List<ItemSize> tamanhos;

  /// "M: 7", para cada estoque que a pessoa mudou e ficou diferente do que
  /// ela digitou, porque o do banco mudou no meio.
  final List<String> avisos;
}

/// Junta a edição com os tamanhos **lidos do banco** (L48). A tela pode ter
/// aberto há minutos, e a lista do app não se atualiza sozinha: gravar o que
/// ela mostra apagaria a venda feita no meio.
///
/// - Nome e preço: valem os da tela só se a pessoa mudou.
/// - Estoque: soma a diferença que a pessoa fez ao que está no banco, sem
///   ficar abaixo de zero. Unidade em [ItemSize.fixados] (planilha) é
///   contagem: vale o número.
/// - Tamanho tirado na tela sai; o que outra pessoa criou no meio fica.
/// - Tamanho que outra pessoa apagou: sai também, se não foi mexido aqui; se
///   foi, recusa com [varianteApagada].
TamanhosJuntos juntarTamanhos({
  required List<TamanhoEditado> editados,
  required List<ItemSize> origens,
  required List<ItemSize> doBanco,
}) {
  final usados = <int>{};
  ItemSize? pegar(String nome) {
    for (var i = 0; i < doBanco.length; i++) {
      if (!usados.contains(i) && doBanco[i].name.trim() == nome.trim()) {
        usados.add(i);
        return doBanco[i];
      }
    }
    return null;
  }

  // Primeiro os que já existiam e os tirados; só depois os novos, para um
  // tamanho novo com o mesmo nome não pegar o estoque de um tirado.
  final noBanco = <TamanhoEditado, ItemSize?>{
    for (final e in editados)
      if (e.origem != null) e: pegar(e.origem!.name),
  };
  for (final o in origens) {
    if (!editados.any((e) => identical(e.origem, o))) pegar(o.name);
  }
  for (final e in editados) {
    if (e.origem == null) noBanco[e] = pegar(e.agora.name);
  }

  final juntos = <ItemSize>[];
  final avisos = <String>[];
  for (final e in editados) {
    final agora = e.agora, origem = e.origem, banco = noBanco[e];
    if (banco == null) {
      if (origem == null || agora.fixados.isNotEmpty) {
        juntos.add(agora.clone());
      } else if (_mexido(agora, origem)) {
        throw varianteApagada;
      }
      continue;
    }
    final estoque = Map.of(banco.stockByLocation);
    for (final unidade in {...agora.stockByLocation.keys, ...agora.fixados}) {
      final digitado = agora.stockAt(unidade);
      if (agora.fixados.contains(unidade)) {
        estoque[unidade] = digitado;
        continue;
      }
      final diferenca = digitado - (origem?.stockAt(unidade) ?? 0);
      if (diferenca == 0) continue;
      final ficou = max(0, banco.stockAt(unidade) + diferenca);
      estoque[unidade] = ficou;
      if (ficou != digitado) avisos.add('${agora.name.trim()}: $ficou');
    }
    juntos.add(
      ItemSize(
        name: agora.name == origem?.name ? banco.name : agora.name,
        price: agora.price == origem?.price ? banco.price : agora.price,
        stockByLocation: estoque,
      ),
    );
  }
  for (var i = 0; i < doBanco.length; i++) {
    if (!usados.contains(i)) juntos.add(doBanco[i].clone());
  }
  return TamanhosJuntos(juntos, avisos);
}

bool _mexido(ItemSize agora, ItemSize origem) =>
    agora.name != origem.name ||
    agora.price != origem.price ||
    {
      ...agora.stockByLocation.keys,
      ...origem.stockByLocation.keys,
    }.any((u) => agora.stockAt(u) != origem.stockAt(u));
