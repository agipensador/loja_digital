// "Receber por Pix" (L20): formato da chave, os dois casos de uso com um banco
// falso e o banco real (FirestoreRecebimento) com um Firestore falso mínimo.
import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import type { Firestore } from 'firebase-admin/firestore';
import { paraHttpsError } from '../src/erros_http';
import { FirestoreRecebimento, lerRecebimento } from '../src/recebimento/firestore_recebimento';
import {
  cnpjValido,
  conferirPix,
  cpfValido,
  ErroRecebimento,
  MotivoRecebimento,
  normalizarChave,
  normalizarWhatsapp,
} from '../src/recebimento/pix';
import {
  guardarPixDaLoja,
  liberarRecebimento,
  Mudanca,
  Recebimento,
  RepositorioRecebimento,
} from '../src/recebimento/recebimento';

const AGORA = new Date('2026-12-14T12:00:00Z');
const DEPOIS = new Date('2026-12-15T12:00:00Z');
const DONA = { uid: 'dona' };
const SOCIO = { uid: 'socio' };
const FUNC = { uid: 'func' };
const DONA_B = { uid: 'donaB' };
const PLATAFORMA = { uid: 'super' };
// CPF e CNPJ de exemplo com dígito certo (gerados pela regra, não de pessoa).
const CPF = '52998224725';
const CNPJ = '11222333000181';
const UUID = '123e4567-e89b-42d3-a456-426614174000';

const CONFERIDO = { tipo: 'aleatoria', chave: UUID, recebedor: 'Always About Love' };

const pedido = (extra: Record<string, unknown> = {}) => ({
  storeId: 'aal',
  tipo: 'aleatoria',
  chave: UUID,
  recebedor: 'Always About Love',
  cidade: 'Sao Paulo',
  whatsapp: '(11) 91234-5678',
  ...extra,
});

class RecebimentoFalso implements RepositorioRecebimento {
  lojas = new Map<string, { masters: string[] }>([
    ['aal', { masters: ['dona', 'socio'] }],
    ['lojab', { masters: ['donaB'] }],
  ]);
  superadmins = new Set(['super']);
  pix = new Map<string, Recebimento>();
  recebePix = new Map<string, boolean>();
  gravacoes = 0;
  falhar: Error | null = null;

  async loja(id: string) {
    if (this.falhar) throw this.falhar;
    return this.lojas.get(id);
  }
  async ehSuperadmin(uid: string) {
    return this.superadmins.has(uid);
  }
  async atualizar(id: string, decidir: (a: Recebimento | undefined) => Mudanca) {
    const m = decidir(this.pix.get(id));
    this.gravacoes++;
    if (m.recebimento) this.pix.set(id, m.recebimento);
    this.recebePix.set(id, m.recebePix);
    return m;
  }
}

async function motivoDe(p: Promise<unknown>): Promise<MotivoRecebimento> {
  try {
    await p;
  } catch (e) {
    assert.ok(e instanceof ErroRecebimento, `esperava ErroRecebimento, veio ${String(e)}`);
    return e.motivo;
  }
  assert.fail('não lançou');
}

function motivoSync(f: () => unknown): MotivoRecebimento {
  try {
    f();
  } catch (e) {
    assert.ok(e instanceof ErroRecebimento, String(e));
    return e.motivo;
  }
  assert.fail('não lançou');
}

