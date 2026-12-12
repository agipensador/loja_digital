import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import type { Oferta } from '../src/a2/contrato';
import {
  aoGravarOferta,
  ESPERAS_MS,
  type ChaveDaLoja,
  type ConfiguracaoDoEnvio,
  type PortasDoEnvio,
  type RespostaHttp,
  type SituacaoDoEnvio,
} from '../src/a2/enviar_oferta';
import { ofertaDoApp } from './fakes';

const CONFIG: ConfiguracaoDoEnvio = {
  urlDoA2: 'https://a2.example/ingest',
  site: 'https://lojas.inforizz.com',
};

type Chamada = { url: string; chave: string; corpo: Oferta };

/** Banco e rede falsos. `respostas` sai em ordem; `Error` = falha de rede. */
class Falso implements PortasDoEnvio {
  ofertas = new Map<string, Oferta>();
  lojas = new Map<string, boolean>([['aal', true]]);
  chaves = new Map<string, ChaveDaLoja>([['aal', { chave: 'segredo-aal', storeKey: 'aal' }]]);
  situacoes: Array<{ id: string; situacao: SituacaoDoEnvio }> = [];
  chamadas: Chamada[] = [];
  esperas: number[] = [];
  respostas: Array<RespostaHttp | Error> = [];
  /** Roda depois de cada envio (para simular gravação no meio). */
  depoisDoEnvio: (() => void) | undefined;

  async lerOferta(id: string) {
    const o = this.ofertas.get(id);
    return o ? { ...o } : undefined;
  }
  async lojaAtiva(storeId: string) {
    return this.lojas.get(storeId) === true;
  }
  async lerChave(storeId: string) {
    return this.chaves.get(storeId);
  }
  async outraOfertaDoProduto(storeId: string, productId: string, excetoId: string) {
    for (const [id, o] of this.ofertas) {
      if (id !== excetoId && o.storeId === storeId && o.productId === productId) return id;
    }
    return undefined;
  }
  async gravarSituacao(id: string, situacao: SituacaoDoEnvio) {
    this.situacoes.push({ id, situacao });
  }
  async enviar(url: string, chave: string, corpo: Oferta) {
    this.chamadas.push({ url, chave, corpo });
    const r = this.respostas.shift() ?? { status: 200, corpo: { ok: true } };
    this.depoisDoEnvio?.();
    if (r instanceof Error) throw r;
    return r;
  }
  async esperar(ms: number) {
    this.esperas.push(ms);
  }
}

function comOferta(oferta: Oferta = ofertaDoApp()): Falso {
  const f = new Falso();
  f.ofertas.set('of1', oferta);
  return f;
}

