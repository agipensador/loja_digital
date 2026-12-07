import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { criarLoja } from '../src/loja/criar_loja';
import { ErroLoja, MotivoErro } from '../src/loja/regras';
import { DONO, LojasFalsas, OUTRO } from './fakes';

const AGORA = new Date('2026-12-07T12:00:00Z');

async function motivoDe(p: Promise<unknown>): Promise<MotivoErro> {
  try {
    await p;
  } catch (e) {
    assert.ok(e instanceof ErroLoja, `esperava ErroLoja, veio ${String(e)}`);
    return e.motivo;
  }
  assert.fail('não lançou');
}

describe('criarLoja', () => {
  it('cria a loja com o chamador como dono e devolve o fim do grátis', async () => {
    const repo = new LojasFalsas();
    const r = await criarLoja(repo, DONO, { nome: ' Loja da Ju ', slug: 'loja_ju' }, AGORA);
    assert.deepEqual(r, {
      storeId: 'loja_ju',
      slug: 'loja_ju',
      nome: 'Loja da Ju',
      trialEndsAt: '2027-03-07T12:00:00.000Z',
    });
    const doc = repo.lojas.get('loja_ju');
    assert.ok(doc);
    assert.equal(doc.ownerUid, 'u1');
    assert.deepEqual(doc.masters, ['u1']);
    assert.equal(doc.createdBy, 'u1');
    assert.equal(doc.active, true);
  });

  it('sem login ou e-mail não confirmado: nem consulta o banco', async () => {
    const repo = new LojasFalsas();
    assert.equal(await motivoDe(criarLoja(repo, null, { nome: 'L', slug: 'loja_ju' })), 'sem_login');
    assert.equal(
      await motivoDe(criarLoja(repo, { uid: 'u1', token: { email_verified: false } },
        { nome: 'L', slug: 'loja_ju' })),
      'email_nao_confirmado',
    );
    assert.equal(repo.chamadas, 0);
    assert.equal(repo.lojas.size, 0);
  });

  it('pedido inválido: nem consulta o banco', async () => {
    const repo = new LojasFalsas();
    assert.equal(await motivoDe(criarLoja(repo, DONO, { nome: '', slug: 'loja_ju' })), 'nome_vazio');
    assert.equal(await motivoDe(criarLoja(repo, DONO, { nome: 'L', slug: 'Loja' })), 'slug_formato');
    assert.equal(await motivoDe(criarLoja(repo, DONO, { nome: 'L', slug: 'admin' })), 'slug_reservado');
    assert.equal(repo.chamadas, 0);
  });

  it('conta bloqueada não cria', async () => {
    const repo = new LojasFalsas();
    repo.bloqueados.add('u1');
    assert.equal(
      await motivoDe(criarLoja(repo, DONO, { nome: 'L', slug: 'loja_ju' })),
      'conta_bloqueada',
    );
    assert.equal(repo.lojas.size, 0);
  });

  it('slug de outra loja: ocupado, e a loja de lá não muda', async () => {
    const repo = new LojasFalsas();
    await criarLoja(repo, DONO, { nome: 'Da Ju', slug: 'loja_ju' });
    assert.equal(
      await motivoDe(criarLoja(repo, OUTRO, { nome: 'Outra', slug: 'loja_ju' })),
      'slug_ocupado',
    );
    assert.equal(repo.lojas.get('loja_ju')?.ownerUid, 'u1');
    assert.equal(repo.lojas.get('loja_ju')?.name, 'Da Ju');
  });

  it('uma loja por conta: a segunda, com outro slug, é recusada', async () => {
    const repo = new LojasFalsas();
    await criarLoja(repo, DONO, { nome: 'Um', slug: 'loja_um' });
    assert.equal(
      await motivoDe(criarLoja(repo, DONO, { nome: 'Dois', slug: 'loja_dois' })),
      'ja_tem_loja',
    );
    assert.deepEqual([...repo.lojas.keys()], ['loja_um']);
  });

  it('o mesmo pedido repetido (duplo toque) cria uma só e o segundo diz ocupado', async () => {
    const repo = new LojasFalsas();
    const pedido = { nome: 'Da Ju', slug: 'loja_ju' };
    const [a, b] = await Promise.allSettled([
      criarLoja(repo, DONO, pedido),
      criarLoja(repo, DONO, pedido),
    ]);
    assert.equal(a.status, 'fulfilled');
    assert.equal(b.status, 'rejected');
    assert.equal((b as PromiseRejectedResult).reason.motivo, 'slug_ocupado');
    assert.equal(repo.lojas.size, 1);
  });

  it('duas contas no mesmo slug ao mesmo tempo: uma ganha, a outra recebe ocupado', async () => {
    const repo = new LojasFalsas();
    const resultados = await Promise.allSettled([
      criarLoja(repo, DONO, { nome: 'A', slug: 'disputada' }),
      criarLoja(repo, OUTRO, { nome: 'B', slug: 'disputada' }),
    ]);
    const ganhou = resultados.filter((r) => r.status === 'fulfilled');
    const perdeu = resultados.filter((r) => r.status === 'rejected') as PromiseRejectedResult[];
    assert.equal(ganhou.length, 1);
    assert.equal(perdeu.length, 1);
    assert.equal(perdeu[0]!.reason.motivo, 'slug_ocupado');
    const vencedor = resultados[0]!.status === 'fulfilled' ? 'u1' : 'u2';
    assert.equal(repo.lojas.get('disputada')?.ownerUid, vencedor);
  });

  it('a mesma conta em dois slugs ao mesmo tempo: só uma loja', async () => {
    const repo = new LojasFalsas();
    const resultados = await Promise.allSettled([
      criarLoja(repo, DONO, { nome: 'A', slug: 'loja_a' }),
      criarLoja(repo, DONO, { nome: 'B', slug: 'loja_b' }),
    ]);
    assert.equal(resultados.filter((r) => r.status === 'fulfilled').length, 1);
    assert.equal(repo.lojas.size, 1);
  });

  it('banco fora do ar ao gravar: "tente de novo" e nada gravado; depois funciona', async () => {
    const repo = new LojasFalsas();
    repo.falharGravacao = new Error('UNAVAILABLE');
    const erro = await criarLoja(repo, DONO, { nome: 'L', slug: 'loja_ju' }).catch((e) => e);
    assert.ok(erro instanceof ErroLoja);
    assert.equal(erro.motivo, 'falha_temporaria');
    assert.equal(erro.codigo, 'internal');
    assert.ok(!erro.message.includes('UNAVAILABLE'));
    assert.equal(repo.lojas.size, 0);

    repo.falharGravacao = null;
    await criarLoja(repo, DONO, { nome: 'L', slug: 'loja_ju' });
    assert.equal(repo.lojas.size, 1);
  });

  it('banco fora do ar ao ler o bloqueio: "tente de novo", não cria', async () => {
    const repo = new LojasFalsas();
    repo.falharLeitura = new Error('DEADLINE_EXCEEDED');
    assert.equal(
      await motivoDe(criarLoja(repo, DONO, { nome: 'L', slug: 'loja_ju' })),
      'falha_temporaria',
    );
    assert.equal(repo.lojas.size, 0);
  });
});
