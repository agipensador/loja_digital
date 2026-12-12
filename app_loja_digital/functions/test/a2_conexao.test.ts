// "Conectar ao A2" (L11): a regra, com um banco falso; e o banco real
// (FirestoreConexao) com um Firestore falso mínimo.
import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import type { Firestore } from 'firebase-admin/firestore';
import {
  ConexaoA2,
  desconectar,
  ErroConexao,
  guardarChave,
  LojaParaConexao,
  MotivoConexao,
  pedirConexao,
  RepositorioConexao,
} from '../src/a2/conexao';
import { FirestoreConexao } from '../src/a2/firestore_conexao';
import { paraHttpsError } from '../src/erros_http';

const AGORA = new Date('2026-12-11T12:00:00Z');
const DONA = { uid: 'dona' };
const SOCIO = { uid: 'socio' };
const ESTRANHO = { uid: 'estranho' };
const PLATAFORMA = { uid: 'super' };
const CHAVE = 'k'.repeat(43);

class ConexaoFalsa implements RepositorioConexao {
  lojas = new Map<string, LojaParaConexao>([
    ['aal', { active: true, masters: ['dona', 'socio'] }],
  ]);
  superadmins = new Set(['super']);
  segredos = new Map<string, { chave: string; storeKey: string }>();
  ofertas = new Map<string, number>([['aal', 3]]);
  gravacoes: Array<{ storeId: string; conexao: ConexaoA2 }> = [];
  falhar: Error | null = null;
  falharNoSegredo: Error | null = null;

  async loja(id: string) {
    if (this.falhar) throw this.falhar;
    return this.lojas.get(id);
  }
  async ehSuperadmin(uid: string) {
    return this.superadmins.has(uid);
  }
  async storeKeyGuardado(id: string) {
    if (this.falharNoSegredo) throw this.falharNoSegredo;
    return this.segredos.get(id)?.storeKey;
  }
  private marcar(storeId: string, conexao: ConexaoA2) {
    this.gravacoes.push({ storeId, conexao });
    const l = this.lojas.get(storeId);
    if (l) l.conexao = { estado: conexao.estado };
  }
  async gravarConexao(storeId: string, conexao: ConexaoA2) {
    this.marcar(storeId, conexao);
  }
  async guardarChave(
    storeId: string,
    segredo: { chave: string; storeKey: string },
    conexao: ConexaoA2,
  ) {
    this.segredos.set(storeId, { chave: segredo.chave, storeKey: segredo.storeKey });
    this.marcar(storeId, conexao);
  }
  async desconectar(storeId: string, conexao: ConexaoA2) {
    this.marcar(storeId, conexao);
    const n = this.ofertas.get(storeId) ?? 0;
    this.ofertas.set(storeId, 0);
    return n;
  }
}

async function motivoDe(p: Promise<unknown>): Promise<MotivoConexao> {
  try {
    await p;
  } catch (e) {
    assert.ok(e instanceof ErroConexao, `esperava ErroConexao, veio ${String(e)}`);
    return e.motivo;
  }
  assert.fail('não lançou');
}