describe('publicar (criar ou alterar)', () => {
  it('oferta nova vai ao A2 com a chave da loja e grava "enviada"', async () => {
    const f = comOferta();
    const r = await aoGravarOferta(f, CONFIG, 'of1', undefined, ofertaDoApp());
    assert.equal(r.acao, 'enviada');
    assert.equal(f.chamadas.length, 1);
    assert.equal(f.chamadas[0].url, 'https://a2.example/ingest');
    assert.equal(f.chamadas[0].chave, 'segredo-aal');
    assert.equal(f.chamadas[0].corpo.withdrawn, false);
    assert.equal(f.chamadas[0].corpo.url, 'https://lojas.inforizz.com/aal#/produto/p1');
    assert.deepEqual(f.situacoes, [
      { id: 'of1', situacao: { estado: 'enviada', erro: '', tentativas: 1 } },
    ]);
  });

  it('a gravação da própria situação não dispara outro envio (sem laço)', async () => {
    const antes = ofertaDoApp();
    const depois = { ...antes, a2Sync: { estado: 'enviada', erro: '', tentativas: 1 } };
    const f = comOferta(depois);
    const r = await aoGravarOferta(f, CONFIG, 'of1', antes, depois);
    assert.deepEqual(r, { acao: 'ignorada', motivo: 'sem_mudanca' });
    assert.equal(f.chamadas.length, 0);
    assert.equal(f.situacoes.length, 0);
  });

  it('o resultado do A2 gravado na oferta (L10) também não reenvia', async () => {
    // Só chega resultado de oferta que foi enviada: a2Sync já existe.
    const antes = ofertaDoApp({ a2Sync: { estado: 'enviada', erro: '', tentativas: 1, em: 1 } });
    const depois = { ...antes, status: 'approved' };
    const f = comOferta(depois);
    assert.equal((await aoGravarOferta(f, CONFIG, 'of1', antes, depois)).acao, 'ignorada');
    assert.equal(f.chamadas.length, 0);
  });

  it('preço mudado reenvia', async () => {
    const antes = ofertaDoApp();
    const depois = { ...antes, price: 29.9 };
    const f = comOferta(depois);
    await aoGravarOferta(f, CONFIG, 'of1', antes, depois);
    assert.equal(f.chamadas.length, 1);
    assert.equal(f.chamadas[0].corpo.price, 29.9);
  });

  it('rede caindo: até 5 tentativas, com espera crescente, e grava "falhou"', async () => {
    const f = comOferta();
    f.respostas = [new Error('ECONNRESET'), { status: 503, corpo: undefined }, new Error('x'), new Error('x'), new Error('x')];
    const r = await aoGravarOferta(f, CONFIG, 'of1', undefined, ofertaDoApp());
    assert.equal(f.chamadas.length, 5);
    assert.deepEqual(f.esperas, ESPERAS_MS);
    for (let i = 1; i < f.esperas.length; i++) assert.ok(f.esperas[i] > f.esperas[i - 1]);
    assert.equal(r.acao, 'enviada');
    assert.equal(f.situacoes.at(-1)?.situacao.estado, 'falhou');
    assert.equal(f.situacoes.at(-1)?.situacao.tentativas, 5);
    assert.match(f.situacoes.at(-1)?.situacao.erro ?? '', /5 tentativas/);
  });

  it('volta na terceira tentativa: para ali e grava "enviada" com 3', async () => {
    const f = comOferta();
    f.respostas = [new Error('x'), { status: 500, corpo: {} }, { status: 200, corpo: { ok: true } }];
    await aoGravarOferta(f, CONFIG, 'of1', undefined, ofertaDoApp());
    assert.equal(f.chamadas.length, 3);
    assert.deepEqual(f.situacoes.at(-1)?.situacao, { estado: 'enviada', erro: '', tentativas: 3 });
  });

  for (const [status, estado] of [
    [403, 'nao_autorizada'],
    [409, 'conflito'],
    [400, 'recusada'],
  ] as const) {
    it(`${status} não repete e grava "${estado}"`, async () => {
      const f = comOferta();
      f.respostas = [{ status, corpo: { ok: false, errors: ['title é obrigatório'] } }];
      await aoGravarOferta(f, CONFIG, 'of1', undefined, ofertaDoApp());
      assert.equal(f.chamadas.length, 1);
      assert.equal(f.esperas.length, 0);
      assert.equal(f.situacoes.at(-1)?.situacao.estado, estado);
      assert.ok(f.situacoes.at(-1)?.situacao.erro);
    });
  }

  it('a chave não vai no corpo nem na frase, mesmo que o A2 a repita', async () => {
    const f = comOferta();
    f.respostas = [{ status: 400, corpo: { ok: false, errors: ['chave segredo-aal inválida'] } }];
    await aoGravarOferta(f, CONFIG, 'of1', undefined, ofertaDoApp());
    assert.equal(JSON.stringify(f.chamadas[0].corpo).includes('segredo-aal'), false);
    const erro = f.situacoes.at(-1)?.situacao.erro ?? '';
    assert.equal(erro.includes('segredo-aal'), false);
    assert.match(erro, /chave \*\*\* inválida/);
  });

  it('mais de 10 imagens: vão as 10 primeiras (o A2 recusaria a oferta)', async () => {
    const imagens = Array.from({ length: 12 }, (_, i) => `https://x/${i}.jpg`);
    const f = comOferta(ofertaDoApp({ images: imagens }));
    await aoGravarOferta(f, CONFIG, 'of1', undefined, ofertaDoApp({ images: imagens }));
    assert.deepEqual(f.chamadas[0].corpo.images, imagens.slice(0, 10));
  });

  it('loja desativada não envia e grava "loja_inativa"', async () => {
    const f = comOferta();
    f.lojas.set('aal', false);
    await aoGravarOferta(f, CONFIG, 'of1', undefined, ofertaDoApp());
    assert.equal(f.chamadas.length, 0);
    assert.equal(f.situacoes.at(-1)?.situacao.estado, 'loja_inativa');
  });

  it('loja sem chave não envia e grava "sem_chave"', async () => {
    const f = comOferta();
    f.chaves.clear();
    await aoGravarOferta(f, CONFIG, 'of1', undefined, ofertaDoApp());
    assert.equal(f.chamadas.length, 0);
    assert.equal(f.situacoes.at(-1)?.situacao.estado, 'sem_chave');
  });

  it('sem a URL do A2 configurada não envia e grava "sem_configuracao"', async () => {
    const f = comOferta();
    await aoGravarOferta(f, { ...CONFIG, urlDoA2: ' ' }, 'of1', undefined, ofertaDoApp());
    assert.equal(f.chamadas.length, 0);
    assert.equal(f.situacoes.at(-1)?.situacao.estado, 'sem_configuracao');
  });

  it('a chave do A2 com outro nome de loja vai no campo storeId', async () => {
    const f = comOferta();
    f.chaves.set('aal', { chave: 'k', storeKey: 'aal-oficial' });
    await aoGravarOferta(f, CONFIG, 'of1', undefined, ofertaDoApp());
    assert.equal(f.chamadas[0].corpo.storeId, 'aal-oficial');
  });

  it('mudou durante o envio: manda de novo o conteúdo novo', async () => {
    const f = comOferta();
    let vez = 0;
    f.depoisDoEnvio = () => {
      if (vez++ === 0) f.ofertas.set('of1', ofertaDoApp({ price: 10 }));
    };
    await aoGravarOferta(f, CONFIG, 'of1', undefined, ofertaDoApp());
    assert.equal(f.chamadas.length, 2);
    assert.equal(f.chamadas[1].corpo.price, 10);
    assert.equal(f.situacoes.length, 1);
  });

  it('manda o documento de agora, não o do evento', async () => {
    const f = comOferta(ofertaDoApp({ price: 77 }));
    await aoGravarOferta(f, CONFIG, 'of1', undefined, ofertaDoApp({ price: 10 }));
    assert.equal(f.chamadas[0].corpo.price, 77);
  });

  it('apagada enquanto a publicação estava no ar: retira por último', async () => {
    const f = comOferta();
    f.respostas = [{ status: 503, corpo: undefined }];
    f.depoisDoEnvio = () => f.ofertas.delete('of1');
    const r = await aoGravarOferta(f, CONFIG, 'of1', undefined, ofertaDoApp());
    assert.equal(r.acao, 'retirada');
    assert.equal(f.chamadas.at(-1)?.corpo.withdrawn, true);
    assert.equal(f.situacoes.length, 0);
  });

  it('apagada antes de enviar: não envia nem grava', async () => {
    const f = new Falso();
    const r = await aoGravarOferta(f, CONFIG, 'of1', undefined, ofertaDoApp());
    assert.deepEqual(r, { acao: 'ignorada', motivo: 'apagada' });
    assert.equal(f.chamadas.length, 0);
    assert.equal(f.situacoes.length, 0);
  });
});

