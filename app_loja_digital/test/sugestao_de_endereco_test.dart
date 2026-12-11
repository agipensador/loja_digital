// L8: o endereço sugerido a partir do nome tem de passar no formato do
// servidor (`functions/src/loja/regras.ts`, SLUG_FORMATO).
import 'package:app_loja_digital/core/sugestao_de_endereco.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('sugerirEndereco', () {
    test('tira acento, espaço e maiúscula', () {
      expect(sugerirEndereco('Doces da Jú'), 'doces_da_ju');
      expect(sugerirEndereco('  Ação & Cia.  '), 'acao_cia');
      expect(sugerirEndereco('Pão-de-Mel Çeará'), 'pao_de_mel_ceara');
    });

    test('começa com número: ganha loja_ na frente', () {
      expect(sugerirEndereco('7 Cores'), 'loja_7_cores');
    });

    test('curto demais: ganha _loja no fim', () {
      expect(sugerirEndereco('Jo'), 'jo_loja');
      expect(sugerirEndereco('A'), 'a_loja');
    });

    test('longo demais: corta em 31 sem terminar em _', () {
      final s = sugerirEndereco(
        'Loja de Roupas Femininas e Acessórios da Maria',
      );
      expect(s.length, lessThanOrEqualTo(31));
      expect(s.endsWith('_'), isFalse);
      expect(enderecoValido(s), isTrue);
    });

    test('sem letra nem número: sem sugestão', () {
      expect(sugerirEndereco(''), '');
      expect(sugerirEndereco('!!! ***'), '');
    });

    test('toda sugestão não vazia é válida', () {
      for (final nome in [
        'Doces da Jú',
        '7 Cores',
        'Jo',
        'ÁÉÍÓÚ',
        '123',
        'a b c d e f g h i j k l m n o p q r s t u v',
        '__x__',
      ]) {
        final s = sugerirEndereco(nome);
        expect(enderecoValido(s), isTrue, reason: '"$nome" → "$s"');
      }
    });
  });

  group('enderecoValido', () {
    test('mesmo formato do servidor', () {
      expect(enderecoValido('loja_da_ju'), isTrue);
      expect(enderecoValido('abc'), isTrue);
      expect(enderecoValido('a${'b' * 30}'), isTrue); // 31
      expect(enderecoValido('a${'b' * 31}'), isFalse); // 32
      expect(enderecoValido('ab'), isFalse);
      expect(enderecoValido('1abc'), isFalse);
      expect(enderecoValido('_abc'), isFalse);
      expect(enderecoValido('Loja'), isFalse);
      expect(enderecoValido('loja-da-ju'), isFalse);
      expect(enderecoValido('loja ju'), isFalse);
    });
  });
}