describe('pedirConexaoA2', () => {
  it('dona pede: a loja fica "pedido", com data e quem pediu', async () => {
    const repo = new ConexaoFalsa();
    assert.deepEqual(await pedirConexao(repo, DONA, { storeId: 'aal' }, AGORA), {
      estado: 'pedido',
    });
    assert.deepEqual(repo.gravacoes, [
      { storeId: 'aal', conexao: { estado: 'pedido', em: AGORA, por: 'dona' } },
    ]);
  });

  it('sócio também pede', async () => {
    const repo = new ConexaoFalsa();
    assert.equal((await pedirConexao(repo, SOCIO, { storeId: 'aal' }, AGORA)).estado, 'pedido');
  });

  it('pedir de novo não regrava (a data do primeiro pedido fica)', async () => {
    const repo = new ConexaoFalsa();
    await pedirConexao(repo, DONA, { storeId: 'aal' }, AGORA);
    await pedirConexao(repo, DONA, { storeId: 'aal' }, new Date('2026-12-12T00:00:00Z'));
    assert.equal(repo.gravacoes.length, 1);
  });

  it('já conectada: responde conectada e não volta a "pedido"', async () => {
    const repo = new ConexaoFalsa();
    repo.lojas.get('aal')!.conexao = { estado: 'conectada' };
    assert.equal((await pedirConexao(repo, DONA, { storeId: 'aal' }, AGORA)).estado, 'conectada');
    assert.equal(repo.gravacoes.length, 0);
  });

  it('desconectada pode pedir de novo', async () => {
    const repo = new ConexaoFalsa();
    repo.lojas.get('aal')!.conexao = { estado: 'desconectada' };
    assert.equal((await pedirConexao(repo, DONA, { storeId: 'aal' }, AGORA)).estado, 'pedido');
  });

  it('recusa: sem login, quem não é da loja, loja que não existe, inativa, id ruim', async () => {
    const repo = new ConexaoFalsa();
    assert.equal(await motivoDe(pedirConexao(repo, null, { storeId: 'aal' })), 'sem_login');
    assert.equal(await motivoDe(pedirConexao(repo, ESTRANHO, { storeId: 'aal' })), 'so_dono');
    // Nem o superadmin pede pela loja: o pedido é do lojista.
    assert.equal(await motivoDe(pedirConexao(repo, PLATAFORMA, { storeId: 'aal' })), 'so_dono');
    assert.equal(await motivoDe(pedirConexao(repo, DONA, { storeId: 'outra' })), 'loja_nao_existe');
    assert.equal(await motivoDe(pedirConexao(repo, DONA, { storeId: '../x' })), 'loja_invalida');
    assert.equal(await motivoDe(pedirConexao(repo, DONA, {})), 'loja_invalida');
    repo.lojas.get('aal')!.active = false;
    assert.equal(await motivoDe(pedirConexao(repo, DONA, { storeId: 'aal' })), 'loja_inativa');
    assert.equal(repo.gravacoes.length, 0);
  });

  it('banco fora: "tente de novo", sem gravar', async () => {
    const repo = new ConexaoFalsa();
    repo.falhar = new Error('UNAVAILABLE');
    assert.equal(
      await motivoDe(pedirConexao(repo, DONA, { storeId: 'aal' })),
      'falha_temporaria',
    );
  });
});

describe('guardarChaveA2', () => {
  it('superadmin guarda: segredo gravado, loja conectada, chave fora da resposta', async () => {
    const repo = new ConexaoFalsa();
    const r = await guardarChave(repo, PLATAFORMA, { storeId: 'aal', chave: ` ${CHAVE} ` }, AGORA);
    assert.deepEqual(r, { estado: 'conectada', storeKey: 'aal' });
    assert.ok(!JSON.stringify(r).includes(CHAVE));
    assert.deepEqual(repo.segredos.get('aal'), { chave: CHAVE, storeKey: 'aal' });
    assert.equal(repo.lojas.get('aal')!.conexao?.estado, 'conectada');
  });

  it('nome da loja no A2 diferente do id', async () => {
    const repo = new ConexaoFalsa();
    const r = await guardarChave(repo, PLATAFORMA, {
      storeId: 'aal',
      chave: CHAVE,
      storeKey: 'always-about-love',
    });
    assert.equal(r.storeKey, 'always-about-love');
    assert.equal(repo.segredos.get('aal')!.storeKey, 'always-about-love');
  });

  it('só superadmin: nem a dona guarda a chave', async () => {
    const repo = new ConexaoFalsa();
    assert.equal(
      await motivoDe(guardarChave(repo, DONA, { storeId: 'aal', chave: CHAVE })),
      'so_plataforma',
    );
    assert.equal(repo.segredos.size, 0);
  });

  it('recusa chave curta, com espaço no meio ou vazia, e nome do A2 fora do formato', async () => {
    const repo = new ConexaoFalsa();
    for (const chave of ['curta', 'abc def ghi jkl mno pqr', '', 123]) {
      assert.equal(
        await motivoDe(guardarChave(repo, PLATAFORMA, { storeId: 'aal', chave })),
        'chave_invalida',
        String(chave),
      );
    }
    assert.equal(
      await motivoDe(
        guardarChave(repo, PLATAFORMA, { storeId: 'aal', chave: CHAVE, storeKey: 'Com Espaço' }),
      ),
      'store_key_invalida',
    );
    assert.equal(
      await motivoDe(guardarChave(repo, PLATAFORMA, { storeId: 'nada', chave: CHAVE })),
      'loja_nao_existe',
    );
    assert.equal(repo.segredos.size, 0);
  });

  it('o painel aparece como "plataforma" na loja (pública), o uid fica no segredo', async () => {
    const repo = new ConexaoFalsa();
    await guardarChave(repo, PLATAFORMA, { storeId: 'aal', chave: CHAVE }, AGORA);
    assert.deepEqual(repo.gravacoes.at(-1)!.conexao, {
      estado: 'conectada',
      em: AGORA,
      por: 'plataforma',
    });
  });

  it('trocar a chave sem dizer o nome mantém o nome que já está no A2', async () => {
    const repo = new ConexaoFalsa();
    await guardarChave(repo, PLATAFORMA, { storeId: 'aal', chave: CHAVE, storeKey: 'always-about-love' });
    const r = await guardarChave(repo, PLATAFORMA, { storeId: 'aal', chave: 'n'.repeat(43) });
    assert.equal(r.storeKey, 'always-about-love');
    assert.deepEqual(repo.segredos.get('aal'), { chave: 'n'.repeat(43), storeKey: 'always-about-love' });
  });

  it('conectada, o nome no A2 não muda (as ofertas de lá ficariam órfãs)', async () => {
    const repo = new ConexaoFalsa();
    await guardarChave(repo, PLATAFORMA, { storeId: 'aal', chave: CHAVE });
    assert.equal(
      await motivoDe(
        guardarChave(repo, PLATAFORMA, { storeId: 'aal', chave: CHAVE, storeKey: 'outro-nome' }),
      ),
      'store_key_em_uso',
    );
    assert.equal(repo.segredos.get('aal')!.storeKey, 'aal');
    // Desconectada (ofertas já retiradas), pode.
    await desconectar(repo, DONA, { storeId: 'aal' });
    const r = await guardarChave(repo, PLATAFORMA, { storeId: 'aal', chave: CHAVE, storeKey: 'outro-nome' });
    assert.equal(r.storeKey, 'outro-nome');
  });

  it('banco fora ao guardar: "tente de novo" e a chave fora do log', async () => {
    const repo = new ConexaoFalsa();
    repo.falharNoSegredo = new Error('UNAVAILABLE');
    const logs: string[] = [];
    const original = console.error;
    console.error = (...a: unknown[]) => logs.push(a.map(String).join(' '));
    try {
      assert.equal(
        await motivoDe(guardarChave(repo, PLATAFORMA, { storeId: 'aal', chave: CHAVE })),
        'falha_temporaria',
      );
    } finally {
      console.error = original;
    }
    assert.ok(logs.length > 0);
    assert.ok(logs.every((l) => !l.includes(CHAVE)));
  });

  it('a frase de erro nunca leva a chave', async () => {
    const repo = new ConexaoFalsa();
    const segredo = 'segredo com espaco no meio 123';
    try {
      await guardarChave(repo, PLATAFORMA, { storeId: 'aal', chave: segredo });
      assert.fail('não lançou');
    } catch (e) {
      const h = paraHttpsError(e);
      assert.ok(!h.message.includes('segredo'));
      assert.ok(!JSON.stringify(h.details).includes('segredo'));
      assert.equal(h.code, 'invalid-argument');
    }
  });
});

