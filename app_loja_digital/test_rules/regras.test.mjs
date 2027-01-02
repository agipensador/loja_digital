// Regras do Firestore da Loja (L4). São a única coisa que impede uma loja de
// ler ou mexer na outra. Rodar com `npm test` nesta pasta (sobe o emulador).
//
// Os `todo` que a L4 deixou (o que a regra não garantia) viraram testes
// comuns na L5 (03/12). Teste novo de algo que ainda não vale entra como
// `todo`, com a tarefa que fecha.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  arrayRemove,
  arrayUnion,
  collection,
  collectionGroup,
  deleteDoc,
  deleteField,
  doc,
  documentId,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
} from 'firebase/firestore';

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
    // As duas conectadas ao A2 (L11): só loja conectada publica oferta.
    const conectada = { a2Connection: { estado: 'conectada' } };
    await pôr('stores/lojaA', loja('donaA', conectada));
    await pôr('stores/lojaB', loja('donaB', conectada));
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
// L5 (03/12): situação, plano e assinatura só pelo painel-mestre e pelo
// servidor. Eram os `todo` da L4.
describe('a dona não mexe na própria situação, plano e assinatura', () => {
  test('dona não grava `active` da própria loja', async () => {
    await env.withSecurityRulesDisabled((c) =>
      updateDoc(doc(c.firestore(), 'stores/lojaA'), { active: false }),
    );
    await assertFails(updateDoc(doc(db('donaA'), 'stores/lojaA'), { active: true }));
  });

  test('dona não grava `subscription` da própria loja (nem estende o grátis)', async () => {
    await assertFails(
      updateDoc(doc(db('donaA'), 'stores/lojaA'), {
        subscription: { plan: 'pro', status: 'active', paidUntil: 4102444800000 },
      }),
    );
    await assertFails(
      updateDoc(doc(db('donaA'), 'stores/lojaA'), {
        'subscription.trialEndsAt': 4102444800000,
      }),
    );
  });

  test('dona não troca o próprio plano', async () => {
    await assertFails(updateDoc(doc(db('donaA'), 'stores/lojaA'), { plan: 'multilojas_plus' }));
  });

  test('dona não muda o valor da taxa da plataforma', async () => {
    await assertFails(
      updateDoc(doc(db('donaA'), 'stores/lojaA'), { 'serviceFee.amount': 0 }),
    );
  });

  test('controle: o que a dona já fazia continua (nome, quem paga a taxa, pedir encerramento)', async () => {
    const a = doc(db('donaA'), 'stores/lojaA');
    await assertSucceeds(updateDoc(a, { name: 'Loja A nova' }));
    await assertSucceeds(updateDoc(a, { 'serviceFee.payer': 'store', 'serviceFee.paidBy': 'store' }));
    await assertSucceeds(updateDoc(a, { closureRequested: true }));
  });

  test('controle: o painel-mestre troca plano, estende o grátis e desativa', async () => {
    const a = doc(db('admin'), 'stores/lojaA');
    await assertSucceeds(updateDoc(a, { plan: 'multilojas' }));
    await assertSucceeds(updateDoc(a, { 'subscription.trialEndsAt': 4102444800000 }));
    await assertSucceeds(updateDoc(a, { active: false }));
  });
});

// ---------------------------------------------------------------------------
// L45 (22/12): pelo app, o painel-mestre não muda sócios nem dono de loja que
// já existe. A porta da plataforma é a função `mudarAdministrador` (L44).
describe('o painel-mestre não mexe na equipe da loja pelo app (L45)', () => {
  const lerLoja = async (id) => {
    let dados;
    await env.withSecurityRulesDisabled(async (c) => {
      dados = (await getDoc(doc(c.firestore(), `stores/${id}`))).data();
    });
    return dados;
  };

  test('não acrescenta sócio', async () => {
    await assertFails(
      updateDoc(doc(db('admin'), 'stores/lojaA'), { masters: ['donaA', 'intrusa'] }),
    );
    await assertFails(
      updateDoc(doc(db('admin'), 'stores/lojaA'), { masters: arrayUnion('intrusa') }),
    );
  });

  test('não tira sócio nem esvazia a lista (nem apagando o campo)', async () => {
    await env.withSecurityRulesDisabled((c) =>
      updateDoc(doc(c.firestore(), 'stores/lojaA'), { masters: ['donaA', 'socia'] }),
    );
    const a = doc(db('admin'), 'stores/lojaA');
    await assertFails(updateDoc(a, { masters: arrayRemove('socia') }));
    await assertFails(updateDoc(a, { masters: [] }));
    await assertFails(updateDoc(a, { masters: deleteField() }));
    assert.deepEqual((await lerLoja('lojaA')).masters, ['donaA', 'socia']);
  });

  test('não troca nem apaga o dono', async () => {
    const a = doc(db('admin'), 'stores/lojaA');
    await assertFails(updateDoc(a, { ownerUid: 'intrusa' }));
    await assertFails(updateDoc(a, { ownerUid: '' }));
    await assertFails(updateDoc(a, { ownerUid: deleteField() }));
    await assertFails(updateDoc(a, { ownerUid: 'intrusa', masters: ['intrusa'] }));
  });

  test('não regrava o documento inteiro com outra equipe (set sem merge)', async () => {
    await assertFails(
      setDoc(doc(db('admin'), 'stores/lojaA'), loja('intrusa', {
        a2Connection: { estado: 'conectada' },
      })),
    );
  });

  test('não dá dono à loja que ainda espera a dona confirmar o e-mail', async () => {
    await assertFails(
      updateDoc(doc(db('admin'), 'stores/lojaNova'), { masters: ['admin'], ownerUid: 'admin' }),
    );
  });

  test('controle: mandar a equipe igual à de hoje passa (não mudou)', async () => {
    await assertSucceeds(
      updateDoc(doc(db('admin'), 'stores/lojaA'), {
        masters: ['donaA'],
        ownerUid: 'donaA',
        plan: 'multilojas',
      }),
    );
  });

  test('controle: plano, assinatura e situação continuam, junto ou separados', async () => {
    const a = doc(db('admin'), 'stores/lojaA');
    await assertSucceeds(
      updateDoc(a, {
        plan: 'multilojas',
        'subscription.paidUntil': 4102444800000,
        active: false,
      }),
    );
    await assertSucceeds(updateDoc(a, { subscription: { plan: 'pro', status: 'active' } }));
  });

  test('superadmin que é sócio da loja segue a regra do sócio', async () => {
    await env.withSecurityRulesDisabled((c) =>
      updateDoc(doc(c.firestore(), 'stores/lojaA'), { masters: ['donaA', 'admin'] }),
    );
    const a = doc(db('admin'), 'stores/lojaA');
    // Como sócio: põe uma terceira pessoa (até 3) e tira a si mesmo.
    await assertSucceeds(updateDoc(a, { masters: ['donaA', 'admin', 'socia'] }));
    await assertSucceeds(updateDoc(a, { masters: ['donaA', 'socia'] }));
  });

  test('superadmin sócio não passa do que o sócio pode (dono fica, até 3)', async () => {
    await env.withSecurityRulesDisabled((c) =>
      updateDoc(doc(c.firestore(), 'stores/lojaA'), { masters: ['donaA', 'admin'] }),
    );
    const a = doc(db('admin'), 'stores/lojaA');
    await assertFails(updateDoc(a, { masters: ['admin'] }));
    await assertFails(updateDoc(a, { masters: ['donaA', 'admin', 's1', 's2'] }));
    await assertFails(updateDoc(a, { ownerUid: 'admin' }));
  });
});

