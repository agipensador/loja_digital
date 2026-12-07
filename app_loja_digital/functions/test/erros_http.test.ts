import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { paraHttpsError } from '../src/erros_http';
import { ErroLoja } from '../src/loja/regras';

describe('paraHttpsError', () => {
  it('ErroLoja vira HttpsError com o código, a frase e o motivo', () => {
    const h = paraHttpsError(new ErroLoja('slug_ocupado'));
    assert.equal(h.code, 'already-exists');
    assert.equal(h.message, new ErroLoja('slug_ocupado').message);
    assert.deepEqual(h.details, { motivo: 'slug_ocupado' });
  });

  it('erro desconhecido vira internal sem vazar a mensagem técnica', () => {
    const h = paraHttpsError(new Error('senha do banco: xyz'));
    assert.equal(h.code, 'internal');
    assert.ok(!h.message.includes('xyz'));
    assert.deepEqual(h.details, { motivo: 'falha_temporaria' });
  });
});