describe('desconectarA2', () => {
  it('dona desconecta: situação desconectada e as ofertas saem', async () => {
    const repo = new ConexaoFalsa();
    repo.lojas.get('aal')!.conexao = { estado: 'conectada' };
    assert.deepEqual(await desconectar(repo, DONA, { storeId: 'aal' }, AGORA), {
      estado: 'desconectada',
      retiradas: 3,
    });
    assert.equal(repo.ofertas.get('aal'), 0);
    assert.deepEqual(repo.gravacoes.at(-1), {
      storeId: 'aal',
      conexao: { estado: 'desconectada', em: AGORA, por: 'dona' },
    });
  });

  it('superadmin também desconecta (aparece como "plataforma"); estranho não', async () => {
    const repo = new ConexaoFalsa();
    assert.equal((await desconectar(repo, PLATAFORMA, { storeId: 'aal' })).estado, 'desconectada');
    assert.equal(repo.gravacoes.at(-1)!.conexao.por, 'plataforma');
    const outro = new ConexaoFalsa();
    assert.equal(await motivoDe(desconectar(outro, ESTRANHO, { storeId: 'aal' })), 'so_dono');
    assert.equal(outro.ofertas.get('aal'), 3);
  });

  it('loja desativada também desconecta (é como as ofertas saem do A2)', async () => {
    const repo = new ConexaoFalsa();
    repo.lojas.get('aal')!.active = false;
    assert.equal((await desconectar(repo, DONA, { storeId: 'aal' })).retiradas, 3);
  });
});