describe('chave Pix: formato', () => {
  it('CPF e CNPJ: dígito verificador, com ou sem máscara', () => {
    assert.equal(cpfValido(CPF), true);
    assert.equal(cpfValido('52998224724'), false);
    assert.equal(cpfValido('11111111111'), false);
    assert.equal(cnpjValido(CNPJ), true);
    assert.equal(cnpjValido('11222333000182'), false);
    assert.equal(cnpjValido('00000000000000'), false);
    assert.equal(normalizarChave('cpf', '529.982.247-25'), CPF);
    assert.equal(normalizarChave('cnpj', ' 11.222.333/0001-81 '), CNPJ);
    assert.equal(normalizarChave('cpf', '529982247'), undefined);
    assert.equal(normalizarChave('cpf', '5299822472a'), undefined);
    // CNPJ não passa como CPF e vice-versa.
    assert.equal(normalizarChave('cpf', CNPJ), undefined);
    assert.equal(normalizarChave('cnpj', CPF), undefined);
  });

  it('e-mail: minúsculo, com @ e domínio, até 77', () => {
    assert.equal(normalizarChave('email', ' Loja@AAL.com.br '), 'loja@aal.com.br');
    assert.equal(normalizarChave('email', 'loja@aal'), undefined);
    assert.equal(normalizarChave('email', 'lo ja@aal.com'), undefined);
    assert.equal(normalizarChave('email', `${'a'.repeat(70)}@aal.com`), undefined);
  });

  it('celular: vira +55 DDD 9xxxx, com máscara, com ou sem DDI', () => {
    for (const c of ['(11) 91234-5678', '11912345678', '+55 11 91234-5678', '5511912345678']) {
      assert.equal(normalizarChave('celular', c), '+5511912345678', c);
    }
    // Fixo, DDI de fora, DDD com zero, curto: não é chave de celular.
    for (const c of ['(11) 3123-4567', '+1 415 555 2671', '01912345678', '9123-4567', '1191234567x']) {
      assert.equal(normalizarChave('celular', c), undefined, c);
    }
  });

  it('aleatória: UUID, em minúsculas', () => {
    assert.equal(normalizarChave('aleatoria', UUID.toUpperCase()), UUID);
    assert.equal(normalizarChave('aleatoria', UUID.slice(0, -1)), undefined);
    assert.equal(normalizarChave('aleatoria', UUID.replace(/-/g, '')), undefined);
  });

  it('WhatsApp: só dígitos com 55; sem DDI, o 55 entra; fixo vale', () => {
    assert.equal(normalizarWhatsapp('(11) 91234-5678'), '5511912345678');
    assert.equal(normalizarWhatsapp('+55 11 91234-5678'), '5511912345678');
    assert.equal(normalizarWhatsapp('11 3123-4567'), '551131234567');
    for (const w of ['91234-5678', '+1 415 555 2671', '', 'abc']) {
      assert.equal(normalizarWhatsapp(w), undefined, w);
    }
  });

  it('conferirPix: cada campo recusado com o seu motivo', () => {
    assert.equal(motivoSync(() => conferirPix(pedido({ tipo: 'telefone' }))), 'tipo_invalido');
    assert.equal(motivoSync(() => conferirPix(pedido({ tipo: undefined }))), 'tipo_invalido');
    assert.equal(motivoSync(() => conferirPix(pedido({ chave: 123 }))), 'chave_invalida');
    assert.equal(motivoSync(() => conferirPix(pedido({ tipo: 'cpf', chave: '123.456.789-00' }))), 'chave_invalida');
    assert.equal(motivoSync(() => conferirPix(pedido({ recebedor: '   ' }))), 'recebedor_invalido');
    assert.equal(motivoSync(() => conferirPix(pedido({ recebedor: 'A'.repeat(26) }))), 'recebedor_invalido');
    assert.equal(motivoSync(() => conferirPix(pedido({ recebedor: 'Loja\u0000X' }))), 'recebedor_invalido');
    assert.equal(motivoSync(() => conferirPix(pedido({ cidade: 'Sao Jose dos Campos' }))), 'cidade_invalida');
    assert.equal(motivoSync(() => conferirPix(pedido({ cidade: null }))), 'cidade_invalida');
    assert.equal(motivoSync(() => conferirPix(pedido({ whatsapp: '91234-5678' }))), 'whatsapp_invalido');
    assert.equal(motivoSync(() => conferirPix(null)), 'tipo_invalido');
  });

  it('conferirPix: espaços do recebedor e da cidade se ajeitam; 25 e 15 cabem', () => {
    const p = conferirPix(pedido({ recebedor: `  ${'A'.repeat(12)}   ${'B'.repeat(12)} `, cidade: 'C'.repeat(15) }));
    assert.equal(p.recebedor, `${'A'.repeat(12)} ${'B'.repeat(12)}`);
    assert.equal(p.cidade, 'C'.repeat(15));
    assert.equal(p.whatsapp, '5511912345678');
  });
});

