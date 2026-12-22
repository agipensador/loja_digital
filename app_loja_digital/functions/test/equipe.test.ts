// Equipe pela plataforma (L44): a regra pura, o caso de uso com um banco falso
// e o banco real (FirestoreEquipe) com um Firestore falso mínimo.
import assert from 'node:assert/strict';
import { describe, it, mock } from 'node:test';
import type { Firestore } from 'firebase-admin/firestore';
import { paraHttpsError } from '../src/erros_http';
import {
  Alvo,
  decidirMudanca,
  ErroEquipe,
  lerPedido,
  MotivoEquipe,
  Mudanca,
  mudarAdministrador,
  RepositorioEquipe,
  Retrato,
} from '../src/equipe/equipe';
import { FirestoreEquipe, lerLoja } from '../src/equipe/firestore_equipe';

const AGORA = new Date('2026-12-22T12:00:00Z');
const PLATAFORMA = { uid: 'super' };

interface Cliente {
  email: string;
  emailVerificado: boolean;
}

/** Banco falso: lojas, clientes por loja, staff, bloqueados e o histórico. */
class EquipeFalsa implements RepositorioEquipe {
  lojas = new Map<string, { masters: string[]; ownerUid: string }>([
    ['aal', { masters: ['dona'], ownerUid: 'dona' }],
    ['cheia', { masters: ['d1', 'd2', 'd3'], ownerUid: 'd1' }],
    ['nova', { masters: [], ownerUid: '' }],
  ]);
  clientes = new Map<string, Map<string, Cliente>>([
    [
      'aal',
      new Map([
        ['mae', { email: 'mae@exemplo.com', emailVerificado: true }],
        ['semconfirmar', { email: 'novo@exemplo.com', emailVerificado: false }],
        ['func', { email: 'func@exemplo.com', emailVerificado: true }],
        ['bloq', { email: 'bloq@exemplo.com', emailVerificado: true }],
        ['dona', { email: 'dona@exemplo.com', emailVerificado: true }],
      ]),
    ],
    ['cheia', new Map([['mae', { email: 'mae@exemplo.com', emailVerificado: true }]])],
    ['nova', new Map([['mae', { email: 'mae@exemplo.com', emailVerificado: true }]])],
  ]);
  staff = new Set(['aal/func']);
  bloqueados = new Set(['bloq']);
  superadmins = new Set(['super']);
  historico: Array<{ storeId: string } & Mudanca['registro']> = [];
  gravacoes = 0;
  falhar: Error | null = null;

  async ehSuperadmin(uid: string) {
    if (this.falhar) throw this.falhar;
    return this.superadmins.has(uid);
  }

  async mudar(storeId: string, alvo: Alvo, decidir: (r: Retrato) => Mudanca) {
    const loja = this.lojas.get(storeId);
    let cadastro: Retrato['cadastro'];
    if (alvo.tipo === 'email') {
      for (const [uid, c] of this.clientes.get(storeId) ?? []) {
        if (c.email === alvo.email) {
          cadastro = {
            uid,
            emailVerificado: c.emailVerificado,
            ehStaff: this.staff.has(`${storeId}/${uid}`),
            bloqueado: this.bloqueados.has(uid),
          };
        }
      }
    }
    const m = decidir({ loja: loja && { ...loja, masters: [...loja.masters] }, cadastro });
    this.gravacoes++;
    this.lojas.set(storeId, { ...loja!, masters: m.masters });
    this.historico.push({ storeId, ...m.registro });
    return m;
  }
}

async function motivoDe(p: Promise<unknown>): Promise<MotivoEquipe> {
  try {
    await p;
  } catch (e) {
    assert.ok(e instanceof ErroEquipe, `esperava ErroEquipe, veio ${String(e)}`);
    return e.motivo;
  }
  assert.fail('esperava erro');
}

const add = (storeId: string, email: unknown) => ({ storeId, acao: 'adicionar', email });
const rem = (storeId: string, uid: unknown) => ({ storeId, acao: 'remover', uid });

