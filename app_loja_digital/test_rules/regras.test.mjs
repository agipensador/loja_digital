// Regras do Firestore da Loja (L4). São a única coisa que impede uma loja de
// ler ou mexer na outra. Rodar com `npm test` nesta pasta (sobe o emulador).
//
// Dois grupos:
// - testes comuns: o que as regras de HOJE já garantem (têm de ficar verdes);
// - testes `todo` (L5): o que hoje NÃO está garantido. Eles falham agora de
//   propósito — o relatório mostra "# TODO" — e viram comuns quando a L5
//   mudar a regra. Não apagar: são a lista do que falta fechar.
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import { doc, getDoc, setDoc, updateDoc } from 'firebase/firestore';

let env;

before(async () => {
  // Host e porta vêm de FIRESTORE_EMULATOR_HOST, que o emulators:exec põe.
  env = await initializeTestEnvironment({
    projectId: 'demo-loja',
    firestore: {
      rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
    },
  });
});

after(async () => env?.cleanup());

const loja = (dono, extra = {}) => ({
  name: `Loja de ${dono}`,
  active: true,
  ownerUid: dono,
  masters: [dono],
  serviceFee: { amount: 0.99, payer: 'customer' },
  ...extra,
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    const pôr = (caminho, dados) => setDoc(doc(db, caminho), dados);
    await pôr('platform/superadmins/items/admin', { since: 1 });
    await pôr('stores/lojaA', loja('donaA'));
    await pôr('stores/lojaB', loja('donaB'));
    // Loja provisionada esperando a dona confirmar o e-mail.
    await pôr('stores/lojaNova', {
      name: 'Loja Nova',
      active: true,
      masters: [],
      pendingOwnerEmail: 'dona@nova.com',
    });
    // O que a loja B guarda.
    await pôr('stores/lojaB/staff/func1', { perms: { orders: true }, locationIds: [] });
    await pôr('stores/lojaB/suppliers/s1', { name: 'Fornecedor' });
    await pôr('stores/lojaB/orders/o1', { user: 'cliB', locationId: 'principal' });
    await pôr('stores/lojaB/stats/usage', { storageBytes: 10 });
    await pôr('stores/lojaB/private/mp', { accessToken: 'x' });
    await pôr('stores/lojaB/counters/orders', { next: 1 });
    await pôr('stores/lojaB/products/p1', { name: 'Blusa', sizes: {} });
    await pôr('stores/lojaA/suppliers/s1', { name: 'Fornecedor A' });
    // Ofertas do contrato A2.
    await pôr('a2_offers/ofA', { storeId: 'lojaA', status: 'pending', title: 'Oferta A' });
    await pôr('a2_offers/ofB', { storeId: 'lojaB', status: 'pending', title: 'Oferta B' });
  });
});

const db = (uid, token) =>
  uid
    ? env.authenticatedContext(uid, token).firestore()
    : env.unauthenticatedContext().firestore();

const assumir = (uid) => ({ masters: [uid], ownerUid: uid, pendingOwnerEmail: '' });

// ---------------------------------------------------------------------------
describe('criar loja', () => {
  test('usuário comum não cria loja', async () => {
    await assertFails(setDoc(doc(db('joao'), 'stores/x'), loja('joao')));
  });

  test('dona de outra loja também não cria', async () => {
    await assertFails(setDoc(doc(db('donaA'), 'stores/x'), loja('donaA')));
  });

  test('sem login, não cria', async () => {
    await assertFails(setDoc(doc(db(null), 'stores/x'), loja('x')));
  });

  test('superadmin cria (controle: a regra não nega tudo)', async () => {
    await assertSucceeds(setDoc(doc(db('admin'), 'stores/x'), loja('donaX')));
  });
});

// ---------------------------------------------------------------------------
describe('dona assume a loja provisionada', () => {
  test('e-mail não confirmado não assume', async () => {
    const nova = db('nova', { email: 'dona@nova.com', email_verified: false });
    await assertFails(updateDoc(doc(nova, 'stores/lojaNova'), assumir('nova')));
  });

  test('confirmado e igual ao pendingOwnerEmail assume', async () => {
    const nova = db('nova', { email: 'dona@nova.com', email_verified: true });
    await assertSucceeds(updateDoc(doc(nova, 'stores/lojaNova'), assumir('nova')));
  });

  test('o e-mail do login com maiúsculas ainda bate', async () => {
    const nova = db('nova', { email: 'Dona@Nova.com', email_verified: true });
    await assertSucceeds(updateDoc(doc(nova, 'stores/lojaNova'), assumir('nova')));
  });

  test('confirmado mas outro e-mail não assume', async () => {
    const outra = db('outra', { email: 'outra@x.com', email_verified: true });
    await assertFails(updateDoc(doc(outra, 'stores/lojaNova'), assumir('outra')));
  });

  test('sem e-mail no login não assume', async () => {
    await assertFails(updateDoc(doc(db('nova'), 'stores/lojaNova'), assumir('nova')));
  });

  test('ao assumir não pode mudar mais nada (ex.: plano)', async () => {
    const nova = db('nova', { email: 'dona@nova.com', email_verified: true });
    await assertFails(
      updateDoc(doc(nova, 'stores/lojaNova'), {
        ...assumir('nova'),
        subscription: { plan: 'pro' },
      }),
    );
  });

  test('não assume no nome de outra pessoa', async () => {
    const nova = db('nova', { email: 'dona@nova.com', email_verified: true });
    await assertFails(updateDoc(doc(nova, 'stores/lojaNova'), assumir('intrusa')));
  });

  test('loja já assumida não troca de dona pelo mesmo caminho', async () => {
    const nova = db('nova', { email: 'dona@nova.com', email_verified: true });
    await assertSucceeds(updateDoc(doc(nova, 'stores/lojaNova'), assumir('nova')));
    // Segunda conta com o mesmo e-mail (duplo cadastro) chega depois: não leva.
    const segunda = db('segunda', { email: 'dona@nova.com', email_verified: true });
    await assertFails(updateDoc(doc(segunda, 'stores/lojaNova'), assumir('segunda')));
  });
});