describe('guardarPixDaLoja', () => {
  it('dona guarda: Pix normalizado, ainda não liberado, loja não recebe', async () => {
    const repo = new RecebimentoFalso();
    const r = await guardarPixDaLoja(repo, DONA, pedido({ tipo: 'cpf', chave: '529.982.247-25' }), AGORA);
    assert.deepEqual(r, { liberado: false });
    assert.deepEqual(repo.pix.get('aal'), {
      tipo: 'cpf',
      chave: CPF,
      recebedor: 'Always About Love',
      cidade: 'Sao Paulo',
      whatsapp: '5511912345678',
      liberado: false,
      liberadoPor: null,
      liberadoEm: null,
      atualizadoEm: AGORA,
    });
    assert.equal(repo.recebePix.get('aal'), false);
  });

  it('sócio também guarda', async () => {
    const repo = new RecebimentoFalso();
    assert.deepEqual(await guardarPixDaLoja(repo, SOCIO, pedido()), { liberado: false });
  });

  it('recusa: sem login, funcionário, dona de outra loja, superadmin, loja inexistente, id ruim', async () => {
    const repo = new RecebimentoFalso();
    assert.equal(await motivoDe(guardarPixDaLoja(repo, null, pedido())), 'sem_login');
    assert.equal(await motivoDe(guardarPixDaLoja(repo, FUNC, pedido())), 'so_dono');
    assert.equal(await motivoDe(guardarPixDaLoja(repo, DONA_B, pedido())), 'so_dono');
    // O Pix é de quem recebe: nem o painel informa pela loja.
    assert.equal(await motivoDe(guardarPixDaLoja(repo, PLATAFORMA, pedido())), 'so_dono');
    assert.equal(await motivoDe(guardarPixDaLoja(repo, DONA, pedido({ storeId: 'nada' }))), 'loja_nao_existe');
    assert.equal(await motivoDe(guardarPixDaLoja(repo, DONA, pedido({ storeId: '../x' }))), 'loja_invalida');
    assert.equal(await motivoDe(guardarPixDaLoja(repo, DONA, null)), 'loja_invalida');
    assert.equal(repo.gravacoes, 0);
  });

  it('formato ruim é recusado antes de ler o banco', async () => {
    const repo = new RecebimentoFalso();
    repo.falhar = new Error('não devia ler');
    assert.equal(await motivoDe(guardarPixDaLoja(repo, DONA, pedido({ whatsapp: '123' }))), 'whatsapp_invalido');
  });

  async function liberada() {
    const repo = new RecebimentoFalso();
    await guardarPixDaLoja(repo, DONA, pedido(), AGORA);
    await liberarRecebimento(repo, PLATAFORMA, { storeId: 'aal', liberar: true, conferido: CONFERIDO }, AGORA);
    assert.equal(repo.recebePix.get('aal'), true);
    return repo;
  }

  it('loja liberada troca a chave: desliga a liberação e o recebePix', async () => {
    const repo = await liberada();
    const r = await guardarPixDaLoja(repo, DONA, pedido({ tipo: 'cnpj', chave: CNPJ }), DEPOIS);
    assert.deepEqual(r, { liberado: false });
    const p = repo.pix.get('aal')!;
    assert.equal(p.liberado, false);
    assert.equal(p.liberadoPor, null);
    assert.equal(p.chave, CNPJ);
    assert.equal(repo.recebePix.get('aal'), false);
  });

  it('loja liberada troca o recebedor: desliga também', async () => {
    const repo = await liberada();
    assert.deepEqual(await guardarPixDaLoja(repo, DONA, pedido({ recebedor: 'Outra Pessoa' })), { liberado: false });
    assert.equal(repo.recebePix.get('aal'), false);
  });

  it('loja liberada troca só WhatsApp e cidade, ou regrava igual: segue liberada', async () => {
    const repo = await liberada();
    const r = await guardarPixDaLoja(repo, DONA, pedido({ whatsapp: '11 3123-4567', cidade: 'Campinas' }), DEPOIS);
    assert.deepEqual(r, { liberado: true });
    const p = repo.pix.get('aal')!;
    assert.equal(p.liberadoPor, 'super');
    assert.equal(p.liberadoEm, AGORA);
    assert.equal(p.atualizadoEm, DEPOIS);
    assert.equal(p.whatsapp, '551131234567');
    // A mesma chave com outra máscara é a mesma chave.
    assert.deepEqual(await guardarPixDaLoja(repo, DONA, pedido({ chave: UUID.toUpperCase() })), { liberado: true });
    assert.equal(repo.recebePix.get('aal'), true);
  });

  it('banco fora: "tente de novo" e a chave fora do log e da frase', async () => {
    const repo = new RecebimentoFalso();
    repo.falhar = new Error('UNAVAILABLE');
    const logs: string[] = [];
    const original = console.error;
    console.error = (...a: unknown[]) => logs.push(a.map(String).join(' '));
    let erro: unknown;
    try {
      await guardarPixDaLoja(repo, DONA, pedido());
    } catch (e) {
      erro = e;
    } finally {
      console.error = original;
    }
    assert.ok(erro instanceof ErroRecebimento && erro.motivo === 'falha_temporaria');
    assert.ok(logs.length > 0);
    assert.ok(logs.every((l) => !l.includes(UUID)));
    const h = paraHttpsError(erro);
    assert.equal(h.code, 'internal');
    assert.ok(!JSON.stringify([h.message, h.details]).includes(UUID));
  });

  it('chave recusada: a frase de erro não leva a chave', async () => {
    const repo = new RecebimentoFalso();
    const ruim = '529.982.247-99';
    try {
      await guardarPixDaLoja(repo, DONA, pedido({ tipo: 'cpf', chave: ruim }));
      assert.fail('não lançou');
    } catch (e) {
      const h = paraHttpsError(e);
      assert.equal(h.code, 'invalid-argument');
      assert.deepEqual(h.details, { motivo: 'chave_invalida' });
      assert.ok(!h.message.includes('529'));
    }
  });
});

