// L13 — renomear a loja (loja_gi → aal) no EMULADOR do Firestore.
// Roda com: npm test (em tool/), que sobe o emulador e chama node --test.
'use strict';

const assert = require('node:assert/strict');
const { describe, it, beforeEach, after } = require('node:test');

if (!process.env.FIRESTORE_EMULATOR_HOST) {
  throw new Error('Só roda no emulador (FIRESTORE_EMULATOR_HOST).');
}

const admin = require('firebase-admin');
const { planejar, gravar, relatorio, lerArgs, ErroRenomear } = require('../renomear_loja');

const PROJETO = 'demo-renomear-loja';
admin.initializeApp({ projectId: PROJETO });
const db = admin.firestore();
const AGORA = admin.firestore.Timestamp.fromDate(new Date('2026-12-12T12:00:00Z'));
const FIM_GRATIS = admin.firestore.Timestamp.fromDate(new Date('2027-01-06T00:00:00Z'));

async function limpar() {
  const r = await fetch(
    `http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${PROJETO}/databases/(default)/documents`,
    { method: 'DELETE' },
  );
  assert.ok(r.ok, 'limpar o emulador');
}

async function semear() {
  const pôr = (p, d) => db.doc(p).set(d);
  await pôr('stores/loja_gi', {
    name: 'Loja Gi',
    slug: 'loja_gi',
    active: true,
    ownerUid: 'gi',
    masters: ['gi', 'socio'],
    plan: 'unica',
    subscription: { trialEndsAt: FIM_GRATIS, paidCycles: 0 },
    a2Connection: { estado: 'pedido' },
  });
  await pôr('stores/loja_gi/products/p1', {
    name: 'Camiseta AAL',
    images: ['https://firebasestorage.googleapis.com/v0/b/x/o/stores%2Floja_gi%2Fp1.jpg'],
  });
  await pôr('stores/loja_gi/products/p2', { name: 'Caneca', images: [] });
  await pôr('stores/loja_gi/staff/socio', { perms: { orders: true } });
  await pôr('stores/loja_gi/orders/o1', { status: 3, storeId: 'loja_gi' });
  await pôr('stores/loja_gi/orders/o2', { status: 0 });
  await pôr('stores/loja_gi/stats/2026-12/dias/12', { visitas: 4 });
  await pôr('users/gi', { name: 'Gi', storeId: 'loja_gi' });
  await pôr('users/cli', { name: 'Cliente', storeId: 'loja_gi' });
  await pôr('users/outro', { name: 'Outra loja', storeId: 'loja_ju' });
  await pôr('stores/loja_ju', { name: 'Loja Ju', active: true, masters: ['ju'] });
}

const args = { origem: 'loja_gi', destino: 'aal', nome: 'Always About Love' };

async function motivo(p) {
  try {
    await p;
  } catch (e) {
    assert.ok(e instanceof ErroRenomear, String(e));
    return e.message;
  }
  assert.fail('não recusou');
}

beforeEach(async () => {
  await limpar();
  await semear();
});

after(() => admin.app().delete());