describe('FirestoreConexao (banco real, Firestore falso)', () => {
  function bancoFalso() {
    const docs = new Map<string, Record<string, unknown>>([
      ['stores/aal', { active: true, masters: ['dona'], a2Connection: { estado: 'pedido' } }],
      ['platform/superadmins/items/super', {}],
      ['a2_offers/o1', { storeId: 'aal' }],
      ['a2_offers/o2', { storeId: 'aal' }],
      ['a2_offers/o3', { storeId: 'outra' }],
    ]);
    const lotes: string[][] = [];
    const passos: string[] = [];
    const ref = (path: string) => ({
      path,
      get: async () => ({
        exists: docs.has(path),
        data: () => docs.get(path),
        get: (campo: string) => docs.get(path)?.[campo],
      }),
      update: async (d: Record<string, unknown>) => {
        passos.push(`update ${path}`);
        if (!docs.has(path)) throw new Error('NOT_FOUND');
        docs.set(path, { ...docs.get(path), ...d });
      },
    });
    const db = {
      doc: (path: string) => ref(path),
      collection: (col: string) => ({
        doc: (id: string) => ref(`${col}/${id}`),
        where: (campo: string, _op: string, valor: unknown) => ({
          get: async () => {
            passos.push(`busca ${col}`);
            const achados = [...docs.entries()]
              .filter(([p, d]) => p.startsWith(`${col}/`) && d[campo] === valor)
              .map(([p]) => ({ ref: ref(p) }));
            return { docs: achados, size: achados.length };
          },
        }),
      }),
      batch: () => {
        const passos: Array<() => void> = [];
        const nomes: string[] = [];
        return {
          set: (r: { path: string }, d: Record<string, unknown>) => {
            nomes.push(`set ${r.path}`);
            passos.push(() => docs.set(r.path, d));
          },
          update: (r: { path: string }, d: Record<string, unknown>) => {
            nomes.push(`update ${r.path}`);
            passos.push(() => docs.set(r.path, { ...docs.get(r.path), ...d }));
          },
          delete: (r: { path: string }) => {
            nomes.push(`delete ${r.path}`);
            passos.push(() => docs.delete(r.path));
          },
          commit: async () => {
            lotes.push(nomes);
            passos.forEach((p) => p());
          },
        };
      },
    };
    return { db: db as unknown as Firestore, docs, lotes, passos };
  }

  it('lê a loja, a conexão e o superadmin', async () => {
    const { db } = bancoFalso();
    const repo = new FirestoreConexao(db);
    assert.deepEqual(await repo.loja('aal'), {
      active: true,
      masters: ['dona'],
      conexao: { estado: 'pedido' },
    });
    assert.equal(await repo.loja('nada'), undefined);
    assert.equal(await repo.ehSuperadmin('super'), true);
    assert.equal(await repo.ehSuperadmin('dona'), false);
  });

  it('guarda a chave e marca conectada no mesmo lote', async () => {
    const { db, docs, lotes } = bancoFalso();
    await new FirestoreConexao(db).guardarChave(
      'aal',
      { chave: CHAVE, storeKey: 'aal', em: AGORA, por: 'super' },
      { estado: 'conectada', em: AGORA, por: 'super' },
    );
    assert.deepEqual(lotes, [['set platform_secrets/a2/stores/aal', 'update stores/aal']]);
    assert.equal(docs.get('platform_secrets/a2/stores/aal')!.chave, CHAVE);
    assert.deepEqual(docs.get('stores/aal')!.a2Connection, {
      estado: 'conectada',
      em: AGORA,
      por: 'super',
    });
  });

  it('lê o nome no A2 da chave guardada (sem campo, o id da loja)', async () => {
    const { db, docs } = bancoFalso();
    const repo = new FirestoreConexao(db);
    assert.equal(await repo.storeKeyGuardado('aal'), undefined);
    docs.set('platform_secrets/a2/stores/aal', { chave: CHAVE });
    assert.equal(await repo.storeKeyGuardado('aal'), 'aal');
    docs.set('platform_secrets/a2/stores/aal', { chave: CHAVE, storeKey: ' always ' });
    assert.equal(await repo.storeKeyGuardado('aal'), 'always');
  });

  it('desconectar grava a situação antes de buscar as ofertas (a regra fecha a porta antes)', async () => {
    const { db, passos } = bancoFalso();
    await new FirestoreConexao(db).desconectar('aal', { estado: 'desconectada', em: AGORA, por: 'dona' });
    assert.deepEqual(passos.slice(0, 2), ['update stores/aal', 'busca a2_offers']);
  });

  it('desconectar apaga só as ofertas da loja e guarda a chave', async () => {
    const { db, docs } = bancoFalso();
    docs.set('platform_secrets/a2/stores/aal', { chave: CHAVE });
    const n = await new FirestoreConexao(db).desconectar('aal', {
      estado: 'desconectada',
      em: AGORA,
      por: 'dona',
    });
    assert.equal(n, 2);
    assert.ok(!docs.has('a2_offers/o1'));
    assert.ok(!docs.has('a2_offers/o2'));
    assert.ok(docs.has('a2_offers/o3'));
    // A retirada no A2 (L3) ainda precisa da chave.
    assert.ok(docs.has('platform_secrets/a2/stores/aal'));
    assert.equal(
      (docs.get('stores/aal')!.a2Connection as { estado: string }).estado,
      'desconectada',
    );
  });
});