// ---------------------------------------------------------------------------
describe('conectar ao A2 (L11)', () => {
  const desconectar = (estado) =>
    env.withSecurityRulesDisabled((c) =>
      updateDoc(doc(c.firestore(), 'stores/lojaA'), { a2Connection: { estado } }),
    );
  const nova = {
    storeId: 'lojaA',
    productId: 'p9',
    title: 'Nova',
    status: 'pending',
    reviewNote: '',
  };

  test('dona não grava a situação da conexão (nem se dá conectada)', async () => {
    await desconectar('pedido');
    const a = doc(db('donaA'), 'stores/lojaA');
    await assertFails(updateDoc(a, { a2Connection: { estado: 'conectada' } }));
    await assertFails(updateDoc(a, { 'a2Connection.estado': 'conectada' }));
    // Regravar igual não muda nada (a regra olha o que mudou); mexer, sim.
    await assertFails(updateDoc(a, { a2Connection: { estado: 'pedido', por: 'donaA' } }));
    await assertFails(updateDoc(a, { a2Connection: { estado: 'desconectada' } }));
  });

  test('loja pedida, desconectada ou sem conexão não cria nem altera oferta', async () => {
    for (const estado of ['pedido', 'desconectada', '']) {
      await desconectar(estado);
      await assertFails(setDoc(doc(db('donaA'), 'a2_offers/nova'), nova));
      await assertFails(updateDoc(doc(db('donaA'), 'a2_offers/ofA'), { title: 'Outro' }));
    }
  });

  test('mas apaga: é assim que a oferta sai do A2', async () => {
    await desconectar('desconectada');
    await assertSucceeds(deleteDoc(doc(db('donaA'), 'a2_offers/ofA')));
  });

  test('controle: conectada cria; o painel-mestre grava a situação', async () => {
    await assertSucceeds(setDoc(doc(db('donaA'), 'a2_offers/nova'), nova));
    await assertSucceeds(
      updateDoc(doc(db('admin'), 'stores/lojaA'), { a2Connection: { estado: 'desconectada' } }),
    );
  });
});

// ---------------------------------------------------------------------------
describe('chave da loja no A2 (L3)', () => {
  const CAMINHO = 'platform_secrets/a2/stores/lojaA';

  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (c) => {
      await setDoc(doc(c.firestore(), CAMINHO), { chave: 'segredo' });
    });
  });

  test('ninguém lê pelo app: nem a dona, nem a equipe, nem o superadmin', async () => {
    for (const quem of [null, 'joao', 'donaA', 'func1', 'admin']) {
      await assertFails(getDoc(doc(db(quem), CAMINHO)));
    }
  });

  test('ninguém grava pelo app (nem troca a chave de outra loja)', async () => {
    for (const quem of ['donaA', 'donaB', 'admin']) {
      await assertFails(setDoc(doc(db(quem), CAMINHO), { chave: 'outra' }));
      await assertFails(setDoc(doc(db(quem), 'platform_secrets/a2/stores/nova'), { chave: 'x' }));
      await assertFails(deleteDoc(doc(db(quem), CAMINHO)));
    }
  });

  test('a lista de chaves também é negada', async () => {
    await assertFails(getDocs(collection(db('admin'), 'platform_secrets/a2/stores')));
  });
});

// ---------------------------------------------------------------------------
describe('Pix em que a loja recebe (L20)', () => {
  const PIX = 'stores/lojaB/recebimento/pix';

  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (c) => {
      await setDoc(doc(c.firestore(), PIX), {
        tipo: 'aleatoria',
        chave: '123e4567-e89b-42d3-a456-426614174000',
        whatsapp: '5511912345678',
        liberado: false,
      });
    });
  });

  test('a dona e o painel-mestre leem', async () => {
    await assertSucceeds(getDoc(doc(db('donaB'), PIX)));
    await assertSucceeds(getDoc(doc(db('admin'), PIX)));
  });

  test('funcionário, cliente, dona de outra loja e quem não entrou não leem', async () => {
    for (const quem of [null, 'cliB', 'func1', 'donaA']) {
      await assertFails(getDoc(doc(db(quem), PIX)));
    }
  });

  test('ninguém grava pelo app: nem a dona (não se libera), nem o painel', async () => {
    for (const quem of ['donaB', 'admin', 'func1', 'donaA']) {
      await assertFails(updateDoc(doc(db(quem), PIX), { liberado: true }));
      await assertFails(setDoc(doc(db(quem), 'stores/lojaA/recebimento/pix'), { chave: 'x' }));
      await assertFails(deleteDoc(doc(db(quem), PIX)));
    }
  });

  test('a dona não liga nem desliga o recebePix da loja', async () => {
    await assertFails(updateDoc(doc(db('donaB'), 'stores/lojaB'), { recebePix: true }));
    await env.withSecurityRulesDisabled((c) =>
      updateDoc(doc(c.firestore(), 'stores/lojaB'), { recebePix: true }),
    );
    await assertFails(updateDoc(doc(db('donaB'), 'stores/lojaB'), { recebePix: false }));
    // Controle: o resto da loja ela continua editando.
    await assertSucceeds(updateDoc(doc(db('donaB'), 'stores/lojaB'), { name: 'Loja B nova' }));
  });

  test('o recebePix é público (o site sabe se a loja vende), a chave não', async () => {
    await env.withSecurityRulesDisabled((c) =>
      updateDoc(doc(c.firestore(), 'stores/lojaB'), { recebePix: true }),
    );
    const loja = await assertSucceeds(getDoc(doc(db(null), 'stores/lojaB')));
    assert.equal(loja.get('recebePix'), true);
    assert.equal(loja.get('chave'), undefined);
  });
});

