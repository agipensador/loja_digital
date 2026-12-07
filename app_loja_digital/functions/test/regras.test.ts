import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { SLUGS_RESERVADOS } from '../src/loja/reservados';
import {
  conferirChamador,
  conferirPedido,
  DIAS_GRATIS,
  ErroLoja,
  montarLoja,
  MotivoErro,
  NOME_MAX,
  SLUG_FORMATO,
} from '../src/loja/regras';

function motivoDe(f: () => unknown): MotivoErro {
  try {
    f();
  } catch (e) {
    assert.ok(e instanceof ErroLoja, `esperava ErroLoja, veio ${String(e)}`);
    return e.motivo;
  }
  assert.fail('não lançou');
}

describe('conferirChamador', () => {
  it('sem login', () => {
    assert.equal(motivoDe(() => conferirChamador(undefined)), 'sem_login');
    assert.equal(motivoDe(() => conferirChamador(null)), 'sem_login');
    assert.equal(motivoDe(() => conferirChamador({ uid: '' })), 'sem_login');
    assert.equal(motivoDe(() => conferirChamador({ uid: 42 })), 'sem_login');
  });

  it('e-mail não confirmado (falso, ausente ou texto "true")', () => {
    for (const token of [{ email_verified: false }, {}, { email_verified: 'true' }, undefined]) {
      assert.equal(
        motivoDe(() => conferirChamador({ uid: 'u1', token })),
        'email_nao_confirmado',
      );
    }
  });

  it('confirmado passa', () => {
    assert.deepEqual(conferirChamador({ uid: 'u1', token: { email_verified: true } }), {
      uid: 'u1',
    });
  });
});

describe('conferirPedido — nome', () => {
  it('vazio, só espaços, ausente ou não texto', () => {
    for (const dados of [{ nome: '', slug: 'loja_ju' }, { nome: '   ', slug: 'loja_ju' },
      { slug: 'loja_ju' }, { nome: 12, slug: 'loja_ju' }, null, undefined, 'texto']) {
      assert.equal(motivoDe(() => conferirPedido(dados)), 'nome_vazio');
    }
  });

  it(`até ${NOME_MAX} letras; acima disso é recusado`, () => {
    assert.equal(conferirPedido({ nome: 'a'.repeat(NOME_MAX), slug: 'loja_ju' }).nome.length, NOME_MAX);
    assert.equal(
      motivoDe(() => conferirPedido({ nome: 'a'.repeat(NOME_MAX + 1), slug: 'loja_ju' })),
      'nome_longo',
    );
    assert.equal(
      motivoDe(() => conferirPedido({ nome: 'x'.repeat(100_000), slug: 'loja_ju' })),
      'nome_longo',
    );
  });

  it('conta emoji como uma letra', () => {
    const nome = '🌸'.repeat(NOME_MAX);
    assert.equal(conferirPedido({ nome, slug: 'loja_ju' }).nome, nome);
  });

  it('tira espaços das pontas e junta os do meio', () => {
    assert.equal(conferirPedido({ nome: '  Loja   da\tJu ', slug: 'loja_ju' }).nome, 'Loja da Ju');
  });
});