describe('reenviar sem mudar o conteúdo', () => {
  const comSync = (estado: string) =>
    ofertaDoApp({ a2Sync: { estado, erro: '', tentativas: 5, em: 1 } });

  for (const estado of ['falhou', 'conflito', 'nao_autorizada', 'sem_chave', 'sem_configuracao', 'loja_inativa']) {
    it(`regravar a oferta parada em "${estado}" envia de novo`, async () => {
      const antes = comSync(estado);
      const depois = { ...antes, updatedAt: { toDate: () => new Date() } };
      const f = comOferta(depois);
      const r = await aoGravarOferta(f, CONFIG, 'of1', antes, depois);
      assert.equal(r.acao, 'enviada');
      assert.equal(f.chamadas.length, 1);
    });
  }

  it('oferta que nunca passou pelo envio (anterior ao deploy) envia ao ser regravada', async () => {
    const antes = ofertaDoApp();
    const depois = { ...antes, updatedAt: { toDate: () => new Date() } };
    const f = comOferta(depois);
    await aoGravarOferta(f, CONFIG, 'of1', antes, depois);
    assert.equal(f.chamadas.length, 1);
  });

  it('o resultado do A2 (L10) numa oferta parada não reenvia (sem laço com a L10)', async () => {
    for (const mudanca of [{ status: 'rejected' }, { reviewNote: 'foto ruim' }]) {
      const antes = comSync('falhou');
      const depois = { ...antes, ...mudanca };
      const f = comOferta(depois);
      await aoGravarOferta(f, CONFIG, 'of1', antes, depois);
      assert.equal(f.chamadas.length, 0, JSON.stringify(mudanca));
    }
  });

  it('"enviada" ou "recusada" regravada igual não reenvia', async () => {
    for (const estado of ['enviada', 'recusada']) {
      const antes = comSync(estado);
      const depois = { ...antes, status: 'approved' };
      const f = comOferta(depois);
      await aoGravarOferta(f, CONFIG, 'of1', antes, depois);
      assert.equal(f.chamadas.length, 0, estado);
    }
  });

  it('a gravação da situação pela função nunca reenvia, qualquer que seja o estado', async () => {
    const antes = comSync('falhou');
    const depois = ofertaDoApp({ a2Sync: { estado: 'falhou', erro: '', tentativas: 5, em: 2 } });
    const f = comOferta(depois);
    await aoGravarOferta(f, CONFIG, 'of1', antes, depois);
    assert.equal(f.chamadas.length, 0);
  });
});