describe('ofertas A2', () => {
  test('sem login não lê oferta', async () => {
    await assertFails(getDoc(doc(db(null), 'a2_offers/ofA')));
  });

  test('logado de fora não lê a oferta A2 de outra loja', async () => {
    await assertFails(getDoc(doc(db('donaA'), 'a2_offers/ofB')));
    await assertFails(getDoc(doc(db('joao'), 'a2_offers/ofB')));
  });

  test('equipe da loja lê; a lista por storeId (a tela "Publicar no A2") funciona', async () => {
    await assertSucceeds(getDoc(doc(db('func1'), 'a2_offers/ofB')));
    await assertSucceeds(getDoc(doc(db('admin'), 'a2_offers/ofB')));
    const q = query(collection(db('donaA'), 'a2_offers'), where('storeId', '==', 'lojaA'));
    const lidas = await assertSucceeds(getDocs(q));
    assert.equal(lidas.size, 1);
  });

  test('a lista sem filtro de loja é negada', async () => {
    await assertFails(getDocs(collection(db('donaA'), 'a2_offers')));
  });

  test('dona publica como "pending", com o formato do app', async () => {
    await assertSucceeds(
      setDoc(doc(db('donaA'), 'a2_offers/novaA'), {
        storeId: 'lojaA',
        productId: 'p1',
        title: 'Blusa',
        status: 'pending',
        reviewNote: '',
        source: 'loja_digital',
        contractVersion: 1,
      }),
    );
  });

  test('dona não troca o produto de uma oferta (L3)', async () => {
    await assertFails(updateDoc(doc(db('donaA'), 'a2_offers/ofA'), { productId: 'outro' }));
    // controle: mudar o título continua valendo
    await assertSucceeds(updateDoc(doc(db('donaA'), 'a2_offers/ofA'), { title: 'Novo título' }));
  });

  test('dona não aprova a própria oferta A2', async () => {
    await assertFails(updateDoc(doc(db('donaA'), 'a2_offers/ofA'), { status: 'approved' }));
    await assertFails(
      setDoc(doc(db('donaA'), 'a2_offers/novaA'), {
        storeId: 'lojaA',
        status: 'approved',
        title: 'Aprovada por mim',
      }),
    );
  });

  test('dona não escreve o motivo nem a situação do envio', async () => {
    await assertFails(updateDoc(doc(db('donaA'), 'a2_offers/ofA'), { reviewNote: 'ok' }));
    await assertFails(
      updateDoc(doc(db('donaA'), 'a2_offers/ofA'), { a2Sync: { estado: 'enviado' } }),
    );
    await assertFails(
      setDoc(doc(db('donaA'), 'a2_offers/novaA'), {
        storeId: 'lojaA',
        status: 'pending',
        a2Sync: { estado: 'enviado' },
      }),
    );
  });

  test('dona edita a oferta reprovada voltando-a para "pending" (reenviar)', async () => {
    await env.withSecurityRulesDisabled((c) =>
      updateDoc(doc(c.firestore(), 'a2_offers/ofA'), {
        status: 'rejected',
        reviewNote: 'foto ruim',
        a2Sync: { estado: 'enviado' },
      }),
    );
    const of = doc(db('donaA'), 'a2_offers/ofA');
    // Editar sem devolver para a fila: negado.
    await assertFails(updateDoc(of, { title: 'Oferta A, foto nova' }));
    await assertSucceeds(
      updateDoc(of, { title: 'Oferta A, foto nova', status: 'pending', reviewNote: '' }),
    );
  });

  // Revisor, 03/12 (L5): sem isto, a dona trocava foto e preço de uma oferta
  // já aprovada e ela continuava aprovada.
  test('oferta aprovada não muda de conteúdo e continua aprovada', async () => {
    await env.withSecurityRulesDisabled((c) =>
      updateDoc(doc(c.firestore(), 'a2_offers/ofA'), { status: 'approved' }),
    );
    const of = doc(db('donaA'), 'a2_offers/ofA');
    await assertFails(updateDoc(of, { title: 'Outra coisa', price: 1 }));
    await assertSucceeds(updateDoc(of, { title: 'Outra coisa', price: 1, status: 'pending' }));
  });

  // Revisor, 03/12: o update só conferia o storeId ANTIGO (`resource`).
  test('dona de A não passa a própria oferta para o nome da loja B', async () => {
    await assertFails(updateDoc(doc(db('donaA'), 'a2_offers/ofA'), { storeId: 'lojaB' }));
  });

  test('dona de A não cria nem mexe em oferta da loja B', async () => {
    await assertFails(
      setDoc(doc(db('donaA'), 'a2_offers/falsa'), { storeId: 'lojaB', status: 'pending' }),
    );
    await assertFails(updateDoc(doc(db('donaA'), 'a2_offers/ofB'), { title: 'X' }));
  });

  test('controle: dona retira a própria oferta', async () => {
    await assertSucceeds(deleteDoc(doc(db('donaA'), 'a2_offers/ofA')));
  });
});

// ---------------------------------------------------------------------------
// L12 (revisor, 07/12): o bloqueio é `users/{uid}.blocked`. O bloqueado
// apagava o próprio documento e o recriava sem o campo — desbloqueado.
describe('usuário bloqueado não se desbloqueia', () => {
  // L30: o perfil não guarda mais a loja (`storeId`), e sim a lista das
  // lojas em que a pessoa entrou (`lojas`).
  const perfil = (extra = {}) => ({
    name: 'João',
    email: 'joao@x.com',
    lojas: ['lojaA'],
    ...extra,
  });
  const pôrPerfil = (uid, dados) =>
    env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), `users/${uid}`), dados));

  test('bloqueado não apaga o próprio perfil', async () => {
    await pôrPerfil('joao', perfil({ blocked: true }));
    await assertFails(deleteDoc(doc(db('joao'), 'users/joao')));
  });

  test('bloqueado não troca o perfil por um sem o campo (set sem merge)', async () => {
    await pôrPerfil('joao', perfil({ blocked: true }));
    await assertFails(setDoc(doc(db('joao'), 'users/joao'), perfil()));
  });

  test('perfil novo não nasce com `blocked` vindo do próprio usuário', async () => {
    await assertFails(setDoc(doc(db('ana'), 'users/ana'), perfil({ blocked: false })));
    await assertFails(setDoc(doc(db('ana'), 'users/ana'), perfil({ blocked: true })));
  });

  test('controle: perfil novo sem `blocked` (o saveData do app, com merge) é criado', async () => {
    await assertSucceeds(setDoc(doc(db('ana'), 'users/ana'), perfil(), { merge: true }));
  });

  test('controle: quem não está bloqueado apaga o próprio perfil (excluir conta)', async () => {
    await pôrPerfil('ana', perfil());
    await assertSucceeds(deleteDoc(doc(db('ana'), 'users/ana')));
    await pôrPerfil('bia', perfil({ blocked: false }));
    await assertSucceeds(deleteDoc(doc(db('bia'), 'users/bia')));
  });

  test('ninguém apaga o perfil de outra pessoa', async () => {
    await pôrPerfil('ana', perfil());
    await assertFails(deleteDoc(doc(db('joao'), 'users/ana')));
  });

  test('controle: bloqueado ainda edita o nome (sem mexer no campo)', async () => {
    await pôrPerfil('joao', perfil({ blocked: true }));
    await assertSucceeds(updateDoc(doc(db('joao'), 'users/joao'), { name: 'Jo' }));
  });

  test('controle: o superadmin bloqueia e desbloqueia', async () => {
    await pôrPerfil('joao', perfil());
    const ref = doc(db('admin'), 'users/joao');
    await assertSucceeds(updateDoc(ref, { blocked: true }));
    await assertSucceeds(updateDoc(ref, { blocked: false }));
  });
});