describe('renomear loja (L13)', () => {
  it('sem --gravar só lista: documento, subcoleções com contagem e usuários', async () => {
    const plano = await planejar(db, args);
    const texto = relatorio(plano);
    assert.match(texto, /stores\/loja_gi → stores\/aal \("Always About Love"\)/);
    assert.match(texto, /products: 2/);
    assert.match(texto, /orders: 2/);
    assert.match(texto, /staff: 1/);
    assert.match(texto, /stats\/\*\/dias: 1/);
    assert.match(texto, /users com storeId=loja_gi: 2/);
    assert.match(texto, /fim do grátis: 2027-01-06/);
    assert.match(texto, /1 produto\(s\) com foto no caminho da loja_gi/);
    assert.deepEqual(plano.travas, []);
    // Nada gravado.
    assert.equal((await db.doc('stores/aal').get()).exists, false);
    assert.equal((await db.doc('stores/loja_gi').get()).get('active'), true);
  });

  it('com --gravar copia tudo, mantém dono, sócios, plano e grátis, e desativa a antiga', async () => {
    await gravar(db, await planejar(db, args), AGORA);
    const aal = (await db.doc('stores/aal').get()).data();
    assert.equal(aal.name, 'Always About Love');
    assert.equal(aal.slug, 'aal');
    assert.equal(aal.active, true);
    assert.equal(aal.ownerUid, 'gi');
    assert.deepEqual(aal.masters, ['gi', 'socio']);
    assert.equal(aal.plan, 'unica');
    assert.ok(aal.subscription.trialEndsAt.isEqual(FIM_GRATIS));
    assert.equal(aal.movedFrom, 'loja_gi');
    // A conexão com o A2 não vai junto.
    assert.equal(aal.a2Connection, undefined);
    assert.equal((await db.doc('stores/aal/products/p1').get()).get('name'), 'Camiseta AAL');
    assert.equal((await db.doc('stores/aal/staff/socio').get()).exists, true);
    assert.equal((await db.doc('stores/aal/orders/o1').get()).get('storeId'), 'aal');
    assert.equal((await db.doc('stores/aal/stats/2026-12/dias/12').get()).get('visitas'), 4);
    const gi = (await db.doc('stores/loja_gi').get()).data();
    assert.equal(gi.active, false);
    assert.equal(gi.movedTo, 'aal');
    // Os dados da antiga ficam.
    assert.equal((await db.doc('stores/loja_gi/products/p1').get()).exists, true);
    assert.equal((await db.doc('users/gi').get()).get('storeId'), 'aal');
    assert.equal((await db.doc('users/cli').get()).get('storeId'), 'aal');
    assert.equal((await db.doc('users/outro').get()).get('storeId'), 'loja_ju');
  });

  it('depois de terminada, rodar de novo não grava nada (a aal já vende e mudou)', async () => {
    await gravar(db, await planejar(db, args), AGORA);
    // A aal vive: estoque mudou, um produto saiu, entrou um pedido.
    await db.doc('stores/aal/products/p1').update({ name: 'Camiseta AAL v2' });
    await db.doc('stores/aal/products/p2').delete();
    await db.doc('stores/aal/orders/o9').set({ status: 1 });
    const segunda = await planejar(db, args);
    assert.equal(segunda.concluida, true);
    assert.match(relatorio(segunda), /já foi renomeada/);
    assert.deepEqual(await gravar(db, segunda, AGORA), { copiados: 0, pulados: 0, usuarios: 0 });
    assert.equal((await db.doc('stores/aal/products/p1').get()).get('name'), 'Camiseta AAL v2');
    assert.equal((await db.doc('stores/aal/products/p2').get()).exists, false);
    assert.equal((await db.doc('stores/aal/orders/o9').get()).exists, true);
    assert.equal((await db.doc('stores/aal').get()).get('active'), true);
  });

  it('caiu no meio: retoma sem regravar o que já está na nova, e a nova só abre no fim', async () => {
    // Estado de uma queda depois do passo 2 com parte copiada.
    await db.doc('stores/loja_gi').update({ active: false, renomeando: 'aal', ativaAntesDeRenomear: true });
    await db.doc('stores/aal').set({ name: 'Always About Love', active: false, movedFrom: 'loja_gi', ownerUid: 'gi', masters: ['gi', 'socio'] });
    await db.doc('stores/aal/products/p1').set({ name: 'já copiado e mexido' });
    const plano = await planejar(db, args);
    assert.equal(plano.retomada, true);
    assert.match(relatorio(plano), /continuando a cópia/);
    const r = await gravar(db, plano, AGORA);
    assert.ok(r.pulados >= 1);
    assert.equal((await db.doc('stores/aal/products/p1').get()).get('name'), 'já copiado e mexido');
    assert.equal((await db.doc('stores/aal/products/p2').get()).get('name'), 'Caneca');
    assert.equal((await db.doc('stores/aal').get()).get('active'), true);
    const gi = (await db.doc('stores/loja_gi').get()).data();
    assert.equal(gi.movedTo, 'aal');
    assert.equal(gi.renomeando, null);
    assert.equal((await db.doc('users/cli').get()).get('storeId'), 'aal');
  });

  it('copia mais de 400 documentos (vários lotes)', async () => {
    const lote = db.batch();
    for (let i = 0; i < 450; i++) lote.set(db.doc(`stores/loja_gi/products/x${i}`), { name: `P${i}` });
    await lote.commit();
    const r = await gravar(db, await planejar(db, args), AGORA);
    assert.ok(r.copiados >= 452);
    assert.equal((await db.collection('stores/aal/products').get()).size, 452);
  });

  it('não trava por encerramento já resolvido nem por pedido "só pasta"; avisa da chave do A2', async () => {
    await db.doc('platform/closureRequests/requests/loja_gi').set({ storeId: 'loja_gi', status: 'kept' });
    await db.doc('stores/loja_gi/orders/pasta/historico/h1').set({ x: 1 });
    await db.doc('platform_secrets/a2/stores/loja_gi').set({ chave: 'segredo-de-teste' });
    const plano = await planejar(db, args);
    assert.deepEqual(plano.travas, []);
    assert.match(relatorio(plano), /chave do A2 da loja antiga não vai junto/);
    assert.ok(!relatorio(plano).includes('segredo-de-teste'));
  });

  it('recusa destino que já existe, reservado, fora do formato, ou origem que não existe', async () => {
    assert.match(await motivo(planejar(db, { ...args, destino: 'loja_ju' })), /já existe e não veio/);
    assert.match(await motivo(planejar(db, { ...args, destino: 'admin' })), /reservado/);
    assert.match(await motivo(planejar(db, { ...args, destino: 'AAL' })), /fora do formato/);
    assert.match(await motivo(planejar(db, { ...args, destino: 'a-l' })), /fora do formato/);
    assert.match(await motivo(planejar(db, { ...args, origem: 'nada' })), /não existe/);
  });

  it('para com pedido em aberto, oferta no A2 ou pedido de encerramento', async () => {
    await db.doc('stores/loja_gi/orders/o3').set({ status: 1 });
    await db.doc('a2_offers/x').set({ storeId: 'loja_gi', productId: 'p1' });
    await db.doc('platform/closureRequests/requests/loja_gi').set({ storeId: 'loja_gi', status: 'pending' });
    const plano = await planejar(db, args);
    assert.equal(plano.travas.length, 3);
    assert.match(relatorio(plano), /PARA: 1 pedido\(s\) em aberto/);
    assert.match(relatorio(plano), /desconecte do A2 antes/);
    await assert.rejects(gravar(db, plano, AGORA), /travas/);
    assert.equal((await db.doc('stores/aal').get()).exists, false);
    // A antiga continua aberta: nada foi gravado.
    assert.equal((await db.doc('stores/loja_gi').get()).get('active'), true);
  });

  it('cliente que entrou entre a leitura e a gravação também passa para a nova', async () => {
    const plano = await planejar(db, args);
    await db.doc('users/novo').set({ name: 'Chegou agora', storeId: 'loja_gi' });
    await gravar(db, plano, AGORA);
    assert.equal((await db.doc('users/novo').get()).get('storeId'), 'aal');
  });

  it('pedido aberto que chega depois do plano: para no fechamento e a antiga volta aberta', async () => {
    const plano = await planejar(db, args);
    await db.doc('stores/loja_gi/orders/o7').set({ status: 4 });
    await assert.rejects(gravar(db, plano, AGORA), /Apareceu durante o fechamento/);
    const gi = (await db.doc('stores/loja_gi').get()).data();
    assert.equal(gi.active, true);
    assert.equal(gi.renomeando, null);
    assert.equal((await db.doc('stores/aal').get()).exists, false);
  });

  it('lê os argumentos', () => {
    assert.deepEqual(lerArgs(['loja_gi', 'aal', '--nome', ' Always About Love ', '--gravar']), {
      origem: 'loja_gi',
      destino: 'aal',
      gravar: true,
      nome: 'Always About Love',
    });
    assert.throws(() => lerArgs(['loja_gi']), ErroRenomear);
  });
});