describe('conferirPedido — slug', () => {
  const comNome = (slug: unknown) => ({ nome: 'Loja', slug });

  it('formato igual ao do painel', () => {
    assert.equal(SLUG_FORMATO.source, '^[a-z][a-z0-9_]{2,30}$');
  });

  it('aceita os válidos (3 a 31, começa com letra)', () => {
    for (const s of ['abc', 'loja_da_ju', 'l0ja_2', 'a' + 'b'.repeat(30)]) {
      assert.equal(conferirPedido(comNome(s)).slug, s);
    }
  });

  it('recusa formato errado', () => {
    for (const s of ['ab', '1abc', '_abc', 'Loja', 'loja-ju', 'loja ju', 'lojá', 'a' + 'b'.repeat(31),
      '', 123, null, 'loja/ju', 'loja.ju']) {
      assert.equal(motivoDe(() => conferirPedido(comNome(s))), 'slug_formato', String(s));
    }
  });

  it('tira só os espaços das pontas', () => {
    assert.equal(conferirPedido(comNome('  loja_ju ')).slug, 'loja_ju');
  });

  it('recusa os reservados da ficha', () => {
    for (const s of ['admin', 'inforizz', 'api', 'loja', 'www']) {
      assert.equal(motivoDe(() => conferirPedido(comNome(s))), 'slug_reservado', s);
    }
  });

  it('todo reservado que cabe no formato é recusado como reservado', () => {
    for (const s of SLUGS_RESERVADOS) {
      if (!SLUG_FORMATO.test(s)) continue;
      assert.equal(motivoDe(() => conferirPedido(comNome(s))), 'slug_reservado', s);
    }
  });

  it('reservado só vale inteiro: "loja_da_ju" e "teste_dono" passam', () => {
    assert.equal(conferirPedido(comNome('loja_da_ju')).slug, 'loja_da_ju');
    assert.equal(conferirPedido(comNome('teste_dono')).slug, 'teste_dono');
  });
});

describe('montarLoja', () => {
  const agora = new Date('2026-12-07T12:00:00Z');
  const doc = montarLoja('u1', { nome: 'Loja da Ju', slug: 'loja_ju' }, agora);

  it('tem os campos do painel, mais createdBy', () => {
    assert.deepEqual(Object.keys(doc).sort(), [
      'active', 'createdAt', 'createdBy', 'masters', 'name', 'ownerUid', 'pendingOwnerEmail',
      'plan', 'serviceFee', 'slug', 'subscription',
    ]);
    assert.deepEqual(Object.keys(doc.subscription).sort(), [
      'lastPaymentAt', 'lastPaymentMethod', 'paidCycles', 'paidUntil', 'startedAt', 'trialEndsAt',
    ]);
  });

  it('quem chamou é o dono e o único master; nasce ativa, plano unica', () => {
    assert.equal(doc.ownerUid, 'u1');
    assert.deepEqual(doc.masters, ['u1']);
    assert.equal(doc.createdBy, 'u1');
    assert.equal(doc.pendingOwnerEmail, '');
    assert.equal(doc.active, true);
    assert.equal(doc.plan, 'unica');
    assert.equal(doc.name, 'Loja da Ju');
    assert.equal(doc.slug, 'loja_ju');
  });

  it(`${DIAS_GRATIS} dias grátis a partir de agora, nada pago`, () => {
    assert.equal(DIAS_GRATIS, 90);
    assert.equal(doc.subscription.startedAt.getTime(), agora.getTime());
    assert.equal(
      doc.subscription.trialEndsAt.toISOString(),
      new Date('2027-03-07T12:00:00Z').toISOString(),
    );
    assert.equal(doc.subscription.paidUntil, null);
    assert.equal(doc.subscription.paidCycles, 0);
    assert.deepEqual(doc.serviceFee, { amount: 0.99, paidBy: 'store' });
  });
});

describe('ErroLoja', () => {
  it('código e frase em português de cada motivo', () => {
    const casos: Array<[MotivoErro, string]> = [
      ['sem_login', 'unauthenticated'],
      ['email_nao_confirmado', 'failed-precondition'],
      ['conta_bloqueada', 'permission-denied'],
      ['nome_vazio', 'invalid-argument'],
      ['nome_longo', 'invalid-argument'],
      ['slug_formato', 'invalid-argument'],
      ['slug_reservado', 'invalid-argument'],
      ['slug_ocupado', 'already-exists'],
      ['ja_tem_loja', 'already-exists'],
      ['falha_temporaria', 'internal'],
    ];
    for (const [motivo, codigo] of casos) {
      const e = new ErroLoja(motivo);
      assert.equal(e.codigo, codigo, motivo);
      assert.ok(e.message.length > 10, motivo);
    }
  });
});