// ---------------------------------------------------------------------------
// L30 (15/12): cada loja tem os seus clientes, em `stores/{id}/customers/{uid}`,
// e uma conta pode ser cliente de várias. Loja A = AAL (donaA), loja B = Ju
// (donaB). Bia já é cliente das duas; Ana entra durante os testes.
describe('clientes por loja (L30)', () => {
  const EMAIL = 'ana@x.com';
  const ana = () => db('ana', { email: EMAIL, email_verified: true });
  const cadastro = (extra = {}) => ({
    name: 'Ana',
    email: EMAIL,
    photoUrl: '',
    createdAt: 1,
    lastSeenAt: 1,
    emailVerificado: true,
    ...extra,
  });
  const semRegra = (fn) => env.withSecurityRulesDisabled((c) => fn(c.firestore()));
  const pôr = (caminho, dados) => semRegra((f) => setDoc(doc(f, caminho), dados));
  const pedido = (uid) => ({ user: uid, locationId: 'principal' });

  beforeEach(async () => {
    // O app sempre cria users/{uid} antes de a pessoa entrar numa loja.
    await pôr('users/ana', { name: 'Ana', email: EMAIL });
    await pôr('users/bia', { name: 'Bia', email: 'bia@x.com' });
    // Funcionária da B com "Ver clientes" ligada; func1 (só pedidos) não tem.
    await pôr('stores/lojaB/staff/func2', { perms: { customers: true }, locationIds: [] });
    await pôr('stores/lojaA/customers/bia', { name: 'Bia', email: 'bia@x.com' });
    await pôr('stores/lojaB/customers/bia', { name: 'Bia', email: 'bia@x.com' });
    await pôr('stores/lojaB/customers/bia/cart/i1', { productId: 'p1', quantity: 1 });
    await pôr('stores/lojaB/customers/bia/favorites/p1', { productId: 'p1' });
    await pôr('stores/lojaA/customers/bia/cart/i1', { productId: 'pA', quantity: 1 });
    await pôr('stores/lojaA/orders/oA', pedido('bia'));
    await pôr('stores/lojaB/orders/oB', pedido('bia'));
  });

  // ---- 1) quem cria, atualiza e apaga ----
  test('a pessoa entra nas duas lojas e aparece na lista de cada uma', async () => {
    await assertSucceeds(setDoc(doc(ana(), 'stores/lojaA/customers/ana'), cadastro()));
    await assertSucceeds(setDoc(doc(ana(), 'stores/lojaB/customers/ana'), cadastro()));
    const listaA = await assertSucceeds(getDocs(collection(db('donaA'), 'stores/lojaA/customers')));
    const listaB = await assertSucceeds(getDocs(collection(db('donaB'), 'stores/lojaB/customers')));
    assert.deepEqual(listaA.docs.map((d) => d.id).sort(), ['ana', 'bia']);
    assert.deepEqual(listaB.docs.map((d) => d.id).sort(), ['ana', 'bia']);
  });

  // Revisão da L30 (Head): sem users/{uid} a pessoa sumiria do painel e não
  // poderia ser bloqueada. Negado, sem erro de avaliação; apagar continua livre.
  test('sem documento em users/: não entra, não atualiza, não é cliente; apaga o seu', async () => {
    await semRegra((f) => deleteDoc(doc(f, 'users/ana')));
    await assertFails(setDoc(doc(ana(), 'stores/lojaA/customers/ana'), cadastro()));
    await pôr('stores/lojaA/customers/ana', cadastro());
    await assertFails(updateDoc(doc(ana(), 'stores/lojaA/customers/ana'), { lastSeenAt: 2 }));
    await assertFails(setDoc(doc(ana(), 'stores/lojaA/orders/novo'), pedido('ana')));
    await assertSucceeds(deleteDoc(doc(ana(), 'stores/lojaA/customers/ana')));
  });

  test('o login com maiúsculas grava o e-mail em minúsculas', async () => {
    const maiusc = db('ana', { email: 'Ana@X.com', email_verified: true });
    const ref = doc(maiusc, 'stores/lojaA/customers/ana');
    await assertFails(setDoc(ref, cadastro({ email: 'Ana@X.com' })));
    await assertFails(setDoc(ref, cadastro({ email: 'ANA@x.com' })));
    await assertSucceeds(setDoc(ref, cadastro({ email: 'ana@x.com' })));
  });

  // Revisão da L30 (Head): o cadastro diz se o e-mail foi confirmado, e o
  // valor vem do login (não dá para forjar). A L31 só põe na equipe quem tem true.
  test('emailVerificado: login não confirmado grava false, não true', async () => {
    const naoConf = db('ana', { email: EMAIL, email_verified: false });
    const ref = doc(naoConf, 'stores/lojaA/customers/ana');
    await assertFails(setDoc(ref, cadastro({ emailVerificado: true })));
    await assertSucceeds(setDoc(ref, cadastro({ emailVerificado: false })));
    await assertFails(updateDoc(ref, { emailVerificado: true }));
  });

  test('emailVerificado: login confirmado não grava false', async () => {
    await assertFails(
      setDoc(doc(ana(), 'stores/lojaA/customers/ana'), cadastro({ emailVerificado: false })),
    );
  });

  test('emailVerificado: token sem o campo conta como não confirmado', async () => {
    const semCampo = db('ana', { email: EMAIL });
    const ref = doc(semCampo, 'stores/lojaA/customers/ana');
    await assertFails(setDoc(ref, cadastro({ emailVerificado: true })));
    await assertSucceeds(setDoc(ref, cadastro({ emailVerificado: false })));
  });

  test('emailVerificado é obrigatório e booleano', async () => {
    const { emailVerificado, ...semOCampo } = cadastro();
    await assertFails(setDoc(doc(ana(), 'stores/lojaA/customers/ana'), semOCampo));
    await assertFails(
      setDoc(doc(ana(), 'stores/lojaA/customers/ana'), cadastro({ emailVerificado: 'true' })),
    );
  });

  test('e-mail trocado é negado (no cadastro e depois)', async () => {
    await assertFails(
      setDoc(doc(ana(), 'stores/lojaA/customers/ana'), cadastro({ email: 'outra@x.com' })),
    );
    // Login sem e-mail (anônimo, telefone) também não cadastra.
    await assertFails(setDoc(doc(db('ana'), 'stores/lojaA/customers/ana'), cadastro()));
    await assertSucceeds(setDoc(doc(ana(), 'stores/lojaA/customers/ana'), cadastro()));
    await assertFails(
      updateDoc(doc(ana(), 'stores/lojaA/customers/ana'), { email: 'outra@x.com' }),
    );
  });

  test('ninguém cria o cadastro em nome de outra pessoa', async () => {
    await assertFails(setDoc(doc(ana(), 'stores/lojaA/customers/carla'), cadastro()));
    await assertFails(setDoc(doc(db('donaA'), 'stores/lojaA/customers/ana'), cadastro()));
    await assertFails(setDoc(doc(db('admin'), 'stores/lojaA/customers/ana'), cadastro()));
    await assertFails(setDoc(doc(db(null), 'stores/lojaA/customers/ana'), cadastro()));
  });

  test('só os campos da ficha', async () => {
    await assertFails(setDoc(doc(ana(), 'stores/lojaA/customers/ana'), cadastro({ cpf: '123' })));
    await assertFails(
      setDoc(doc(ana(), 'stores/lojaA/customers/ana'), cadastro({ blocked: false })),
    );
    await assertSucceeds(setDoc(doc(ana(), 'stores/lojaA/customers/ana'), cadastro()));
    await assertFails(updateDoc(doc(ana(), 'stores/lojaA/customers/ana'), { vip: true }));
  });

  test('conta bloqueada não entra em loja nenhuma', async () => {
    await pôr('users/ana', { name: 'Ana', email: EMAIL, blocked: true });
    await assertFails(setDoc(doc(ana(), 'stores/lojaA/customers/ana'), cadastro()));
    await assertFails(setDoc(doc(ana(), 'stores/lojaB/customers/ana'), cadastro()));
  });

  test('controle: conta com perfil e não bloqueada entra', async () => {
    await pôr('users/ana', { name: 'Ana', email: EMAIL, blocked: false });
    await assertSucceeds(setDoc(doc(ana(), 'stores/lojaA/customers/ana'), cadastro()));
  });

  test('loja desativada não recebe cadastro', async () => {
    await semRegra((f) => updateDoc(doc(f, 'stores/lojaA'), { active: false }));
    await assertFails(setDoc(doc(ana(), 'stores/lojaA/customers/ana'), cadastro()));
  });

  test('a pessoa atualiza o seu e apaga (apagar vale também com a loja desativada)', async () => {
    const ref = doc(ana(), 'stores/lojaA/customers/ana');
    await assertSucceeds(setDoc(ref, cadastro()));
    await assertSucceeds(updateDoc(ref, { name: 'Ana Maria', lastSeenAt: 2 }));
    await semRegra((f) => updateDoc(doc(f, 'stores/lojaA'), { active: false }));
    await assertFails(updateDoc(ref, { lastSeenAt: 3 }));
    await assertSucceeds(deleteDoc(ref));
  });

  test('bloqueada depois do cadastro não atualiza mais', async () => {
    const ref = doc(ana(), 'stores/lojaA/customers/ana');
    await assertSucceeds(setDoc(ref, cadastro()));
    await pôr('users/ana', { name: 'Ana', email: EMAIL, blocked: true });
    await assertFails(updateDoc(ref, { lastSeenAt: 2 }));
  });

  test('ninguém mais altera ou apaga o cadastro da pessoa', async () => {
    for (const quem of ['donaB', 'func2', 'admin', 'ana']) {
      await assertFails(updateDoc(doc(db(quem), 'stores/lojaB/customers/bia'), { name: 'X' }));
      await assertFails(deleteDoc(doc(db(quem), 'stores/lojaB/customers/bia')));
    }
  });

  // ---- 2) quem lê e lista ----
  test('leem: a pessoa, a dona, o superadmin e o funcionário com "customers"', async () => {
    for (const quem of ['bia', 'donaB', 'admin', 'func2']) {
      await assertSucceeds(getDoc(doc(db(quem), 'stores/lojaB/customers/bia')));
    }
  });

  test('não leem: funcionário sem "customers", outro cliente, quem não entrou', async () => {
    for (const quem of ['func1', 'ana', null]) {
      await assertFails(getDoc(doc(db(quem), 'stores/lojaB/customers/bia')));
    }
  });

  test('listar: só a dona, o superadmin e quem tem "customers"', async () => {
    for (const quem of ['donaB', 'admin', 'func2']) {
      await assertSucceeds(getDocs(collection(db(quem), 'stores/lojaB/customers')));
    }
    for (const quem of ['func1', 'bia', 'ana', null]) {
      await assertFails(getDocs(collection(db(quem), 'stores/lojaB/customers')));
    }
  });

  test('não há lista de clientes por fora da loja (collectionGroup)', async () => {
    for (const quem of ['donaA', 'donaB', 'func2', 'admin', 'bia']) {
      await assertFails(getDocs(collectionGroup(db(quem), 'customers')));
      await assertFails(
        getDocs(query(collectionGroup(db(quem), 'customers'), where('email', '==', 'bia@x.com'))),
      );
    }
  });

  // ---- uma loja não lê a outra, mesmo com cliente em comum ----
  test('dona da AAL não lê nem lista cliente, carrinho ou pedido da Ju', async () => {
    const a = db('donaA');
    await assertFails(getDoc(doc(a, 'stores/lojaB/customers/bia')));
    await assertFails(getDocs(collection(a, 'stores/lojaB/customers')));
    await assertFails(getDoc(doc(a, 'stores/lojaB/customers/bia/cart/i1')));
    await assertFails(getDocs(collection(a, 'stores/lojaB/customers/bia/cart')));
    await assertFails(getDoc(doc(a, 'stores/lojaB/customers/bia/favorites/p1')));
    await assertFails(getDoc(doc(a, 'stores/lojaB/orders/oB')));
    await assertFails(getDocs(collection(a, 'stores/lojaB/orders')));
    // Controle: o cadastro da Bia na própria AAL ela lê.
    await assertSucceeds(getDoc(doc(a, 'stores/lojaA/customers/bia')));
  });

  test('e o contrário: a dona e a equipe da Ju não leem nada da AAL', async () => {
    for (const quem of ['donaB', 'func2', 'func1']) {
      const b = db(quem);
      await assertFails(getDoc(doc(b, 'stores/lojaA/customers/bia')));
      await assertFails(getDocs(collection(b, 'stores/lojaA/customers')));
      await assertFails(getDoc(doc(b, 'stores/lojaA/customers/bia/cart/i1')));
      await assertFails(getDoc(doc(b, 'stores/lojaA/orders/oA')));
    }
  });

  // ---- 3) carrinho e favoritos ----
  test('carrinho e favoritos: nem a dona, nem funcionário, nem o superadmin', async () => {
    for (const quem of ['donaB', 'func2', 'func1', 'admin', 'ana', null]) {
      const f = db(quem);
      await assertFails(getDoc(doc(f, 'stores/lojaB/customers/bia/cart/i1')));
      await assertFails(getDocs(collection(f, 'stores/lojaB/customers/bia/cart')));
      await assertFails(getDoc(doc(f, 'stores/lojaB/customers/bia/favorites/p1')));
      await assertFails(
        setDoc(doc(f, 'stores/lojaB/customers/bia/cart/i2'), { productId: 'p1', quantity: 9 }),
      );
    }
  });

  test('a pessoa usa o próprio carrinho e favoritos, mesmo sem cadastro na loja', async () => {
    const f = ana();
    await assertSucceeds(
      setDoc(doc(f, 'stores/lojaB/customers/ana/cart/i1'), { productId: 'p1', quantity: 2 }),
    );
    await assertSucceeds(getDocs(collection(f, 'stores/lojaB/customers/ana/cart')));
    await assertSucceeds(
      setDoc(doc(f, 'stores/lojaB/customers/ana/favorites/p1'), { productId: 'p1' }),
    );
    await assertSucceeds(deleteDoc(doc(f, 'stores/lojaB/customers/ana/favorites/p1')));
    await assertSucceeds(getDocs(collection(db('bia'), 'stores/lojaB/customers/bia/favorites')));
  });

  test('outra subcoleção dentro do cliente é negada', async () => {
    await assertFails(setDoc(doc(ana(), 'stores/lojaB/customers/ana/notas/n1'), { x: 1 }));
  });

  // ---- 4) pedido: desde a L34 ninguém cria pelo app (veja o bloco da L34) ----
  test('cliente das duas lojas não cria pedido em nenhuma (L34)', async () => {
    for (const loja of ['lojaA', 'lojaB']) {
      await assertFails(setDoc(doc(db('bia'), `stores/${loja}/orders/novo`), pedido('bia')));
    }
  });

  test('sem cadastro na loja não faz pedido (o storeId antigo do perfil não vale)', async () => {
    await pôr('users/ana', { name: 'Ana', email: EMAIL, storeId: 'lojaB' });
    await assertFails(setDoc(doc(ana(), 'stores/lojaB/orders/novo'), pedido('ana')));
  });

  test('cadastrada e depois bloqueada não faz pedido', async () => {
    await pôr('users/bia', { name: 'Bia', email: 'bia@x.com', blocked: true });
    await assertFails(setDoc(doc(db('bia'), 'stores/lojaB/orders/novo'), pedido('bia')));
  });

  // ---- 5) e 6) users/{uid} ----
  test('a equipe deixa de ler users/{uid} (nem com storeId da loja)', async () => {
    await pôr('users/bia', {
      name: 'Bia',
      email: 'bia@x.com',
      storeId: 'lojaB',
      lojas: ['lojaA', 'lojaB'],
    });
    for (const quem of ['donaB', 'func2', 'func1', 'donaA']) {
      await assertFails(getDoc(doc(db(quem), 'users/bia')));
    }
    await assertFails(
      getDocs(
        query(
          collection(db('donaB'), 'users'),
          where('storeId', '==', 'lojaB'),
          where('email', '==', 'bia@x.com'),
        ),
      ),
    );
    // Controle: a própria pessoa e o superadmin leem.
    await assertSucceeds(getDoc(doc(db('bia'), 'users/bia')));
    await assertSucceeds(getDoc(doc(db('admin'), 'users/bia')));
  });

  test('`lojas` só a pessoa grava, e é uma lista', async () => {
    await pôr('users/bia', { name: 'Bia', email: 'bia@x.com', lojas: ['lojaA'] });
    for (const quem of ['donaB', 'func2', 'admin']) {
      await assertFails(updateDoc(doc(db(quem), 'users/bia'), { lojas: ['lojaA', 'lojaB'] }));
    }
    await assertFails(updateDoc(doc(db('bia'), 'users/bia'), { lojas: 'lojaB' }));
    await assertSucceeds(updateDoc(doc(db('bia'), 'users/bia'), { lojas: ['lojaA', 'lojaB'] }));
    await assertFails(setDoc(doc(db('carla'), 'users/carla'), { name: 'C', lojas: 'x' }));
    await assertSucceeds(setDoc(doc(db('carla'), 'users/carla'), { name: 'C', lojas: ['lojaA'] }));
  });
});

