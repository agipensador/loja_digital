// Site único (L7): `lojas.inforizz.com/<slug>` abre a loja do slug.
import 'package:app_loja_digital/core/endereco_loja.dart';
import 'package:app_loja_digital/core/tenant.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('slug do caminho', () {
    test('o primeiro pedaço é a loja', () {
      expect(slugDoCaminho('/aal'), 'aal');
      expect(slugDoCaminho('/aal/'), 'aal');
      expect(slugDoCaminho('/loja_ju/qualquer/coisa'), 'loja_ju');
    });

    test('raiz não tem loja', () {
      expect(slugDoCaminho(''), isNull);
      expect(slugDoCaminho('/'), isNull);
      expect(slugDoCaminho('//'), isNull);
    });

    test('mesmo formato que o servidor aceita ao criar', () {
      expect(slugDoCaminho('/ab'), isNull, reason: 'curto demais');
      expect(slugDoCaminho('/1loja'), isNull, reason: 'começa com número');
      expect(slugDoCaminho('/loja-ju'), isNull, reason: 'hífen');
      expect(slugDoCaminho('/${'a' * 32}'), isNull, reason: 'longo demais');
      expect(slugDoCaminho('/${'a' * 31}'), 'a' * 31);
      expect(slugDoCaminho('/index.html'), isNull);
    });

    test('maiúscula vira minúscula (quem digita o endereço erra)', () {
      expect(slugDoCaminho('/AAL'), 'aal');
    });

    test('caractere codificado não vira slug', () {
      expect(slugDoCaminho('/a%C3%A7ai'), isNull);
    });

    test('codificação quebrada não derruba a página', () {
      expect(slugDoCaminho('/%E0%A4'), isNull);
    });
  });

  group('a loja abre?', () {
    test('não existe', () {
      expect(lojaAbre(null), AberturaDoSite.naoEncontrada);
    });

    test('desativada não abre', () {
      expect(lojaAbre({'active': false}), AberturaDoSite.naoEncontrada);
    });

    test('ativa, ou antiga sem o campo, abre', () {
      expect(lojaAbre({'active': true}), AberturaDoSite.loja);
      expect(lojaAbre(<String, dynamic>{}), AberturaDoSite.loja);
    });

    test('suspensa por mensalidade abre (o StoreGate cuida)', () {
      expect(
        lojaAbre({
          'active': true,
          'subscription': {'status': 'suspended'},
        }),
        AberturaDoSite.loja,
      );
    });
  });

  group('rotas pelo endereço', () {
    test('link do produto vai e volta', () {
      expect(rotaDoProduto('abc'), '/produto/abc');
      expect(idDaRotaDoProduto(rotaDoProduto('abc')), 'abc');
    });

    test('rota que não é de produto', () {
      expect(idDaRotaDoProduto(null), isNull);
      expect(idDaRotaDoProduto('/cart'), isNull);
      expect(idDaRotaDoProduto('/produto/'), isNull);
      expect(idDaRotaDoProduto('/produto/a/b'), isNull);
      expect(idDaRotaDoProduto('/product'), isNull);
    });

    test('recarregar: uma tela inicial só, e no máximo uma por cima', () {
      expect(pilhaInicial('/'), ['/']);
      expect(pilhaInicial(''), ['/']);
      expect(pilhaInicial('/base'), ['/']);
      expect(pilhaInicial('/produto/abc'), ['/', '/produto/abc']);
    });

    test('documento legal abre por link', () {
      expect(pilhaInicial('/terms'), ['/', '/terms']);
      // A loja recém-criada abre nos primeiros passos (L8).
      expect(pilhaInicial('/primeiros_passos'), ['/', '/primeiros_passos']);
    });

    test('o resto cai na inicial, sem duas telas iniciais', () {
      expect(pilhaInicial('/product'), ['/']);
      expect(pilhaInicial('/restock'), ['/']);
      expect(pilhaInicial('/cart'), ['/']);
      expect(pilhaInicial('/produto'), ['/']);
      expect(pilhaInicial('/produto/'), ['/']);
      expect(pilhaInicial('/produto/a/b'), ['/']);
      expect(pilhaInicial('/xyz'), ['/']);
    });
  });

  group('abrir na mesma aba', () {
    final aqui = Uri.parse('https://lojas.inforizz.com/doces');

    test('só o # muda: precisa recarregar (a loja nova abre ao carregar)', () {
      expect(
        precisaRecarregar(aqui, aqui.resolve('/doces#/primeiros_passos')),
        isTrue,
      );
      expect(precisaRecarregar(aqui, aqui), isTrue);
    });

    test('outro caminho: trocar o endereço já recarrega', () {
      expect(precisaRecarregar(aqui, aqui.resolve('/aal')), isFalse);
      expect(
        precisaRecarregar(aqui, aqui.resolve('/doces_da_ju#/primeiros_passos')),
        isFalse,
      );
    });
  });

  group('conta de outra loja', () {
    test('cliente pertence à loja onde se cadastrou', () {
      expect(contaDeOutraLoja('aal', 'aal'), isFalse);
      expect(contaDeOutraLoja('loja_ju', 'aal'), isTrue);
    });

    test('conta antiga, sem loja, não é de outra', () {
      expect(contaDeOutraLoja('', 'aal'), isFalse);
    });

    test('quem criou a loja nova entra nela com a conta antiga', () {
      expect(contaDeOutraLoja('aal', 'nova', daEquipe: true), isFalse);
    });
  });

  group('Tenant', () {
    test('sem a flag, tudo igual a hoje: a loja do build', () {
      expect(Tenant.multiLoja, isFalse);
      expect(Tenant.storeId, 'loja_ju');
    });

    test('a loja do endereço vale; o painel ainda troca por cima', () {
      Tenant.abrirPeloEndereco('aal');
      expect(Tenant.storeId, 'aal');
      Tenant.useStore('outra');
      expect(Tenant.storeId, 'outra');
      Tenant.useStore(null);
      expect(Tenant.storeId, 'aal');
    });
  });
}