describe('mudarAdministrador — adicionar', () => {
  it('põe quem entrou na loja e confirmou o e-mail, e grava o registro só com códigos', async () => {
    const repo = new EquipeFalsa();
    const r = await mudarAdministrador(repo, PLATAFORMA, add('aal', 'mae@exemplo.com'), AGORA);
    assert.deepEqual(r, { masters: ['dona', 'mae'] });
    assert.deepEqual(repo.lojas.get('aal')!.masters, ['dona', 'mae']);
    assert.deepEqual(repo.historico, [
      { storeId: 'aal', acao: 'adicionou', alvoUid: 'mae', porUid: 'super', origem: 'plataforma', em: AGORA },
    ]);
    // Nem e-mail nem nome no registro.
    assert.ok(!JSON.stringify(repo.historico).includes('@'));
  });

  it('e-mail com maiúscula e espaços nas pontas acha a mesma pessoa', async () => {
    const repo = new EquipeFalsa();
    const r = await mudarAdministrador(repo, PLATAFORMA, add('aal', '  Mae@Exemplo.COM '), AGORA);
    assert.deepEqual(r.masters, ['dona', 'mae']);
  });

  it('dois adicionar iguais seguidos deixam um uid só em masters', async () => {
    const repo = new EquipeFalsa();
    await mudarAdministrador(repo, PLATAFORMA, add('aal', 'mae@exemplo.com'), AGORA);
    assert.equal(await motivoDe(mudarAdministrador(repo, PLATAFORMA, add('aal', 'mae@exemplo.com'), AGORA)), 'ja_e_da_equipe');
    assert.deepEqual(repo.lojas.get('aal')!.masters, ['dona', 'mae']);
    assert.equal(repo.historico.length, 1);
  });

  const recusas: Array<[string, unknown, MotivoEquipe]> = [
    ['loja que não existe', add('sumiu', 'mae@exemplo.com'), 'loja_nao_existe'],
    ['loja com masters vazio (esperando o dono)', add('nova', 'mae@exemplo.com'), 'loja_sem_dono'],
    ['e-mail que nunca entrou na loja', add('aal', 'ninguem@exemplo.com'), 'nao_entrou_na_loja'],
    ['e-mail sem confirmar', add('aal', 'novo@exemplo.com'), 'email_nao_confirmado'],
    ['conta bloqueada', add('aal', 'bloq@exemplo.com'), 'conta_bloqueada'],
    ['funcionário (staff)', add('aal', 'func@exemplo.com'), 'ja_e_da_equipe'],
    ['quem já é sócio (o dono)', add('aal', 'dona@exemplo.com'), 'ja_e_da_equipe'],
    ['loja com 3 sócios', add('cheia', 'mae@exemplo.com'), 'limite_de_socios'],
  ];
  for (const [nome, dados, motivo] of recusas) {
    it(`recusa: ${nome} → ${motivo}, nada gravado`, async () => {
      const repo = new EquipeFalsa();
      const antes = JSON.stringify([...repo.lojas]);
      assert.equal(await motivoDe(mudarAdministrador(repo, PLATAFORMA, dados, AGORA)), motivo);
      assert.equal(repo.gravacoes, 0);
      assert.equal(JSON.stringify([...repo.lojas]), antes);
      assert.equal(repo.historico.length, 0);
    });
  }

  it('o cadastro da mesma pessoa em outra loja não serve', async () => {
    const repo = new EquipeFalsa();
    repo.clientes.get('aal')!.delete('mae');
    assert.equal(await motivoDe(mudarAdministrador(repo, PLATAFORMA, add('aal', 'mae@exemplo.com'), AGORA)), 'nao_entrou_na_loja');
  });
});

describe('mudarAdministrador — remover', () => {
  it('tira o sócio e grava o registro', async () => {
    const repo = new EquipeFalsa();
    const r = await mudarAdministrador(repo, PLATAFORMA, rem('cheia', 'd2'), AGORA);
    assert.deepEqual(r, { masters: ['d1', 'd3'] });
    assert.deepEqual(repo.historico, [
      { storeId: 'cheia', acao: 'removeu', alvoUid: 'd2', porUid: 'super', origem: 'plataforma', em: AGORA },
    ]);
  });

  it('o dono principal (ownerUid) não sai', async () => {
    const repo = new EquipeFalsa();
    assert.equal(await motivoDe(mudarAdministrador(repo, PLATAFORMA, rem('aal', 'dona'), AGORA)), 'dono_nao_sai');
    assert.deepEqual(repo.lojas.get('aal')!.masters, ['dona']);
    assert.equal(repo.gravacoes, 0);
  });

  it('quem não é sócio (funcionário ou desconhecido) → nao_e_socio', async () => {
    const repo = new EquipeFalsa();
    assert.equal(await motivoDe(mudarAdministrador(repo, PLATAFORMA, rem('aal', 'func'), AGORA)), 'nao_e_socio');
    assert.equal(await motivoDe(mudarAdministrador(repo, PLATAFORMA, rem('nova', 'qualquer'), AGORA)), 'nao_e_socio');
    assert.equal(repo.gravacoes, 0);
  });

  it('loja que não existe → loja_nao_existe', async () => {
    const repo = new EquipeFalsa();
    assert.equal(await motivoDe(mudarAdministrador(repo, PLATAFORMA, rem('sumiu', 'd2'), AGORA)), 'loja_nao_existe');
  });

  it('tirar e pôr de novo funciona, e cada vez deixa um registro', async () => {
    const repo = new EquipeFalsa();
    await mudarAdministrador(repo, PLATAFORMA, add('aal', 'mae@exemplo.com'), AGORA);
    await mudarAdministrador(repo, PLATAFORMA, rem('aal', 'mae'), AGORA);
    await mudarAdministrador(repo, PLATAFORMA, add('aal', 'mae@exemplo.com'), AGORA);
    assert.deepEqual(repo.lojas.get('aal')!.masters, ['dona', 'mae']);
    assert.deepEqual(
      repo.historico.map((h) => h.acao),
      ['adicionou', 'removeu', 'adicionou'],
    );
  });
});