// ---------------------------------------------------------------------------
describe('dona da loja A não entra na loja B', () => {
  const privados = [
    'stores/lojaB/staff/func1',
    'stores/lojaB/suppliers/s1',
    'stores/lojaB/orders/o1',
    'stores/lojaB/stats/usage',
    'stores/lojaB/private/mp',
    'stores/lojaB/counters/orders',
  ];

  for (const caminho of privados) {
    test(`não lê ${caminho.replace('stores/lojaB/', '')}`, async () => {
      await assertFails(getDoc(doc(db('donaA'), caminho)));
    });
  }

  const escritas = [
    ['stores/lojaB/products/novo', { name: 'Intruso', sizes: {} }],
    ['stores/lojaB/config/branding', { color: '#000000' }],
    ['stores/lojaB/home/h1', { title: 'Intruso' }],
    ['stores/lojaB/staff/donaA', { perms: { orders: true }, locationIds: [] }],
    ['stores/lojaB/locations/l1', { name: 'Unidade' }],
    ['stores/lojaB/suppliers/s2', { name: 'Fornecedor' }],
    ['stores/lojaB/campaigns/c1', { title: 't', body: 'b', createdBy: 'donaA', createdAt: 1 }],
    ['stores/lojaB/counters/orders', { next: 99 }],
    ['stores/lojaB/stats/usage', { storageBytes: 0 }],
  ];

  for (const [caminho, dados] of escritas) {
    test(`não grava ${caminho.replace('stores/lojaB/', '')}`, async () => {
      await assertFails(setDoc(doc(db('donaA'), caminho), dados));
    });
  }

  test('não mexe no produto que já existe em B', async () => {
    await assertFails(updateDoc(doc(db('donaA'), 'stores/lojaB/products/p1'), { name: 'X' }));
  });

  test('não mexe no documento da loja B', async () => {
    await assertFails(updateDoc(doc(db('donaA'), 'stores/lojaB'), { name: 'Tomada' }));
    await assertFails(
      updateDoc(doc(db('donaA'), 'stores/lojaB'), { masters: ['donaB', 'donaA'] }),
    );
  });

  test('controle: na própria loja A ela lê e grava', async () => {
    const a = db('donaA');
    await assertSucceeds(getDoc(doc(a, 'stores/lojaA/suppliers/s1')));
    await assertSucceeds(setDoc(doc(a, 'stores/lojaA/products/novo'), { name: 'Blusa', sizes: {} }));
    await assertSucceeds(updateDoc(doc(a, 'stores/lojaA'), { name: 'Loja A nova' }));
  });
});

// ---------------------------------------------------------------------------
// Pendentes: hoje passam pela regra e não deveriam. A L5 fecha.
describe('pendentes (L5) — hoje a regra deixa', () => {
  test('dona não grava `active` da própria loja', { todo: 'L5: active só pelo backend' }, async () => {
    await env.withSecurityRulesDisabled((c) =>
      updateDoc(doc(c.firestore(), 'stores/lojaA'), { active: false }),
    );
    await assertFails(updateDoc(doc(db('donaA'), 'stores/lojaA'), { active: true }));
  });

  test(
    'dona não grava `subscription` da própria loja',
    { todo: 'L5: plano só pelo backend' },
    async () => {
      await assertFails(
        updateDoc(doc(db('donaA'), 'stores/lojaA'), {
          subscription: { plan: 'pro', status: 'active', paidUntil: 4102444800000 },
        }),
      );
    },
  );

  test(
    'logado de fora não lê a oferta A2 de outra loja',
    { todo: 'L5: a2_offers só para a equipe da loja' },
    async () => {
      await assertFails(getDoc(doc(db('donaA'), 'a2_offers/ofB')));
      await assertFails(getDoc(doc(db('joao'), 'a2_offers/ofB')));
    },
  );

  test(
    'dona não aprova a própria oferta A2',
    { todo: 'L5: status da oferta só pela moderação' },
    async () => {
      await assertFails(updateDoc(doc(db('donaA'), 'a2_offers/ofA'), { status: 'approved' }));
      await assertFails(
        setDoc(doc(db('donaA'), 'a2_offers/novaA'), {
          storeId: 'lojaA',
          status: 'approved',
          title: 'Aprovada por mim',
        }),
      );
    },
  );

  // Revisor, 03/12: o update só confere o storeId ANTIGO (`resource`), então a
  // dona de A passa a própria oferta para o nome da loja B.
  test(
    'dona de A não passa a própria oferta para o nome da loja B',
    { todo: 'L5: storeId da oferta não muda no update' },
    async () => {
      await assertFails(updateDoc(doc(db('donaA'), 'a2_offers/ofA'), { storeId: 'lojaB' }));
    },
  );
});

// ---------------------------------------------------------------------------
describe('ofertas A2 — o que já vale', () => {
  test('sem login não lê oferta', async () => {
    await assertFails(getDoc(doc(db(null), 'a2_offers/ofA')));
  });

  test('dona de A não cria nem mexe em oferta da loja B', async () => {
    await assertFails(
      setDoc(doc(db('donaA'), 'a2_offers/falsa'), { storeId: 'lojaB', status: 'pending' }),
    );
    await assertFails(updateDoc(doc(db('donaA'), 'a2_offers/ofB'), { title: 'X' }));
  });
});