// ---------------------------------------------------------------------------
// L34 (16/12): sem pagamento no site, a compra termina no WhatsApp da loja.
// O cliente não grava pedido, contador nem produto; a equipe continua
// editando produto e estoque e atendendo pedido; o cliente lê os próprios
// pedidos e responde à troca de entrega.
describe('fim da compra pelo WhatsApp (L34)', () => {
  const semRegra = (fn) => env.withSecurityRulesDisabled((c) => fn(c.firestore()));
  const pôr = (caminho, dados) => semRegra((f) => setDoc(doc(f, caminho), dados));
  const tamanhos = (estoque, preco = 10) => [
    { name: 'M', price: preco, stockByLocation: { principal: estoque } },
  ];
  const pedido = (uid, extra = {}) => ({
    user: uid,
    locationId: 'principal',
    status: 1,
    price: 30,
    items: [{ pid: 'p1', size: 'M', quantity: 1, price: 10 }],
    ...extra,
  });
  const proposta = (status = 'pending') => ({
    method: 'entrega_propria',
    fee: 10,
    previousMethod: 'correios',
    previousFee: 20,
    note: '',
    status,
  });

  beforeEach(async () => {
    // Bia: cliente cadastrada na loja B, com perfil e não bloqueada.
    await pôr('users/bia', { name: 'Bia', email: 'bia@x.com' });
    await pôr('stores/lojaB/customers/bia', { name: 'Bia', email: 'bia@x.com' });
    await pôr('stores/lojaB/products/p1', { name: 'Blusa', sizes: tamanhos(5) });
    await pôr('stores/lojaB/staff/estoque', { perms: { stock: true }, locationIds: [] });
    await pôr('stores/lojaB/staff/editor', { perms: { productsEdit: true }, locationIds: [] });
    await pôr('stores/lojaB/orders/daBia', pedido('bia'));
    await pôr('stores/lojaB/orders/daBiaTroca', pedido('bia', { deliveryChange: proposta() }));
  });

  // ---- pedido ----
  test('cliente cadastrada não cria pedido, nem em nome próprio', async () => {
    await assertFails(setDoc(doc(db('bia'), 'stores/lojaB/orders/novo'), pedido('bia')));
    await assertFails(setDoc(doc(db('bia'), 'stores/lojaB/orders/99'), pedido('bia')));
  });

  test('ninguém cria pedido pelo app: dona, funcionária, painel ou visitante', async () => {
    for (const quem of ['donaB', 'func1', 'admin', null]) {
      await assertFails(setDoc(doc(db(quem), 'stores/lojaB/orders/novo'), pedido('bia')));
    }
  });

  test('cliente lê os próprios pedidos e não o de outra pessoa', async () => {
    await assertSucceeds(getDoc(doc(db('bia'), 'stores/lojaB/orders/daBia')));
    await assertFails(getDoc(doc(db('bia'), 'stores/lojaB/orders/o1')));
    await assertSucceeds(
      getDocs(query(collection(db('bia'), 'stores/lojaB/orders'), where('user', '==', 'bia'))),
    );
    await assertFails(getDocs(collection(db('bia'), 'stores/lojaB/orders')));
  });

  test('cliente responde à troca de entrega (só o status)', async () => {
    const ref = doc(db('bia'), 'stores/lojaB/orders/daBiaTroca');
    await assertFails(updateDoc(ref, { 'deliveryChange.status': 'accepted', price: 1 }));
    await assertFails(updateDoc(ref, { 'deliveryChange.fee': 0 }));
    await assertFails(updateDoc(ref, { status: 3 }));
    await assertSucceeds(updateDoc(ref, { 'deliveryChange.status': 'accepted' }));
    // Já respondida: não muda de novo.
    await assertFails(updateDoc(ref, { 'deliveryChange.status': 'rejected' }));
  });

  test('cliente não mexe em pedido sem proposta pendente', async () => {
    await assertFails(
      updateDoc(doc(db('bia'), 'stores/lojaB/orders/daBia'), { status: 0 }),
    );
  });

  test('a equipe atende o pedido (status) e a dona cancela devolvendo o estoque', async () => {
    await assertSucceeds(
      updateDoc(doc(db('func1'), 'stores/lojaB/orders/daBia'), { status: 2 }),
    );
    // Order.cancel: status 0 e o estoque volta ao produto.
    await assertSucceeds(updateDoc(doc(db('donaB'), 'stores/lojaB/orders/daBia'), { status: 0 }));
    await assertSucceeds(
      updateDoc(doc(db('donaB'), 'stores/lojaB/products/p1'), {
        sizes: tamanhos(6),
        updatedAt: 1,
      }),
    );
  });

  // ---- contador ----
  test('cliente não lê nem escreve contador', async () => {
    const ref = doc(db('bia'), 'stores/lojaB/counters/ordercounter');
    await assertFails(getDoc(ref));
    await assertFails(setDoc(ref, { current: 1 }));
    await assertFails(getDoc(doc(db('bia'), 'stores/lojaB/counters/orders')));
    await assertFails(updateDoc(doc(db('bia'), 'stores/lojaB/counters/orders'), { next: 2 }));
  });

  test('a equipe lê e escreve o contador; outra loja e o visitante não', async () => {
    await assertSucceeds(getDoc(doc(db('donaB'), 'stores/lojaB/counters/orders')));
    await assertSucceeds(setDoc(doc(db('func1'), 'stores/lojaB/counters/orders'), { next: 2 }));
    await assertFails(setDoc(doc(db('donaA'), 'stores/lojaB/counters/orders'), { next: 3 }));
    await assertFails(getDoc(doc(db(null), 'stores/lojaB/counters/orders')));
  });

  // ---- produto ----
  test('cliente não altera `sizes` (estoque) nem o preço', async () => {
    const ref = doc(db('bia'), 'stores/lojaB/products/p1');
    await assertFails(updateDoc(ref, { sizes: tamanhos(4), updatedAt: 1 }));
    await assertFails(updateDoc(ref, { sizes: tamanhos(4) }));
    await assertFails(updateDoc(ref, { sizes: tamanhos(5, 0.01), updatedAt: 1 }));
    await assertFails(updateDoc(ref, { name: 'Grátis' }));
    await assertFails(setDoc(doc(db('bia'), 'stores/lojaB/products/novo'), { name: 'X', sizes: [] }));
    // Controle: ela lê o produto (catálogo é público).
    await assertSucceeds(getDoc(ref));
  });

  test('a equipe edita produto e estoque', async () => {
    await assertSucceeds(
      updateDoc(doc(db('estoque'), 'stores/lojaB/products/p1'), {
        sizes: tamanhos(9),
        updatedAt: 2,
      }),
    );
    await assertSucceeds(
      updateDoc(doc(db('editor'), 'stores/lojaB/products/p1'), {
        name: 'Blusa nova',
        sizes: tamanhos(9, 12.5),
      }),
    );
    await assertSucceeds(
      updateDoc(doc(db('donaB'), 'stores/lojaB/products/p1'), { sizes: tamanhos(1, 11) }),
    );
    // Quem só atende pedido não mexe no estoque.
    await assertFails(
      updateDoc(doc(db('func1'), 'stores/lojaB/products/p1'), { sizes: tamanhos(0) }),
    );
  });
});