describe('mudarAdministrador — porta e pedido', () => {
  it('sem login → sem_login', async () => {
    const repo = new EquipeFalsa();
    assert.equal(await motivoDe(mudarAdministrador(repo, undefined, add('aal', 'mae@exemplo.com'))), 'sem_login');
    assert.equal(await motivoDe(mudarAdministrador(repo, { uid: '' }, add('aal', 'mae@exemplo.com'))), 'sem_login');
  });

  it('quem não é superadmin (nem o dono da loja) → so_plataforma, nada gravado', async () => {
    const repo = new EquipeFalsa();
    assert.equal(await motivoDe(mudarAdministrador(repo, { uid: 'dona' }, add('aal', 'mae@exemplo.com'))), 'so_plataforma');
    assert.equal(await motivoDe(mudarAdministrador(repo, { uid: 'outro' }, rem('cheia', 'd2'))), 'so_plataforma');
    assert.equal(repo.gravacoes, 0);
  });

  it('storeId torto → loja_invalida', async () => {
    const repo = new EquipeFalsa();
    for (const storeId of [undefined, '', 'A', '../x', 'a/b', 7]) {
      assert.equal(
        await motivoDe(mudarAdministrador(repo, PLATAFORMA, { storeId, acao: 'adicionar', email: 'mae@exemplo.com' })),
        'loja_invalida',
      );
    }
  });

  it('acao desconhecida, e-mail ou uid tortos → pedido_invalido', async () => {
    const repo = new EquipeFalsa();
    const tortos: unknown[] = [
      { storeId: 'aal' },
      { storeId: 'aal', acao: 'promover', email: 'mae@exemplo.com' },
      { storeId: 'aal', acao: 'ADICIONAR', email: 'mae@exemplo.com' },
      add('aal', ''),
      add('aal', '   '),
      add('aal', 'sem-arroba'),
      add('aal', 'dois @espaco.com'),
      add('aal', 7),
      add('aal', `${'a'.repeat(250)}@x.com`),
      rem('aal', ''),
      rem('aal', 'a/b'),
      rem('aal', 'x'.repeat(129)),
      rem('aal', undefined),
      // Remover pede o uid, não o e-mail.
      { storeId: 'aal', acao: 'remover', email: 'mae@exemplo.com' },
    ];
    for (const dados of tortos) {
      assert.equal(await motivoDe(mudarAdministrador(repo, PLATAFORMA, dados)), 'pedido_invalido', JSON.stringify(dados));
    }
    assert.equal(repo.gravacoes, 0);
  });

  it('falha do banco → falha_temporaria, e o log não leva o e-mail', async () => {
    const repo = new EquipeFalsa();
    repo.falhar = Object.assign(new Error('consulta email == mae@exemplo.com falhou'), { code: 14 });
    const erro = mock.method(console, 'error', () => {});
    try {
      assert.equal(await motivoDe(mudarAdministrador(repo, PLATAFORMA, add('aal', 'mae@exemplo.com'))), 'falha_temporaria');
      const logado = JSON.stringify(erro.mock.calls.map((c) => c.arguments));
      assert.ok(erro.mock.calls.length >= 1);
      assert.ok(!logado.includes('mae@'), logado);
    } finally {
      erro.mock.restore();
    }
  });
});

