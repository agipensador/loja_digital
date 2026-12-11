import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import {
  corpoDoEnvio,
  enderecoDoProduto,
  lerResposta,
  mudouAOferta,
} from '../src/a2/contrato';
import { ofertaDoApp } from './fakes';

describe('mudouAOferta (o que evita o laço)', () => {
  it('gravar só a situação do envio não é mudança', () => {
    const antes = ofertaDoApp();
    const depois = { ...antes, a2Sync: { estado: 'enviada', erro: '', tentativas: 1 } };
    assert.equal(mudouAOferta(antes, depois), false);
  });

  it('o resultado do A2 (status, motivo) e a hora do app também não', () => {
    const antes = ofertaDoApp();
    const depois = {
      ...antes,
      status: 'rejected',
      reviewNote: 'foto ruim',
      updatedAt: { toDate: () => new Date() },
    };
    assert.equal(mudouAOferta(antes, depois), false);
  });

  it('preço, título, imagem ou variante mudados são mudança', () => {
    const antes = ofertaDoApp();
    assert.equal(mudouAOferta(antes, { ...antes, price: 39.9 }), true);
    assert.equal(mudouAOferta(antes, { ...antes, title: 'Outra' }), true);
    assert.equal(mudouAOferta(antes, { ...antes, images: ['https://a/b.jpg'] }), true);
    assert.equal(
      mudouAOferta(antes, { ...antes, metadata: { variants: [{ name: 'G' }], totalStock: 3 } }),
      true,
    );
  });

  it('oferta nova é mudança; ordem das chaves não é', () => {
    assert.equal(mudouAOferta(undefined, ofertaDoApp()), true);
    const a = ofertaDoApp({ metadata: { a: 1, b: 2 } });
    const b = ofertaDoApp({ metadata: { b: 2, a: 1 } });
    assert.equal(mudouAOferta(a, b), false);
  });
});

describe('corpoDoEnvio', () => {
  it('manda o contrato do A2, com o endereço do produto no site único', () => {
    const corpo = corpoDoEnvio(ofertaDoApp(), {
      storeKey: 'aal',
      site: 'https://lojas.inforizz.com/',
      retirada: false,
    });
    assert.deepEqual(corpo, {
      storeId: 'aal',
      productId: 'p1',
      title: 'Caneca do casal',
      description: 'Caneca de 300 ml',
      price: 49.9,
      currency: 'BRL',
      images: ['https://firebasestorage.googleapis.com/x.jpg'],
      category: 'presentes',
      metadata: { variants: [], totalStock: 3 },
      url: 'https://lojas.inforizz.com/aal#/produto/p1',
      withdrawn: false,
      contractVersion: 1,
      updatedAt: '2026-12-11T10:00:00.000Z',
    });
  });

  it('nunca manda o status nem o motivo (quem decide é o A2)', () => {
    const corpo = corpoDoEnvio(ofertaDoApp({ status: 'approved', reviewNote: 'x' }), {
      storeKey: 'aal',
      site: 'https://lojas.inforizz.com',
      retirada: false,
    });
    assert.equal('status' in corpo, false);
    assert.equal('reviewNote' in corpo, false);
    assert.equal('a2Sync' in corpo, false);
  });

  it('a chave do A2 pode ser outra; o endereço continua o da loja', () => {
    const corpo = corpoDoEnvio(ofertaDoApp(), {
      storeKey: 'aal-oficial',
      site: 'https://lojas.inforizz.com',
      retirada: true,
    });
    assert.equal(corpo.storeId, 'aal-oficial');
    assert.equal(corpo.url, 'https://lojas.inforizz.com/aal#/produto/p1');
    assert.equal(corpo.withdrawn, true);
    assert.equal(corpo.title, 'Caneca do casal', 'o A2 valida o título também na retirada');
  });

  it('campo vazio não vai', () => {
    const corpo = corpoDoEnvio(ofertaDoApp({ description: null, updatedAt: undefined }), {
      storeKey: 'aal',
      site: 'https://lojas.inforizz.com',
      retirada: false,
    });
    assert.equal('description' in corpo, false);
    assert.equal('updatedAt' in corpo, false);
  });

  it('endereço com caractere estranho sai escapado', () => {
    assert.equal(
      enderecoDoProduto('https://lojas.inforizz.com', 'aal', 'a b#c'),
      'https://lojas.inforizz.com/aal#/produto/a%20b%23c',
    );
  });
});

describe('lerResposta', () => {
  it('2xx com ok é enviada', () => {
    assert.deepEqual(lerResposta(200, { ok: true, id: 'x', moderationStatus: 'PENDING' }), {
      estado: 'enviada',
      erro: '',
      final: true,
    });
  });

  it('400 traz os erros do A2 e não repete', () => {
    const r = lerResposta(400, { ok: false, errors: ['title é obrigatório', 'price deve ser número'] });
    assert.equal(r.estado, 'recusada');
    assert.equal(r.final, true);
    assert.match(r.erro, /title é obrigatório; price deve ser número/);
  });

  it('403 e 409 não repetem', () => {
    assert.equal(lerResposta(403, { ok: false, errors: ['não autorizado'] }).final, true);
    assert.equal(lerResposta(403, {}).estado, 'nao_autorizada');
    assert.equal(lerResposta(409, {}).estado, 'conflito');
    assert.equal(lerResposta(409, {}).final, true);
  });

  it('5xx, 429 e resposta estranha repetem', () => {
    for (const status of [500, 502, 503, 429, 404]) {
      assert.equal(lerResposta(status, undefined).final, false, String(status));
      assert.equal(lerResposta(status, undefined).estado, 'falhou');
    }
  });
});