describe('história do estoque (L38)', () => {
  const semRegra = (fn) => env.withSecurityRulesDisabled((c) => fn(c.firestore()));
  const pôr = (caminho, dados) => semRegra((f) => setDoc(doc(f, caminho), dados));
  const movimento = { productId: 'p1', nome: 'Blusa', variante: 'M', locationId: 'principal', antes: 5, depois: 2, delta: -3, motivo: 'venda_balcao', por: 'donaB', em: 1 };
  const mes = { entrou: 0, vendeu: 3, perdeu: 0, variacaoDoValorEmCentavos: -3000 };
  const tamanhos = (estoque) => [{ name: 'M', price: 10, stockByLocation: { principal: estoque } }];

  beforeEach(async () => {
    await pôr('stores/lojaB/stockMoves/ev1-0', movimento);
    await pôr('stores/lojaB/stockMonths/2026-12', mes);
    await pôr('stores/lojaB/stockMonths/2026-12/produtos/p1', { nome: 'Blusa', entrou: 0, vendeu: 3, perdeu: 0 });
    await pôr('stores/lojaB/stockEventos/ev1', { em: 1 });
    await pôr('stores/lojaB/staff/estoque', { perms: { stock: true }, locationIds: [] });
    await pôr('stores/lojaB/staff/vendas', { perms: { orders: true, customers: true }, locationIds: [] });
    await pôr('users/bia', { name: 'Bia', email: 'bia@x.com' });
    await pôr('stores/lojaB/customers/bia', { name: 'Bia', email: 'bia@x.com' });
  });

  const caminhos = ['stores/lojaB/stockMoves/ev1-0', 'stores/lojaB/stockMonths/2026-12', 'stores/lojaB/stockMonths/2026-12/produtos/p1'];

  test('a dona, quem tem estoque e o painel leem', async () => {
    for (const quem of ['donaB', 'estoque', 'admin']) {
      for (const c of caminhos) await assertSucceeds(getDoc(doc(db(quem), c)));
      await assertSucceeds(getDocs(collection(db(quem), 'stores/lojaB/stockMoves')));
      await assertSucceeds(getDocs(collection(db(quem), 'stores/lojaB/stockMonths')));
    }
  });

  // As consultas de `lib/services/giro_firestore.dart` (L40), como estão lá.
  test('os gráficos leem com a permissão de estoque, e o emulador aceita as consultas', async () => {
    await pôr('stores/lojaB/stockMonths/2026-10', { ...mes, vendeu: 1 });
    await pôr('stores/lojaB/stockMonths/2026-12/produtos/p2', { nome: 'Saia', entrou: 0, vendeu: 9, perdeu: 0 });
    await pôr('stores/lojaB/stockMonths/2026-12/produtos/p3', { nome: 'Meia', entrou: 4, vendeu: 0, perdeu: 0 });
    await pôr('stores/lojaB/stockMoves/ev0-0', { ...movimento, em: 0, antes: 7, ordem: 'p1|2026-11-01T10:00:00.000Z|ev0-0' });
    await pôr('stores/lojaB/stockMoves/ev2-0', { ...movimento, em: 2, ordem: 'p1|2026-12-20T10:00:00.000Z|ev2-0' });
    await pôr('stores/lojaB/stockMoves/ev3-0', { ...movimento, em: 3, productId: 'p10', ordem: 'p10|2026-12-21T10:00:00.000Z|ev3-0' });
    const ids = async (q) => (await assertSucceeds(getDocs(q))).docs.map((d) => d.id);
    const consultas = (f) => {
      const meses = collection(f, 'stores/lojaB/stockMonths');
      const produtos = collection(f, 'stores/lojaB/stockMonths/2026-12/produtos');
      const moves = collection(f, 'stores/lojaB/stockMoves');
      const doP1 = (desde) => [where('ordem', '>=', `p1|${desde}`), where('ordem', '<', 'p1|\uf8ff'), orderBy('ordem')];
      return {
        meses: query(meses, where(documentId(), '>=', '2026-11')),
        vendidos: query(produtos, where('vendeu', '>', 0), orderBy('vendeu', 'desc'), limit(10)),
        primeiro: query(moves, orderBy('em'), limit(1)),
        desde: query(moves, ...doP1('2026-12-01T00:00:00.000Z')),
        primeiroDoProduto: query(moves, ...doP1(''), limit(1)),
      };
    };
    for (const quem of ['donaB', 'estoque']) {
      const q = consultas(db(quem));
      assert.deepEqual(await ids(q.meses), ['2026-12']);
      assert.deepEqual(await ids(q.vendidos), ['p2', 'p1']);
      assert.deepEqual(await ids(q.primeiro), ['ev0-0']);
      assert.deepEqual(await ids(q.desde), ['ev2-0']);
      assert.deepEqual(await ids(q.primeiroDoProduto), ['ev0-0']);
    }
    for (const q of Object.values(consultas(db('vendas')))) await assertFails(getDocs(q));
  });

  test('funcionário sem estoque, cliente, outra loja e visitante não leem', async () => {
    for (const quem of ['vendas', 'func1', 'bia', 'donaA', null]) {
      for (const c of caminhos) await assertFails(getDoc(doc(db(quem), c)));
      await assertFails(getDocs(collection(db(quem), 'stores/lojaB/stockMoves')));
    }
  });

  test('ninguém grava nem apaga a história, nem a dona nem o painel', async () => {
    for (const quem of ['donaB', 'estoque', 'admin']) {
      await assertFails(setDoc(doc(db(quem), 'stores/lojaB/stockMoves/novo'), movimento));
      await assertFails(updateDoc(doc(db(quem), 'stores/lojaB/stockMoves/ev1-0'), { delta: 0 }));
      await assertFails(deleteDoc(doc(db(quem), 'stores/lojaB/stockMoves/ev1-0')));
      await assertFails(setDoc(doc(db(quem), 'stores/lojaB/stockMonths/2026-12'), { vendeu: 0 }));
      await assertFails(deleteDoc(doc(db(quem), 'stores/lojaB/stockMonths/2026-12')));
      await assertFails(setDoc(doc(db(quem), 'stores/lojaB/stockMonths/2026-12/produtos/p1'), { vendeu: 0 }));
    }
  });

  test('a marca de evento contado ninguém lê nem grava', async () => {
    for (const quem of ['donaB', 'estoque', 'admin']) {
      await assertFails(getDoc(doc(db(quem), 'stores/lojaB/stockEventos/ev1')));
      await assertFails(deleteDoc(doc(db(quem), 'stores/lojaB/stockEventos/ev1')));
      await assertFails(setDoc(doc(db(quem), 'stores/lojaB/stockEventos/ev2'), { em: 2 }));
    }
  });

  test('quem tem estoque grava `mudanca` junto com `sizes`', async () => {
    await assertSucceeds(
      updateDoc(doc(db('estoque'), 'stores/lojaB/products/p1'), {
        sizes: tamanhos(7),
        mudanca: { id: 'm1', motivo: 'entrada' },
        edicoes: ['m1'],
        updatedAt: 1,
      }),
    );
    await assertSucceeds(
      updateDoc(doc(db('donaB'), 'stores/lojaB/products/p1'), {
        sizes: tamanhos(4),
        mudanca: { id: 'm2', motivo: 'venda_balcao' },
      }),
    );
  });

  test('quem não tem estoque não grava `mudanca`; cliente também não', async () => {
    for (const quem of ['vendas', 'bia', 'donaA']) {
      await assertFails(
        updateDoc(doc(db(quem), 'stores/lojaB/products/p1'), { mudanca: { id: 'x', motivo: 'perda' } }),
      );
    }
  });
});