describe('retirar (apagar a oferta)', () => {
  it('manda withdrawn: true com o conteúdo de antes e não grava situação', async () => {
    const f = new Falso();
    const r = await aoGravarOferta(f, CONFIG, 'of1', ofertaDoApp(), undefined);
    assert.equal(r.acao, 'retirada');
    assert.equal(f.chamadas.length, 1);
    assert.equal(f.chamadas[0].corpo.withdrawn, true);
    assert.equal(f.chamadas[0].corpo.productId, 'p1');
    assert.equal(f.situacoes.length, 0);
  });

  it('retira mesmo com a loja desativada (é o que a tira da vitrine do A2)', async () => {
    const f = new Falso();
    f.lojas.set('aal', false);
    await aoGravarOferta(f, CONFIG, 'of1', ofertaDoApp(), undefined);
    assert.equal(f.chamadas.length, 1);
    assert.equal(f.chamadas[0].corpo.withdrawn, true);
  });

  it('tirou e publicou de novo: a retirada atrasada não vai', async () => {
    const f = new Falso();
    f.ofertas.set('of2', ofertaDoApp());
    const r = await aoGravarOferta(f, CONFIG, 'of1', ofertaDoApp(), undefined);
    assert.deepEqual(r, { acao: 'ignorada', motivo: 'publicada_de_novo' });
    assert.equal(f.chamadas.length, 0);
  });

  it('retirada que falha também tenta 5 vezes', async () => {
    const f = new Falso();
    f.respostas = Array.from({ length: 5 }, () => new Error('x'));
    const r = await aoGravarOferta(f, CONFIG, 'of1', ofertaDoApp(), undefined);
    assert.equal(f.chamadas.length, 5);
    assert.equal(r.acao === 'retirada' && r.situacao.estado, 'falhou');
  });

  it('sem chave ou sem URL: não envia', async () => {
    const semChave = new Falso();
    semChave.chaves.clear();
    await aoGravarOferta(semChave, CONFIG, 'of1', ofertaDoApp(), undefined);
    assert.equal(semChave.chamadas.length, 0);
    const semUrl = new Falso();
    await aoGravarOferta(semUrl, { ...CONFIG, urlDoA2: '' }, 'of1', ofertaDoApp(), undefined);
    assert.equal(semUrl.chamadas.length, 0);
  });

  it('publicou de novo entre duas tentativas da retirada: para de retirar e manda a nova por último', async () => {
    const f = new Falso();
    // 500 pode ter sido gravado no A2: a publicação não pode ficar antes dele.
    f.respostas = [{ status: 500, corpo: {} }];
    let vez = 0;
    f.depoisDoEnvio = () => {
      if (vez++ === 0) f.ofertas.set('of2', ofertaDoApp());
    };
    const r = await aoGravarOferta(f, CONFIG, 'of1', ofertaDoApp(), undefined);
    assert.equal(f.chamadas.length, 2);
    assert.equal(f.chamadas[0].corpo.withdrawn, true);
    assert.equal(f.chamadas[1].corpo.withdrawn, false);
    assert.equal(r.acao, 'enviada');
  });

  it('publicou de novo antes da retirada sair: nada é enviado', async () => {
    const f = new Falso();
    f.lerChave = async (storeId: string) => {
      f.ofertas.set('of2', ofertaDoApp());
      return f.chaves.get(storeId);
    };
    const r = await aoGravarOferta(f, CONFIG, 'of1', ofertaDoApp(), undefined);
    assert.deepEqual(r, { acao: 'ignorada', motivo: 'publicada_de_novo' });
    assert.equal(f.chamadas.length, 0);
  });

  it('tira e põe sem parar: no máximo uma volta por execução', async () => {
    const f = comOferta();
    let n = 0;
    // Cada envio apaga a oferta atual e cria outra do mesmo produto.
    f.depoisDoEnvio = () => {
      n++;
      f.ofertas.clear();
      f.ofertas.set(`of${n + 10}`, ofertaDoApp());
    };
    await aoGravarOferta(f, CONFIG, 'of1', undefined, ofertaDoApp());
    assert.ok(f.chamadas.length <= 3, `foram ${f.chamadas.length} envios`);
  });

  it('publicou de novo durante a retirada que deu certo: manda a oferta nova por último', async () => {
    const f = new Falso();
    let vez = 0;
    f.depoisDoEnvio = () => {
      if (vez++ === 0) f.ofertas.set('of2', ofertaDoApp());
    };
    const r = await aoGravarOferta(f, CONFIG, 'of1', ofertaDoApp(), undefined);
    assert.equal(f.chamadas.length, 2);
    assert.equal(f.chamadas[0].corpo.withdrawn, true);
    assert.equal(f.chamadas[1].corpo.withdrawn, false);
    assert.equal(r.acao, 'enviada');
    assert.equal(f.situacoes.at(-1)?.id, 'of2');
  });
});