describe('decidirMudanca e lerPedido', () => {
  const loja = { masters: ['dona'], ownerUid: 'dona' };
  const cad = { uid: 'mae', emailVerificado: true, ehStaff: false, bloqueado: false };
  const email: Alvo = { tipo: 'email', email: 'mae@exemplo.com' };

  it('não muda o array que leu', () => {
    const r: Retrato = { loja, cadastro: cad };
    const m = decidirMudanca('adicionar', email, r, 'super', AGORA);
    assert.deepEqual(m.masters, ['dona', 'mae']);
    assert.deepEqual(loja.masters, ['dona']);
  });

  it('quem chama vai só no porUid do registro', () => {
    const m = decidirMudanca('adicionar', email, { loja, cadastro: cad }, 'super', AGORA);
    assert.equal(m.registro.porUid, 'super');
    assert.equal(m.registro.alvoUid, 'mae');
  });

  it('loja antiga sem ownerUid: remover um sócio funciona', () => {
    const m = decidirMudanca('remover', { tipo: 'uid', uid: 'b' }, { loja: { masters: ['a', 'b'], ownerUid: '' }, cadastro: undefined }, 's', AGORA);
    assert.deepEqual(m.masters, ['a']);
  });

  it('loja antiga sem ownerUid: o último sócio não sai (a loja não fica sem dono)', () => {
    const r: Retrato = { loja: { masters: ['a'], ownerUid: '' }, cadastro: undefined };
    assert.throws(
      () => decidirMudanca('remover', { tipo: 'uid', uid: 'a' }, r, 's', AGORA),
      (e: unknown) => e instanceof ErroEquipe && e.motivo === 'dono_nao_sai',
    );
  });

  it('lerPedido normaliza o e-mail', () => {
    assert.deepEqual(lerPedido({ acao: 'adicionar', email: ' A@B.com ' }), {
      acao: 'adicionar',
      alvo: { tipo: 'email', email: 'a@b.com' },
    });
  });

  it('cada motivo vira HttpsError com a frase e o motivo em details', () => {
    const h = paraHttpsError(new ErroEquipe('limite_de_socios'));
    assert.equal(h.code, 'failed-precondition');
    assert.equal(h.message, 'Esta loja já tem 3 donos ou sócios.');
    assert.deepEqual(h.details, { motivo: 'limite_de_socios' });
    assert.equal(paraHttpsError(new ErroEquipe('ja_e_da_equipe')).code, 'already-exists');
    assert.equal(paraHttpsError(new ErroEquipe('so_plataforma')).code, 'permission-denied');
    // As duas frases do cadastro são as de recusaParaEquipe, como estão.
    assert.match(new ErroEquipe('nao_entrou_na_loja').message, /tocar em "Entrar" primeiro\.$/);
    assert.match(new ErroEquipe('email_nao_confirmado').message, /abrir a loja de novo\.$/);
  });
});