// ---------------------------------------------------------------------------
// L28 (29/12): "Já paguei" — o cliente marca a hora do aviso no próprio
// pedido aguardando pagamento, uma vez. Não muda situação, valor nem status.
describe('"Já paguei" no pedido (L28)', () => {
  const pôr = (caminho, dados) =>
    env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), caminho), dados));
  const pagamento = (extra = {}) => ({
    forma: 'pix_loja',
    situacao: 'aguardando',
    valor: 30,
    identificador: 'LOJAB7',
    copiaECola: '000201',
    recebedor: 'BIA',
    whatsappDaLoja: '5551999998888',
    chaveDaTentativa: 'abcdefgh12',
    ...extra,
  });
  const pedido = (uid, extra = {}) => ({
    user: uid,
    locationId: 'principal',
    status: 4,
    price: 30,
    items: [{ pid: 'p1', size: 'M', quantity: 1, price: 30 }],
    pagamento: pagamento(),
    ...extra,
  });
  const avisar = (quem, id, extra = {}) =>
    updateDoc(doc(db(quem), `stores/lojaB/orders/${id}`), {
      'pagamento.clienteAvisouEm': serverTimestamp(),
      ...extra,
    });

  beforeEach(async () => {
    await pôr('stores/lojaB/orders/p4', pedido('bia'));
    await pôr('stores/lojaB/orders/confirmado', pedido('bia', {
      status: 1,
      pagamento: pagamento({ situacao: 'confirmado' }),
    }));
    await pôr('stores/lojaB/orders/cancelado', pedido('bia', { status: 0 }));
    await pôr('stores/lojaB/orders/antigo', {
      user: 'bia', locationId: 'principal', status: 4, price: 30,
    });
  });

  test('o dono do pedido avisa uma vez, com a hora do servidor', async () => {
    await assertSucceeds(avisar('bia', 'p4'));
    // Já avisou: não grava de novo.
    await assertFails(avisar('bia', 'p4'));
  });

  test('hora escolhida pelo cliente não vale', async () => {
    await assertFails(
      updateDoc(doc(db('bia'), 'stores/lojaB/orders/p4'), {
        'pagamento.clienteAvisouEm': new Date(2026, 0, 1),
      }),
    );
  });

  test('não muda situação, valor, status nem outro campo junto', async () => {
    await assertFails(avisar('bia', 'p4', { 'pagamento.situacao': 'confirmado' }));
    await assertFails(avisar('bia', 'p4', { 'pagamento.valor': 1 }));
    await assertFails(avisar('bia', 'p4', { status: 1 }));
    await assertFails(avisar('bia', 'p4', { price: 1 }));
    await assertFails(
      updateDoc(doc(db('bia'), 'stores/lojaB/orders/p4'), { 'pagamento.situacao': 'confirmado' }),
    );
  });

  test('outro cliente e visitante não avisam', async () => {
    await assertFails(avisar('cliB', 'p4'));
    await assertFails(avisar(null, 'p4'));
  });

  test('pedido confirmado, cancelado ou sem pagamento: não avisa', async () => {
    await assertFails(avisar('bia', 'confirmado'));
    await assertFails(avisar('bia', 'cancelado'));
    await assertFails(avisar('bia', 'antigo'));
  });
});

