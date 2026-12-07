// O repositório real, com um Firestore falso mínimo (só o que ele usa).
import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import type { Firestore } from 'firebase-admin/firestore';
import { FirestoreLojas } from '../src/loja/firestore_lojas';
import { montarLoja } from '../src/loja/regras';

type Docs = Map<string, Record<string, unknown>>;

function bancoFalso(docs: Docs, opcoes: { createFalhaCom?: unknown } = {}) {
  const criados: string[] = [];
  const snapDoc = (path: string) => ({
    exists: docs.has(path),
    get: (campo: string) => docs.get(path)?.[campo],
  });
  const doc = (col: string, id: string) => ({
    kind: 'doc',
    path: `${col}/${id}`,
    get: async () => snapDoc(`${col}/${id}`),
  });
  const db = {
    collection: (col: string) => ({
      doc: (id: string) => doc(col, id),
      where: (campo: string, _op: string, valor: unknown) => ({
        limit: () => ({ kind: 'query', col, campo, valor }),
      }),
    }),
    async runTransaction<T>(fn: (tx: unknown) => Promise<T>): Promise<T> {
      const tx = {
        async get(alvo: { kind: string; path?: string; col?: string; campo?: string; valor?: unknown }) {
          if (alvo.kind === 'doc') return snapDoc(alvo.path!);
          const achados = [...docs.entries()].filter(
            ([p, d]) => p.startsWith(`${alvo.col}/`) && d[alvo.campo!] === alvo.valor,
          );
          return { empty: achados.length === 0 };
        },
        create(ref: { path: string }, dados: Record<string, unknown>) {
          if (opcoes.createFalhaCom) throw opcoes.createFalhaCom;
          criados.push(ref.path);
          docs.set(ref.path, dados);
        },
      };
      return fn(tx);
    },
  };
  return { db: db as unknown as Firestore, criados };
}

const DOC = montarLoja('u1', { nome: 'Loja', slug: 'loja_ju' }, new Date());

describe('FirestoreLojas', () => {
  it('contaBloqueada: só blocked === true', async () => {
    const docs: Docs = new Map([
      ['users/b', { blocked: true }],
      ['users/c', { blocked: false }],
      ['users/d', { blocked: 'true' }],
    ]);
    const repo = new FirestoreLojas(bancoFalso(docs).db);
    assert.equal(await repo.contaBloqueada('b'), true);
    assert.equal(await repo.contaBloqueada('c'), false);
    assert.equal(await repo.contaBloqueada('d'), false);
    assert.equal(await repo.contaBloqueada('sem_documento'), false);
  });

  it('cria em stores/{slug} quando livre', async () => {
    const docs: Docs = new Map();
    const { db, criados } = bancoFalso(docs);
    assert.equal(await new FirestoreLojas(db).gravarSeLivre('u1', 'loja_ju', DOC), 'criada');
    assert.deepEqual(criados, ['stores/loja_ju']);
  });

  it('slug existente: ocupado, sem gravar', async () => {
    const docs: Docs = new Map([['stores/loja_ju', { createdBy: 'u9' }]]);
    const { db, criados } = bancoFalso(docs);
    assert.equal(await new FirestoreLojas(db).gravarSeLivre('u1', 'loja_ju', DOC), 'slug_ocupado');
    assert.deepEqual(criados, []);
  });

  it('conta que já criou outra loja: ja_tem_loja, sem gravar', async () => {
    const docs: Docs = new Map([['stores/outra', { createdBy: 'u1' }]]);
    const { db, criados } = bancoFalso(docs);
    assert.equal(await new FirestoreLojas(db).gravarSeLivre('u1', 'loja_ju', DOC), 'ja_tem_loja');
    assert.deepEqual(criados, []);
  });

  it('loja antiga do painel (sem createdBy) não conta como da conta', async () => {
    const docs: Docs = new Map([['stores/loja_gi', { ownerUid: 'u1' }]]);
    const { db } = bancoFalso(docs);
    assert.equal(await new FirestoreLojas(db).gravarSeLivre('u1', 'loja_ju', DOC), 'criada');
  });

  it('create perde a corrida (ALREADY_EXISTS): ocupado', async () => {
    const { db } = bancoFalso(new Map(), { createFalhaCom: Object.assign(new Error('x'), { code: 6 }) });
    assert.equal(await new FirestoreLojas(db).gravarSeLivre('u1', 'loja_ju', DOC), 'slug_ocupado');
  });

  it('outro erro do banco sobe (o caso de uso responde "tente de novo")', async () => {
    const { db } = bancoFalso(new Map(), { createFalhaCom: Object.assign(new Error('y'), { code: 14 }) });
    await assert.rejects(new FirestoreLojas(db).gravarSeLivre('u1', 'loja_ju', DOC), /y/);
  });
});
