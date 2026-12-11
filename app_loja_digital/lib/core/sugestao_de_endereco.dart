/// O endereço da loja no site único (`lojas.inforizz.com/<endereço>`), L8.
///
/// O formato é o mesmo do servidor (`functions/src/loja/regras.ts`,
/// `SLUG_FORMATO`): começa com letra, de 3 a 31 caracteres, só letras
/// minúsculas, números e `_`. A lista de endereços reservados fica só no
/// servidor: a tela mostra a frase dele.
library;

final RegExp _formato = RegExp(r'^[a-z][a-z0-9_]{2,30}$');

const int enderecoMaximo = 31;

/// O endereço está no formato que o servidor aceita.
bool enderecoValido(String endereco) => _formato.hasMatch(endereco);

const Map<String, String> _semAcento = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', //
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', //
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', //
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', //
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', //
  'ç': 'c', 'ñ': 'n',
};

/// Sugere o endereço a partir do nome da loja: "Doces da Jú" → `doces_da_ju`.
/// Nome que começa com número ganha `loja_` na frente; curto demais, `_loja`
/// no fim. Nome sem letra nem número não tem sugestão (`''`).
String sugerirEndereco(String nome) {
  final minusculo = nome.toLowerCase();
  final b = StringBuffer();
  for (final letra in minusculo.split('')) {
    final trocada = _semAcento[letra] ?? letra;
    b.write(RegExp(r'[a-z0-9]').hasMatch(trocada) ? trocada : '_');
  }
  var endereco = b
      .toString()
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');
  if (endereco.isEmpty) return '';
  if (!RegExp(r'^[a-z]').hasMatch(endereco)) endereco = 'loja_$endereco';
  if (endereco.length > enderecoMaximo) {
    endereco = endereco
        .substring(0, enderecoMaximo)
        .replaceAll(RegExp(r'_$'), '');
  }
  if (endereco.length < 3) endereco = '${endereco}_loja';
  return endereco;
}