describe('confirmar o Pix no painel (L25)', () => {
  const pôr = (caminho, dados) =>
    env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), caminho), dados));
  const pedido = (extra = {}) => ({
    user: 'bia',
    locationId: 'principal',
    status: 4,
    price: 30,
    pagamento: { forma: 'pix_loja', situacao: 'aguardando', valor: 30 },
    ...extra,
  });
  const confirmar = (quem, extra = {}) =>
    updateDoc(doc(db(quem), 'stores/lojaB/orders/pix'), {
      status: 1,
      'pagamento.situacao': 'confirmado',
      'pagamento.confirmadoPor': quem,
      'pagamento.confirmadoEm': serverTimestamp(),
      ...extra,
    });

  beforeEach(async () => {
    await pôr('stores/lojaB/orders/pix', pedido());
    await pôr('stores/lojaB/orders/pago', pedido({
      status: 1,
      pagamento: {
        forma: 'pix_loja',
        situacao: 'confirmado',
        valor: 30,
        confirmadoPor: 'func1',
        confirmadoEm: new Date('2026-12-29T12:00:00Z'),
      },
    }));
  });

  test('a equipe confirma em seu nome, com a hora do servidor', async () => {
    await assertSucceeds(confirmar('func1'));
  });

  test('em nome de outro ou com hora escolhida, não', async () => {
    await assertFails(confirmar('func1', { 'pagamento.confirmadoPor': 'donaB' }));
    await assertFails(confirmar('func1', {
      'pagamento.confirmadoEm': new Date('2026-12-01T12:00:00Z'),
    }));
    await assertFails(updateDoc(doc(db('func1'), 'stores/lojaB/orders/pix'), {
      status: 1,
      'pagamento.situacao': 'confirmado',
    }));
  });

  test('depois de confirmado, quem e quando não mudam; o resto segue', async () => {
    const ref = (quem) => doc(db(quem), 'stores/lojaB/orders/pago');
    await assertSucceeds(updateDoc(ref('func1'), { status: 2 }));
    await assertFails(updateDoc(ref('donaB'), { 'pagamento.confirmadoPor': 'donaB' }));
    await assertFails(updateDoc(ref('func1'), {
      'pagamento.confirmadoEm': serverTimestamp(),
    }));
  });

  test('a confirmação não é desfeita, apagada nem refeita', async () => {
    const ref = (quem) => doc(db(quem), 'stores/lojaB/orders/pago');
    await assertFails(updateDoc(ref('func1'), { 'pagamento.situacao': 'aguardando' }));
    await assertFails(updateDoc(ref('func1'), {
      status: 4, 'pagamento.situacao': 'aguardando',
    }));
    await assertFails(updateDoc(ref('func1'), { pagamento: deleteField() }));
    await assertFails(updateDoc(ref('func1'), { pagamento: {} }));
    await assertFails(updateDoc(ref('func1'), { 'pagamento.valor': 1 }));
    await assertSucceeds(updateDoc(ref('func1'), { status: 0 }));
  });

  test('o Pix aguardando só anda confirmado; pode cancelar', async () => {
    const ref = () => doc(db('func1'), 'stores/lojaB/orders/pix');
    await assertFails(updateDoc(ref(), { status: 1 }));
    await assertFails(updateDoc(ref(), { status: 3 }));
    await assertFails(updateDoc(ref(), { status: 1, pagamento: deleteField() }));
    await assertFails(confirmar('func1', { status: 4 }));
    await assertFails(confirmar('func1', { 'pagamento.valor': 1 }));
    await assertSucceeds(updateDoc(ref(), { 'shipping.scheduledDate': new Date() }));
    await assertSucceeds(updateDoc(ref(), { status: 0 }));
  });

  test('pedido cancelado não volta', async () => {
    await pôr('stores/lojaB/orders/fim', pedido({ status: 0 }));
    const ref = doc(db('donaB'), 'stores/lojaB/orders/fim');
    await assertFails(updateDoc(ref, { status: 1 }));
    await assertFails(updateDoc(ref, { status: 4 }));
    await pôr('stores/lojaB/orders/fimAntigo', { user: 'bia', locationId: 'principal', status: 0 });
    await assertFails(
      updateDoc(doc(db('func1'), 'stores/lojaB/orders/fimAntigo'), { status: 2 }),
    );
  });

  test('pedido 4 antigo, sem pagamento, segue com "Avançar"', async () => {
    await pôr('stores/lojaB/orders/velho', { user: 'bia', locationId: 'principal', status: 4 });
    await assertSucceeds(
      updateDoc(doc(db('func1'), 'stores/lojaB/orders/velho'), { status: 1 }),
    );
  });

  test('pedido sem Pix: a equipe segue mexendo como antes', async () => {
    await assertSucceeds(
      updateDoc(doc(db('func1'), 'stores/lojaB/orders/o1'), { status: 1 }),
    );
  });
});