describe('liberarRecebimento', () => {
  it('superadmin libera: liberado, quem e quando no Pix; recebePix na loja', async () => {
    const repo = new RecebimentoFalso();
    await guardarPixDaLoja(repo, DONA, pedido(), AGORA);
    assert.deepEqual(await liberarRecebimento(repo, PLATAFORMA, { storeId: 'aal', liberar: true, conferido: CONFERIDO }, DEPOIS), {
      liberado: true,
    });
    const p = repo.pix.get('aal')!;
    assert.equal(p.liberado, true);
    assert.equal(p.liberadoPor, 'super');
    assert.equal(p.liberadoEm, DEPOIS);
    assert.equal(p.chave, UUID);
    assert.equal(repo.recebePix.get('aal'), true);
  });

  it('a loja trocou o Pix depois de conferido: recusa, nada muda (L23)', async () => {
    const repo = new RecebimentoFalso();
    await guardarPixDaLoja(repo, DONA, pedido());
    for (const troca of [{ tipo: 'cnpj', chave: CNPJ }, { recebedor: 'Outra Pessoa' }]) {
      await guardarPixDaLoja(repo, DONA, pedido(troca));
      const antes = repo.gravacoes;
      assert.equal(
        await motivoDe(liberarRecebimento(repo, PLATAFORMA, { storeId: 'aal', liberar: true, conferido: CONFERIDO })),
        'chave_mudou',
      );
      assert.equal(repo.gravacoes, antes);
      assert.equal(repo.pix.get('aal')!.liberado, false);
      assert.equal(repo.recebePix.get('aal'), false);
    }
    // WhatsApp e cidade não são o que se confere para liberar.
    await guardarPixDaLoja(repo, DONA, pedido({ cidade: 'Campinas' }));
    await liberarRecebimento(repo, PLATAFORMA, { storeId: 'aal', liberar: true, conferido: CONFERIDO });
    assert.equal(repo.recebePix.get('aal'), true);
  });

  it('liberar sem dizer o que conferiu: pedido_invalido; suspender não precisa', async () => {
    const repo = new RecebimentoFalso();
    await guardarPixDaLoja(repo, DONA, pedido());
    for (const conferido of [undefined, null, {}, { ...CONFERIDO, chave: 1 }]) {
      assert.equal(
        await motivoDe(liberarRecebimento(repo, PLATAFORMA, { storeId: 'aal', liberar: true, conferido })),
        'pedido_invalido',
      );
    }
    assert.deepEqual(await liberarRecebimento(repo, PLATAFORMA, { storeId: 'aal', liberar: false }), { liberado: false });
  });

  it('suspensa e o dono regrava o mesmo Pix: segue suspensa, com quem decidiu', async () => {
    const repo = new RecebimentoFalso();
    await guardarPixDaLoja(repo, DONA, pedido());
    await liberarRecebimento(repo, PLATAFORMA, { storeId: 'aal', liberar: false }, AGORA);
    assert.deepEqual(await guardarPixDaLoja(repo, DONA, pedido({ cidade: 'Campinas' }), DEPOIS), { liberado: false });
    const p = repo.pix.get('aal')!;
    assert.equal(p.liberadoPor, 'super');
    assert.equal(p.liberadoEm, AGORA);
    assert.equal(repo.recebePix.get('aal'), false);
    await guardarPixDaLoja(repo, DONA, pedido({ tipo: 'cnpj', chave: CNPJ }));
    assert.equal(repo.pix.get('aal')!.liberadoPor, null);
  });

  it('desliga; liberar duas vezes não quebra', async () => {
    const repo = new RecebimentoFalso();
    await guardarPixDaLoja(repo, DONA, pedido());
    await liberarRecebimento(repo, PLATAFORMA, { storeId: 'aal', liberar: true, conferido: CONFERIDO });
    await liberarRecebimento(repo, PLATAFORMA, { storeId: 'aal', liberar: true, conferido: CONFERIDO });
    assert.deepEqual(await liberarRecebimento(repo, PLATAFORMA, { storeId: 'aal', liberar: false }, DEPOIS), {
      liberado: false,
    });
    assert.equal(repo.pix.get('aal')!.liberado, false);
    assert.equal(repo.pix.get('aal')!.liberadoEm, DEPOIS);
    assert.equal(repo.recebePix.get('aal'), false);
  });

  it('sem chave: liberar → sem_chave, nada gravado; desligar só garante recebePix false', async () => {
    const repo = new RecebimentoFalso();
    assert.equal(await motivoDe(liberarRecebimento(repo, PLATAFORMA, { storeId: 'aal', liberar: true, conferido: CONFERIDO })), 'sem_chave');
    assert.equal(repo.recebePix.has('aal'), false);
    assert.deepEqual(await liberarRecebimento(repo, PLATAFORMA, { storeId: 'aal', liberar: false }), { liberado: false });
    assert.equal(repo.pix.has('aal'), false);
    assert.equal(repo.recebePix.get('aal'), false);
  });

  it('recusa: sem login, a própria dona, liberar que não é sim/não, loja inexistente', async () => {
    const repo = new RecebimentoFalso();
    await guardarPixDaLoja(repo, DONA, pedido());
    const antes = repo.gravacoes;
    assert.equal(await motivoDe(liberarRecebimento(repo, null, { storeId: 'aal', liberar: true, conferido: CONFERIDO })), 'sem_login');
    assert.equal(await motivoDe(liberarRecebimento(repo, DONA, { storeId: 'aal', liberar: true, conferido: CONFERIDO })), 'so_plataforma');
    for (const liberar of ['true', 1, undefined, null]) {
      assert.equal(
        await motivoDe(liberarRecebimento(repo, PLATAFORMA, { storeId: 'aal', liberar })),
        'pedido_invalido',
        String(liberar),
      );
    }
    assert.equal(await motivoDe(liberarRecebimento(repo, PLATAFORMA, { storeId: 'nada', liberar: true, conferido: CONFERIDO })), 'loja_nao_existe');
    assert.equal(repo.gravacoes, antes);
    assert.equal(repo.recebePix.get('aal'), false);
  });

  it('banco fora: "tente de novo"', async () => {
    const repo = new RecebimentoFalso();
    repo.falhar = new Error('UNAVAILABLE');
    const original = console.error;
    console.error = () => undefined;
    try {
      assert.equal(
        await motivoDe(liberarRecebimento(repo, PLATAFORMA, { storeId: 'aal', liberar: true, conferido: CONFERIDO })),
        'falha_temporaria',
      );
    } finally {
      console.error = original;
    }
  });

  it('cada motivo tem código e frase em português', () => {
    const motivos: MotivoRecebimento[] = [
      'sem_login', 'loja_invalida', 'loja_nao_existe', 'so_dono', 'so_plataforma', 'tipo_invalido',
      'chave_invalida', 'recebedor_invalido', 'cidade_invalida', 'whatsapp_invalido',
      'pedido_invalido', 'sem_chave', 'falha_temporaria',
    ];
    for (const m of motivos) {
      const e = new ErroRecebimento(m);
      assert.ok(e.message.length > 5, m);
      assert.deepEqual(paraHttpsError(e).details, { motivo: m });
    }
    assert.equal(new ErroRecebimento('sem_chave').codigo, 'failed-precondition');
    assert.equal(new ErroRecebimento('so_dono').codigo, 'permission-denied');
  });
});

