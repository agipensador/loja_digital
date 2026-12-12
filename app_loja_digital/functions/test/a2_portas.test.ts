// As portas reais do envio ao A2, com um Firestore falso mínimo e o fetch
// trocado (só o que elas usam).
import assert from 'node:assert/strict';
import { afterEach, describe, it } from 'node:test';
import type { Firestore } from 'firebase-admin/firestore';
import { PortasFirebase } from '../src/a2/firestore_envio';

type Docs = Map<string, Record<string, unknown>>;

function bancoFalso(docs: Docs, opcoes: { updateFalhaCom?: unknown } = {}) {
  const atualizados: Array<{ path: string; dados: Record<string, unknown> }> = [];
  const snap = (path: string) => ({
    exists: docs.has(path),
    data: () => docs.get(path),
    get: (campo: string) => docs.get(path)?.[campo],
  });
  const ref = (path: string) => ({
    get: async () => snap(path),
    update: async (dados: Record<string, unknown>) => {
      if (opcoes.updateFalhaCom) throw opcoes.updateFalhaCom;
      atualizados.push({ path, dados });
    },
  });
  const consulta = (col: string, filtros: Array<[string, unknown]>) => ({
    where: (campo: string, _op: string, valor: unknown) => consulta(col, [...filtros, [campo, valor]]),
    limit: () => ({
      get: async () => ({
        docs: [...docs.entries()]
          .filter(([p, d]) => p.startsWith(`${col}/`) && filtros.every(([c, v]) => d[c] === v))
          .map(([p]) => ({ id: p.slice(col.length + 1) })),
      }),
    }),
  });
  const db = {
    doc: (path: string) => ref(path),
    collection: (col: string) => ({
      doc: (id: string) => ref(`${col}/${id}`),
      where: (campo: string, op: string, valor: unknown) => consulta(col, []).where(campo, op, valor),
    }),
  };
  return { db: db as unknown as Firestore, atualizados };
}

describe('PortasFirebase — banco', () => {
  it('chave da loja: lê de platform_secrets; storeKey padrão é o id da loja', async () => {
    const { db } = bancoFalso(
      new Map([
        ['platform_secrets/a2/stores/aal', { chave: ' k1 ' }],
        ['platform_secrets/a2/stores/outra', { chave: 'k2', storeKey: 'outra-a2' }],
        ['platform_secrets/a2/stores/vazia', { chave: '  ' }],
      ]),
    );
    const p = new PortasFirebase(db);
    assert.deepEqual(await p.lerChave('aal'), { chave: 'k1', storeKey: 'aal' });
    assert.deepEqual(await p.lerChave('outra'), { chave: 'k2', storeKey: 'outra-a2' });
    assert.equal(await p.lerChave('vazia'), undefined);
    assert.equal(await p.lerChave('nenhuma'), undefined);
  });

  it('loja ativa só com active == true', async () => {
    const { db } = bancoFalso(
      new Map([
        ['stores/a', { active: true }],
        ['stores/b', { active: false }],
        ['stores/c', {}],
      ]),
    );
    const p = new PortasFirebase(db);
    assert.equal(await p.lojaAtiva('a'), true);
    assert.equal(await p.lojaAtiva('b'), false);
    assert.equal(await p.lojaAtiva('c'), false);
    assert.equal(await p.lojaAtiva('x'), false);
  });

  it('outra oferta do mesmo produto: ignora a própria e as de outra loja', async () => {
    const { db } = bancoFalso(
      new Map([
        ['a2_offers/of1', { storeId: 'aal', productId: 'p1' }],
        ['a2_offers/of9', { storeId: 'outra', productId: 'p1' }],
      ]),
    );
    const p = new PortasFirebase(db);
    assert.equal(await p.outraOfertaDoProduto('aal', 'p1', 'of1'), undefined);
    assert.equal(await p.outraOfertaDoProduto('aal', 'p1', 'of2'), 'of1');
  });

  it('grava a situação em a2Sync com a hora do servidor', async () => {
    const { db, atualizados } = bancoFalso(new Map([['a2_offers/of1', {}]]));
    await new PortasFirebase(db).gravarSituacao('of1', { estado: 'enviada', erro: '', tentativas: 1 });
    assert.equal(atualizados.length, 1);
    assert.equal(atualizados[0].path, 'a2_offers/of1');
    const sync = atualizados[0].dados.a2Sync as Record<string, unknown>;
    assert.equal(sync.estado, 'enviada');
    assert.equal(sync.tentativas, 1);
    assert.ok(sync.em, 'em = serverTimestamp');
  });

  it('oferta apagada no meio: gravar a situação não é erro', async () => {
    const { db } = bancoFalso(new Map(), { updateFalhaCom: { code: 5 } });
    await new PortasFirebase(db).gravarSituacao('of1', { estado: 'enviada', erro: '', tentativas: 1 });
  });

  it('outro erro ao gravar sobe', async () => {
    const { db } = bancoFalso(new Map(), { updateFalhaCom: { code: 14 } });
    await assert.rejects(
      new PortasFirebase(db).gravarSituacao('of1', { estado: 'enviada', erro: '', tentativas: 1 }),
    );
  });
});

describe('PortasFirebase — rede', () => {
  const fetchOriginal = globalThis.fetch;
  afterEach(() => {
    globalThis.fetch = fetchOriginal;
  });

  function trocarFetch(status: number, texto: string) {
    const pedidos: Array<{ url: string; init: RequestInit }> = [];
    globalThis.fetch = (async (url: string, init: RequestInit) => {
      pedidos.push({ url, init });
      return new Response(texto, { status });
    }) as typeof fetch;
    return pedidos;
  }

  it('POST JSON com a chave no cabeçalho x-store-key e limite de tempo', async () => {
    const pedidos = trocarFetch(200, '{"ok":true,"id":"offer#aal#p1"}');
    const { db } = bancoFalso(new Map());
    const r = await new PortasFirebase(db).enviar('https://a2/ingest', 'k1', { a: 1 });
    assert.deepEqual(r, { status: 200, corpo: { ok: true, id: 'offer#aal#p1' } });
    assert.equal(pedidos[0].url, 'https://a2/ingest');
    assert.equal(pedidos[0].init.method, 'POST');
    assert.deepEqual(pedidos[0].init.headers, {
      'content-type': 'application/json',
      'x-store-key': 'k1',
    });
    assert.equal(pedidos[0].init.body, '{"a":1}');
    assert.ok(pedidos[0].init.signal, 'sem limite de tempo a função ficaria presa');
  });

  it('resposta que não é JSON não derruba: corpo fica vazio', async () => {
    trocarFetch(502, '<html>Bad Gateway</html>');
    const { db } = bancoFalso(new Map());
    assert.deepEqual(await new PortasFirebase(db).enviar('https://a2/x', 'k', {}), {
      status: 502,
      corpo: undefined,
    });
  });
});