describe('FirestoreEquipe (banco real, Firestore falso)', () => {
  function bancoFalso(extra: Array<[string, Record<string, unknown>]> = []) {
    const docs = new Map<string, Record<string, unknown>>([
      ['stores/aal', { masters: ['dona', 7], ownerUid: 'dona', name: 'AAL' }],
      ['stores/aal/customers/mae', { email: 'mae@exemplo.com', emailVerificado: true, name: 'Mãe' }],
      ['stores/aal/customers/func', { email: 'func@exemplo.com', emailVerificado: true }],
      ['stores/aal/staff/func', { role: 'employee' }],
      ['stores/aal/customers/bloq', { email: 'bloq@exemplo.com', emailVerificado: true }],
      ['users/bloq', { blocked: true }],
      ['users/mae', { blocked: false }],
      ['platform/superadmins/items/super', {}],
      ...extra,
    ]);
    const passos: string[] = [];
    let auto = 0;
    const snap = (path: string) => ({
      id: path.split('/').pop()!,
      exists: docs.has(path),
      data: () => docs.get(path),
      get: (campo: string) => docs.get(path)?.[campo],
    });
    const colecao = (col: string) => ({
      path: col,
      doc: (id?: string) => ref(`${col}/${id ?? `auto${++auto}`}`),
      where: (campo: string, _op: string, valor: unknown) => ({
        limit: (n: number) => ({
          consulta: { col, campo, valor, n },
          // Consulta fora da transação fica marcada: a lista de passos dos
          // testes não a aceita.
          get: async () => {
            passos.push(`fora query ${col}`);
            return { docs: [], empty: true };
          },
        }),
      }),
    });
    const ref = (path: string) => ({
      path,
      collection: (c: string) => colecao(`${path}/${c}`),
      get: async () => {
        passos.push(`fora get ${path}`);
        return snap(path);
      },
    });
    const db = {
      doc: (path: string) => ref(path),
      collection: (col: string) => colecao(col),
      runTransaction: async <T>(f: (tx: unknown) => Promise<T>) => {
        const fila: Array<() => void> = [];
        const tx = {
          get: async (r: { path?: string; consulta?: { col: string; campo: string; valor: unknown; n: number } }) => {
            if (r.consulta) {
              const { col, campo, valor, n } = r.consulta;
              passos.push(`query ${col}`);
              const achados = [...docs.keys()]
                .filter((k) => k.startsWith(`${col}/`) && k.split('/').length === col.split('/').length + 1)
                .filter((k) => docs.get(k)![campo] === valor)
                .slice(0, n)
                .map(snap);
              return { docs: achados, empty: achados.length === 0 };
            }
            passos.push(`get ${r.path}`);
            return snap(r.path!);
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

  it('lê o superadmin pelo documento da plataforma', async () => {
    const { db } = bancoFalso();
    const repo = new FirestoreEquipe(db);
    assert.equal(await repo.ehSuperadmin('super'), true);
    assert.equal(await repo.ehSuperadmin('dona'), false);
  });

  it('adicionar: lê loja, cadastro, staff e bloqueio, e grava masters + registro na mesma transação', async () => {
    const { db, docs, passos } = bancoFalso();
    const r = await mudarAdministrador(new FirestoreEquipe(db), PLATAFORMA, add('aal', 'Mae@Exemplo.com'), AGORA);
    assert.deepEqual(r, { masters: ['dona', 'mae'] });
    // Fora da transação só a porta (superadmin); o resto é lido dentro dela.
    assert.deepEqual(passos, [
      'fora get platform/superadmins/items/super',
      'get stores/aal',
      'query stores/aal/customers',
      'get stores/aal/staff/mae',
      'get users/mae',
      'update stores/aal',
      'set stores/aal/equipeHistorico/auto1',
    ]);
    // masters gravado sem o lixo (7) e o resto da loja intacto.
    assert.deepEqual(docs.get('stores/aal'), { masters: ['dona', 'mae'], ownerUid: 'dona', name: 'AAL' });
    assert.deepEqual(docs.get('stores/aal/equipeHistorico/auto1'), {
      acao: 'adicionou',
      alvoUid: 'mae',
      porUid: 'super',
      origem: 'plataforma',
      em: AGORA,
    });
  });

  it('remover não consulta clientes', async () => {
    const { db, docs, passos } = bancoFalso([['stores/aal', { masters: ['dona', 'mae'], ownerUid: 'dona' }]]);
    await mudarAdministrador(new FirestoreEquipe(db), PLATAFORMA, rem('aal', 'mae'), AGORA);
    assert.deepEqual(passos, [
      'fora get platform/superadmins/items/super',
      'get stores/aal',
      'update stores/aal',
      'set stores/aal/equipeHistorico/auto1',
    ]);
    assert.deepEqual(docs.get('stores/aal')!.masters, ['dona']);
  });

  it('funcionário, bloqueado e loja inexistente: recusa sem gravar nada', async () => {
    for (const [dados, motivo] of [
      [add('aal', 'func@exemplo.com'), 'ja_e_da_equipe'],
      [add('aal', 'bloq@exemplo.com'), 'conta_bloqueada'],
      [add('sumiu', 'mae@exemplo.com'), 'loja_nao_existe'],
    ] as const) {
      const { db, docs, passos } = bancoFalso();
      const antes = JSON.stringify([...docs]);
      assert.equal(await motivoDe(mudarAdministrador(new FirestoreEquipe(db), PLATAFORMA, dados, AGORA)), motivo);
      assert.ok(!passos.some((p) => p.startsWith('set') || p.startsWith('update')), passos.join());
      assert.equal(JSON.stringify([...docs]), antes);
    }
  });

  it('emailVerificado ausente, false ou "true" (texto) → email_nao_confirmado', async () => {
    for (const cadastro of [{}, { emailVerificado: false }, { emailVerificado: 'true' }]) {
      const { db, passos } = bancoFalso([['stores/aal/customers/novo', { email: 'novo@exemplo.com', ...cadastro }]]);
      const dados = add('aal', 'novo@exemplo.com');
      assert.equal(await motivoDe(mudarAdministrador(new FirestoreEquipe(db), PLATAFORMA, dados, AGORA)), 'email_nao_confirmado');
      assert.ok(!passos.some((p) => p.startsWith('set') || p.startsWith('update')), passos.join());
    }
  });

  it('lerLoja: masters só com textos, ownerUid ausente vira vazio', () => {
    assert.equal(lerLoja(undefined), undefined);
    assert.deepEqual(lerLoja({ masters: ['a', 7, '', null] }), { masters: ['a'], ownerUid: '' });
    assert.deepEqual(lerLoja({ masters: 'a', ownerUid: 3 }), { masters: [], ownerUid: '' });
  });
});