describe('FirestoreRecebimento (banco real, Firestore falso)', () => {
  function bancoFalso() {
    const docs = new Map<string, Record<string, unknown>>([
      ['stores/aal', { masters: ['dona', 7], name: 'AAL' }],
      ['platform/superadmins/items/super', {}],
    ]);
    const passos: string[] = [];
    const ref = (path: string) => ({
      path,
      collection: (c: string) => ({ doc: (id: string) => ref(`${path}/${c}/${id}`) }),
      get: async () => ({
        exists: docs.has(path),
        data: () => docs.get(path),
        get: (campo: string) => docs.get(path)?.[campo],
      }),
    });
    const db = {
      doc: (path: string) => ref(path),
      collection: (col: string) => ({ doc: (id: string) => ref(`${col}/${id}`) }),
      runTransaction: async <T>(f: (tx: unknown) => Promise<T>) => {
        const fila: Array<() => void> = [];
        const tx = {
          get: async (r: { path: string }) => {
            passos.push(`get ${r.path}`);
            return { exists: docs.has(r.path), data: () => docs.get(r.path) };
          },
          set: (r: { path: string }, d: Record<string, unknown>) => {
            passos.push(`set ${r.path}`);
            fila.push(() => docs.set(r.path, d));
          },
          update: (r: { path: string }, d: Record<string, unknown>) => {
            passos.push(`update ${r.path}`);
            fila.push(() => {
              if (!docs.has(r.path)) throw new Error('NOT_FOUND');
              docs.set(r.path, { ...docs.get(r.path), ...d });
            });
          },
        };
        const r = await f(tx);
        fila.forEach((p) => p());
        return r;
      },
    };
    return { db: db as unknown as Firestore, docs, passos };
  }

  it('lê a loja (só masters de texto) e o superadmin', async () => {
    const { db } = bancoFalso();
    const repo = new FirestoreRecebimento(db);
    assert.deepEqual(await repo.loja('aal'), { masters: ['dona'] });
    assert.equal(await repo.loja('nada'), undefined);
    assert.equal(await repo.ehSuperadmin('super'), true);
    assert.equal(await repo.ehSuperadmin('dona'), false);
  });

  it('grava o Pix na subcoleção e só recebePix na loja pública, na mesma transação', async () => {
    const { db, docs, passos } = bancoFalso();
    await guardarPixDaLoja(new FirestoreRecebimento(db), DONA, pedido(), AGORA);
    assert.deepEqual(passos, [
      'get stores/aal/recebimento/pix',
      'set stores/aal/recebimento/pix',
      'update stores/aal',
    ]);
    assert.equal(docs.get('stores/aal/recebimento/pix')!.chave, UUID);
    assert.deepEqual(docs.get('stores/aal'), { masters: ['dona', 7], name: 'AAL', recebePix: false });
    // A chave e o WhatsApp não aparecem no documento público.
    assert.ok(!JSON.stringify(docs.get('stores/aal')).includes(UUID));
    await liberarRecebimento(new FirestoreRecebimento(db), PLATAFORMA, { storeId: 'aal', liberar: true, conferido: CONFERIDO }, AGORA);
    assert.equal(docs.get('stores/aal')!.recebePix, true);
    assert.equal(docs.get('stores/aal/recebimento/pix')!.liberadoPor, 'super');
  });

  it('decidir recusa (sem chave): nada é gravado', async () => {
    const { db, docs } = bancoFalso();
    assert.equal(
      await motivoDe(liberarRecebimento(new FirestoreRecebimento(db), PLATAFORMA, { storeId: 'aal', liberar: true, conferido: CONFERIDO })),
      'sem_chave',
    );
    assert.equal(docs.get('stores/aal')!.recebePix, undefined);
  });

  it('documento estragado ou sem chave conta como sem chave', () => {
    assert.equal(lerRecebimento(undefined), undefined);
    assert.equal(lerRecebimento({ liberado: true }), undefined);
    assert.equal(lerRecebimento({ chave: '' }), undefined);
    const r = lerRecebimento({ chave: UUID, tipo: 'aleatoria', liberado: 'sim' })!;
    assert.equal(r.liberado, false);
    assert.equal(r.liberadoPor, null);
  });
});
