// `criarPedido` (L22): conferência do pedido, cada recusa, a ordem das
// gravações e a mesma tentativa — com um banco falso em memória — e o banco
// real (FirestorePedidos) com um Firestore falso mínimo.
import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import type { Firestore } from 'firebase-admin/firestore';
import { paraHttpsError } from '../src/erros_http';
import { motivoDoEvento } from '../src/estoque/historia';
import {
  assinaturaSuspensa,
  conferirPedido,
  criarPedido,
  Decisao,
  ErroPedido,
  idDaTentativa,
  identificadorDoPedido,
  Leitura,
  MotivoPedido,
  RepositorioPedidos,
} from '../src/pedido/criar_pedido';
import { FirestorePedidos, lerPix } from '../src/pedido/firestore_pedidos';

const AGORA = new Date('2026-12-22T15:00:00Z');
const LOJA = 'loja_ju';
const UUID = '123e4567-e89b-42d3-a456-426614174000';
const ANA = { uid: 'ana' };
const BIA = { uid: 'bia' };

function bancoInicial(): Map<string, Record<string, unknown>> {
  const p = `stores/${LOJA}`;
  return new Map<string, Record<string, unknown>>([
    [p, { active: true, recebePix: true, masters: ['dona'] }],
    [
      `${p}/recebimento/pix`,
      { tipo: 'aleatoria', chave: UUID, recebedor: 'Armarinhos da Ju', cidade: 'Sao Paulo', whatsapp: '5511912345678', liberado: true },
    ],
    [`${p}/customers/ana`, { name: ' Ana Souza ', email: 'ana@exemplo.com', emailVerificado: true }],
    [`${p}/customers/bia`, { name: 'Bia', email: 'bia@exemplo.com', emailVerificado: true }],
    [`${p}/counters/ordercounter`, { current: 40 }],
    [`${p}/locations/principal`, { state: 'SP', offersPickup: true, offersOwnDelivery: true, offersShipping: true, shippingFee: 25 }],
    [`${p}/deliveryZones/z1`, { locationId: 'principal', fee: 10, districts: ['Centro'], active: true }],
    [`${p}/deliveryZones/z2`, { locationId: 'outra', fee: 3, districts: ['Centro'], active: true }],
    [
      `${p}/products/camisa`,
      {
        name: 'Camisa',
        images: ['https://img/camisa.jpg'],
        sizes: [
          { name: 'M', price: 50, stockByLocation: { principal: 2, outra: 7 } },
          { name: 'G', price: 55, stockByLocation: { principal: 1 } },
        ],
      },
    ],
    // Formato antigo: estoque único.
    [`${p}/products/bone`, { name: 'Boné', images: [], sizes: [{ name: 'U', price: 30, stock: 5 }] }],
  ]);
}

/** Banco falso: monta a `Leitura` pelos caminhos e aplica as gravações de uma vez. */
class PedidosFalso implements RepositorioPedidos {
  docs = bancoInicial();
  gravacoes: string[] = [];
  falhar: Error | null = null;

  async executar(
    storeId: string,
    uid: string,
    alvo: { pids: string[]; locationId: string; tentativaId: string },
    decidir: (l: Leitura) => Decisao,
  ): Promise<Decisao> {
    if (this.falhar) throw this.falhar;
    const p = `stores/${storeId}`;
    const t = this.docs.get(`${p}/pedidoTentativas/${alvo.tentativaId}`);
    const de = (c: string) => [...this.docs.entries()].filter(([k]) => k.startsWith(`${p}/${c}/`));
    const produtos: Leitura['produtos'] = {};
    for (const pid of alvo.pids) produtos[pid] = this.docs.get(`${p}/products/${pid}`);
    const d = decidir({
      jaCriado: t && t.uid === uid ? { orderId: t.orderId as string, total: t.total as number } : undefined,
      loja: this.docs.get(p),
      pix: lerPix(this.docs.get(`${p}/recebimento/pix`)),
      cliente: this.docs.get(`${p}/customers/${uid}`),
      aguardando: de('orders').filter(([, o]) => o.user === uid && o.status === 4).length,
      contador: this.docs.has(`${p}/counters/ordercounter`) ? this.docs.get(`${p}/counters/ordercounter`)!.current : 0,
      produtos,
      unidade: this.docs.get(`${p}/locations/${alvo.locationId}`),
      areas: de('deliveryZones').map(([k, v]) => ({ ...v, id: k.split('/').pop()! })),
    });
    if (d.tipo === 'criar') {
      // Tudo ou nada, como a transação.
      const novo = new Map(this.docs);
      for (const g of d.gravacoes) {
        const k = `${p}/${g.caminho}`;
        if (g.modo === 'criar' && novo.has(k)) throw new Error('ALREADY_EXISTS');
        const dados = g.campoDaHora ? { ...g.dados, [g.campoDaHora]: 'HORA_DO_SERVIDOR' } : g.dados;
        novo.set(k, g.modo === 'mesclar' ? { ...novo.get(k), ...dados } : dados);
      }
      this.docs = novo;
      this.gravacoes.push(...d.gravacoes.map((g) => `${g.modo} ${g.caminho}`));
    }
    return d;
  }

  doc(caminho: string) {
    return this.docs.get(`stores/${LOJA}/${caminho}`);
  }
}

const pedido = (extra: Record<string, unknown> = {}) => ({
  storeId: LOJA,
  itens: [
    { pid: 'camisa', size: 'M', quantity: 1, locationId: 'principal' },
    { pid: 'bone', size: 'U', quantity: 1, locationId: 'principal' },
  ],
  endereco: null,
  entrega: { method: 'retirada' },
  totalEsperado: 80,
  chaveDaTentativa: 'tentativa-0001',
  ...extra,
});

const endereco = {
  street: 'Rua A',
  number: '10',
  complement: '',
  district: 'Centro',
  zipCode: '01001000',
  city: 'São Paulo',
  state: 'SP',
};

async function erroDe(p: Promise<unknown>): Promise<ErroPedido> {
  try {
    await p;
  } catch (e) {
    assert.ok(e instanceof ErroPedido, `esperava ErroPedido, veio ${String(e)}`);
    return e;
  }
  assert.fail('esperava recusa');
}

async function motivoDe(p: Promise<unknown>): Promise<MotivoPedido> {
  return (await erroDe(p)).motivo;
}

function semGravar(repo: PedidosFalso) {
  assert.deepEqual(repo.gravacoes, []);
  assert.deepEqual(repo.doc('counters/ordercounter'), { current: 40 });
}

describe('criarPedido — caminho feliz', () => {
  it('cria o pedido 41 aguardando pagamento, com preço do banco e o Pix da loja', async () => {
    const repo = new PedidosFalso();
    assert.deepEqual(await criarPedido(repo, ANA, pedido(), AGORA), { orderId: '41', total: 80 });

    const o = repo.doc('orders/41')!;
    assert.equal(o.status, 4);
    assert.equal(o.user, 'ana');
    assert.equal(o.price, 80);
    assert.equal(o.productsPrice, 80);
    assert.equal(o.deliveryPrice, 0);
    assert.equal(o.serviceFee, 0);
    assert.equal(o.platformFee, 0);
    assert.equal(o.payment, 'Pix direto para a loja');
    assert.equal(o.locationId, 'principal');
    assert.equal(o.date, 'HORA_DO_SERVIDOR');
    assert.deepEqual(o.address, {});
    assert.deepEqual(o.cliente, { nome: 'Ana Souza' });
    assert.deepEqual(o.items, [
      { pid: 'camisa', size: 'M', quantity: 1, locationId: 'principal', name: 'Camisa', price: 50, image: 'https://img/camisa.jpg' },
      { pid: 'bone', size: 'U', quantity: 1, locationId: 'principal', name: 'Boné', price: 30, image: '' },
    ]);
    assert.deepEqual(o.shipping, {
      method: 'retirada',
      carrier: '',
      trackingCode: '',
      trackingUrl: '',
      shippedAt: null,
      scheduledDate: null,
      preferredDate: null,
      zoneId: '',
    });
    const pg = o.pagamento as Record<string, unknown>;
    assert.equal(pg.forma, 'pix_loja');
    assert.equal(pg.situacao, 'aguardando');
    assert.equal(pg.valor, 80);
    assert.deepEqual(pg.venceEm, new Date('2026-12-23T15:00:00Z'));
    assert.equal(pg.identificador, 'LOJAJU41');
    assert.equal(pg.recebedor, 'Armarinhos da Ju');
    assert.equal(pg.whatsappDaLoja, '5511912345678');
    assert.equal(pg.chaveDaTentativa, 'tentativa-0001');
    const codigo = pg.copiaECola as string;
    assert.ok(codigo.includes(UUID));
    assert.ok(codigo.includes('540580.00'));
    assert.ok(codigo.includes('0508LOJAJU41'));
  });

  it('baixa o estoque na unidade, numera e grava na ordem: estoque, contador, pedido, tentativa', async () => {
    const repo = new PedidosFalso();
    await criarPedido(repo, ANA, pedido(), AGORA);
    assert.deepEqual(repo.gravacoes, [
      'mesclar products/camisa',
      'mesclar products/bone',
      'substituir counters/ordercounter',
      'criar orders/41',
      `criar pedidoTentativas/${idDaTentativa('ana', 'tentativa-0001')}`,
    ]);
    const camisa = repo.doc('products/camisa')!;
    assert.deepEqual(camisa.sizes, [
      { name: 'M', price: 50, stockByLocation: { principal: 1, outra: 7 } },
      { name: 'G', price: 55, stockByLocation: { principal: 1 } },
    ]);
    assert.equal(camisa.name, 'Camisa', 'mesclar não apaga o resto do produto');
    assert.equal(camisa.updatedAt, 'HORA_DO_SERVIDOR');
    // Formato antigo vira estoque por unidade, como o app faz ao salvar.
    assert.deepEqual(repo.doc('products/bone')!.sizes, [{ name: 'U', price: 30, stockByLocation: { principal: 4 } }]);
    assert.deepEqual(repo.doc('counters/ordercounter'), { current: 41 });
    assert.equal(repo.doc(`pedidoTentativas/${idDaTentativa('ana', 'tentativa-0001')}`)!.orderId, '41');
  });

  it('linhas repetidas do mesmo item baixam a soma', async () => {
    const repo = new PedidosFalso();
    const itens = [
      { pid: 'camisa', size: 'M', quantity: 1 },
      { pid: 'camisa', size: 'M', quantity: 1 },
    ];
    await criarPedido(repo, ANA, pedido({ itens, totalEsperado: 100 }), AGORA);
    const m = (repo.doc('products/camisa')!.sizes as { stockByLocation: Record<string, number> }[])[0];
    assert.equal(m.stockByLocation.principal, 0);
  });

  it('entrega própria: frete da área escolhida e o zoneId gravado', async () => {
    const repo = new PedidosFalso();
    const r = await criarPedido(
      repo,
      ANA,
      pedido({
        endereco,
        entrega: { method: 'entrega_propria', zoneId: 'z1', preferredDate: '2026-12-24T12:00:00Z' },
        totalEsperado: 90,
      }),
      AGORA,
    );
    assert.deepEqual(r, { orderId: '41', total: 90 });
    const o = repo.doc('orders/41')!;
    assert.equal(o.deliveryPrice, 10);
    assert.deepEqual(o.address, endereco);
    const s = o.shipping as Record<string, unknown>;
    assert.equal(s.zoneId, 'z1');
    assert.deepEqual(s.preferredDate, new Date('2026-12-24T12:00:00Z'));
  });

  it('entrega própria sem zoneId: acha a área da unidade e grava qual foi', async () => {
    const repo = new PedidosFalso();
    await criarPedido(repo, ANA, pedido({ endereco, entrega: { method: 'entrega_propria' }, totalEsperado: 90 }), AGORA);
    assert.equal((repo.doc('orders/41')!.shipping as Record<string, unknown>).zoneId, 'z1');
  });

  it('área de outra unidade ou que não existe → entrega_indisponivel', async () => {
    for (const zoneId of ['z2', 'nao-existe']) {
      const repo = new PedidosFalso();
      const p = pedido({ endereco, entrega: { method: 'entrega_propria', zoneId }, totalEsperado: 83 });
      assert.equal(await motivoDe(criarPedido(repo, ANA, p, AGORA)), 'entrega_indisponivel');
      semGravar(repo);
    }
  });

  it('contador que não existe: o primeiro pedido é o 1', async () => {
    const repo = new PedidosFalso();
    repo.docs.delete(`stores/${LOJA}/counters/ordercounter`);
    assert.equal((await criarPedido(repo, ANA, pedido(), AGORA)).orderId, '1');
    assert.equal((repo.doc('orders/1')!.pagamento as Record<string, unknown>).identificador, 'LOJAJU1');
  });

  it('loja sem unidade cadastrada usa a unidade padrão virtual', async () => {
    const repo = new PedidosFalso();
    repo.docs.delete(`stores/${LOJA}/locations/principal`);
    assert.equal((await criarPedido(repo, ANA, pedido(), AGORA)).orderId, '41');
  });
});

describe('criarPedido — a mesma tentativa', () => {
  it('a mesma chave do mesmo cliente devolve o pedido já criado, sem criar outro', async () => {
    const repo = new PedidosFalso();
    const a = await criarPedido(repo, ANA, pedido(), AGORA);
    const gravadas = repo.gravacoes.length;
    const b = await criarPedido(repo, ANA, pedido(), AGORA);
    assert.deepEqual(b, a);
    assert.equal(repo.gravacoes.length, gravadas);
    assert.deepEqual(repo.doc('counters/ordercounter'), { current: 41 });
  });

  it('a mesma chave volta o pedido mesmo se a loja deixou de receber depois', async () => {
    const repo = new PedidosFalso();
    await criarPedido(repo, ANA, pedido(), AGORA);
    repo.docs.set(`stores/${LOJA}`, { active: false });
    assert.deepEqual(await criarPedido(repo, ANA, pedido(), AGORA), { orderId: '41', total: 80 });
  });

  it('a mesma chave de outra conta é outra tentativa', async () => {
    const repo = new PedidosFalso();
    await criarPedido(repo, ANA, pedido(), AGORA);
    assert.equal((await criarPedido(repo, BIA, pedido(), AGORA)).orderId, '42');
    assert.notEqual(idDaTentativa('ana', 'x'), idDaTentativa('bia', 'x'));
  });

  it('dois clientes no último item: um leva, o outro recebe sem_estoque com o nome', async () => {
    const repo = new PedidosFalso();
    const itens = [{ pid: 'camisa', size: 'G', quantity: 1 }];
    assert.equal((await criarPedido(repo, ANA, pedido({ itens, totalEsperado: 55 }), AGORA)).orderId, '41');
    const e = await erroDe(criarPedido(repo, BIA, pedido({ itens, totalEsperado: 55, chaveDaTentativa: 'outra-tentativa' }), AGORA));
    assert.equal(e.motivo, 'sem_estoque');
    assert.deepEqual(e.extra, { item: 'Camisa' });
  });
});

describe('criarPedido — recusas (nada é gravado)', () => {
  it('sem login', async () => {
    const repo = new PedidosFalso();
    assert.equal(await motivoDe(criarPedido(repo, undefined, pedido(), AGORA)), 'sem_login');
    assert.equal(await motivoDe(criarPedido(repo, { uid: '' }, pedido(), AGORA)), 'sem_login');
    semGravar(repo);
  });

  it('sem cadastro na loja (L30)', async () => {
    const repo = new PedidosFalso();
    assert.equal(await motivoDe(criarPedido(repo, { uid: 'caio' }, pedido(), AGORA)), 'sem_cadastro');
    semGravar(repo);
  });

  it('loja que não recebe: inativa, sem recebePix, Pix não liberado, sem Pix, sem WhatsApp, loja que não existe', async () => {
    const casos: Array<(d: Map<string, Record<string, unknown>>) => void> = [
      (d) => d.set(`stores/${LOJA}`, { active: false, recebePix: true }),
      (d) => d.set(`stores/${LOJA}`, { active: true, recebePix: false }),
      (d) => d.set(`stores/${LOJA}/recebimento/pix`, { ...d.get(`stores/${LOJA}/recebimento/pix`), liberado: false }),
      (d) => d.delete(`stores/${LOJA}/recebimento/pix`),
      (d) => d.set(`stores/${LOJA}/recebimento/pix`, { ...d.get(`stores/${LOJA}/recebimento/pix`), whatsapp: '' }),
      (d) => d.delete(`stores/${LOJA}`),
    ];
    for (const mexer of casos) {
      const repo = new PedidosFalso();
      mexer(repo.docs);
      assert.equal(await motivoDe(criarPedido(repo, ANA, pedido(), AGORA)), 'loja_nao_recebe');
      semGravar(repo);
    }
  });

  it('Pix guardado estragado (recebedor vazio) → loja_nao_recebe, sem a chave no log', async () => {
    const repo = new PedidosFalso();
    repo.docs.set(`stores/${LOJA}/recebimento/pix`, { ...repo.docs.get(`stores/${LOJA}/recebimento/pix`), recebedor: '' });
    const linhas: string[] = [];
    const original = console.error;
    console.error = (...a: unknown[]) => linhas.push(a.map(String).join(' '));
    try {
      assert.equal(await motivoDe(criarPedido(repo, ANA, pedido(), AGORA)), 'loja_nao_recebe');
    } finally {
      console.error = original;
    }
    assert.equal(linhas.length, 1);
    assert.ok(!linhas[0].includes(UUID));
    semGravar(repo);
  });

  it('total diferente do que o cliente viu → total_mudou com o total novo', async () => {
    const repo = new PedidosFalso();
    const e = await erroDe(criarPedido(repo, ANA, pedido({ totalEsperado: 79.99 }), AGORA));
    assert.equal(e.motivo, 'total_mudou');
    assert.deepEqual(e.extra, { total: 80 });
    const h = paraHttpsError(e);
    assert.equal(h.code, 'aborted');
    assert.deepEqual(h.details, { motivo: 'total_mudou', total: 80 });
    semGravar(repo);
  });

  it('centavo de vírgula não conta como total mudado', async () => {
    const repo = new PedidosFalso();
    assert.equal((await criarPedido(repo, ANA, pedido({ totalEsperado: 80.0000001 }), AGORA)).total, 80);
  });

  it('3 aguardando na loja → muitos_aguardando; pedido pago ou de outro cliente não conta', async () => {
    const repo = new PedidosFalso();
    const p = `stores/${LOJA}/orders`;
    repo.docs.set(`${p}/1`, { user: 'ana', status: 4 });
    repo.docs.set(`${p}/2`, { user: 'ana', status: 4 });
    repo.docs.set(`${p}/3`, { user: 'ana', status: 1 });
    repo.docs.set(`${p}/4`, { user: 'bia', status: 4 });
    assert.equal((await criarPedido(repo, ANA, pedido(), AGORA)).orderId, '41');
    assert.equal(
      await motivoDe(criarPedido(repo, ANA, pedido({ chaveDaTentativa: 'tentativa-0002' }), AGORA)),
      'muitos_aguardando',
    );
  });

  it('sem estoque, produto apagado, tamanho que sumiu: motivo e nome do item', async () => {
    const casos: Array<[Record<string, unknown>, MotivoPedido]> = [
      [{ itens: [{ pid: 'camisa', size: 'M', quantity: 3 }], totalEsperado: 150 }, 'sem_estoque'],
      [{ itens: [{ pid: 'sumiu', size: 'M', quantity: 1 }], totalEsperado: 50 }, 'produto_sumiu'],
      [{ itens: [{ pid: 'camisa', size: 'GG', quantity: 1 }], totalEsperado: 50 }, 'tamanho_sumiu'],
      [{ itens: [{ pid: 'camisa', size: 'M', quantity: 0 }], totalEsperado: 50 }, 'quantidade_invalida'],
    ];
    for (const [extra, motivo] of casos) {
      const repo = new PedidosFalso();
      assert.equal(await motivoDe(criarPedido(repo, ANA, pedido(extra), AGORA)), motivo);
      semGravar(repo);
    }
  });

  it('item de unidade sem estoque nela (estoque só na outra) → sem_estoque', async () => {
    const repo = new PedidosFalso();
    repo.docs.set(`stores/${LOJA}/locations/outra`, { offersPickup: true });
    const itens = [{ pid: 'camisa', size: 'G', quantity: 1, locationId: 'outra' }];
    assert.equal(await motivoDe(criarPedido(repo, ANA, pedido({ itens, totalEsperado: 55 }), AGORA)), 'sem_estoque');
  });

  it('unidade que não existe (e não é a padrão) → unidade_invalida', async () => {
    const repo = new PedidosFalso();
    const itens = [{ pid: 'camisa', size: 'M', quantity: 1, locationId: 'fechada' }];
    assert.equal(await motivoDe(criarPedido(repo, ANA, pedido({ itens, totalEsperado: 50 }), AGORA)), 'unidade_invalida');
  });

  it('número de pedido que já existe (contador atrasado) não sobrescreve: falha_temporaria', async () => {
    const repo = new PedidosFalso();
    repo.docs.set(`stores/${LOJA}/orders/41`, { user: 'outro', status: 1, price: 999 });
    assert.equal(await motivoDe(criarPedido(repo, ANA, pedido(), AGORA)), 'falha_temporaria');
    assert.equal(repo.doc('orders/41')!.price, 999);
    semGravar(repo);
  });

  it('falha do banco → falha_temporaria (frase de tente de novo)', async () => {
    const repo = new PedidosFalso();
    repo.falhar = new Error('DEADLINE_EXCEEDED');
    const original = console.error;
    console.error = () => {};
    try {
      const e = await erroDe(criarPedido(repo, ANA, pedido(), AGORA));
      assert.equal(e.motivo, 'falha_temporaria');
      assert.equal(paraHttpsError(e).code, 'internal');
    } finally {
      console.error = original;
    }
  });
});

describe('conferirPedido', () => {
  const motivo = (d: unknown): MotivoPedido => {
    try {
      conferirPedido(d);
    } catch (e) {
      assert.ok(e instanceof ErroPedido);
      return e.motivo;
    }
    assert.fail('esperava recusa');
  };

  it('loja torta', () => {
    assert.equal(motivo(pedido({ storeId: 'A B' })), 'loja_invalida');
    assert.equal(motivo(pedido({ storeId: 7 })), 'loja_invalida');
    assert.equal(motivo(null), 'loja_invalida');
  });

  it('itens: não lista, vazio, demais, pid com barra, unidade misturada', () => {
    assert.equal(motivo(pedido({ itens: 'x' })), 'pedido_invalido');
    assert.equal(motivo(pedido({ itens: [] })), 'pedido_vazio');
    assert.equal(motivo(pedido({ itens: Array.from({ length: 51 }, () => ({ pid: 'a', size: 'M', quantity: 1 })) })), 'pedido_invalido');
    assert.equal(motivo(pedido({ itens: [{ pid: 'a/b', size: 'M', quantity: 1 }] })), 'pedido_invalido');
    assert.equal(
      motivo(
        pedido({
          itens: [
            { pid: 'a', size: 'M', quantity: 1, locationId: 'principal' },
            { pid: 'b', size: 'M', quantity: 1, locationId: 'outra' },
          ],
        }),
      ),
      'pedido_invalido',
    );
  });

  it('entrega: método desconhecido, zona torta, data inválida', () => {
    assert.equal(motivo(pedido({ entrega: { method: 'drone' } })), 'pedido_invalido');
    assert.equal(motivo(pedido({ entrega: undefined })), 'pedido_invalido');
    assert.equal(motivo(pedido({ entrega: { method: 'retirada', zoneId: 'a/b' } })), 'pedido_invalido');
    assert.equal(motivo(pedido({ entrega: { method: 'retirada', preferredDate: 'amanhã' } })), 'pedido_invalido');
  });

  it('entrega sem endereço (ou com endereço torto) → endereco_invalido; retirada não precisa', () => {
    assert.equal(motivo(pedido({ entrega: { method: 'correios' } })), 'endereco_invalido');
    assert.equal(motivo(pedido({ entrega: { method: 'correios' }, endereco: { ...endereco, district: '' } })), 'endereco_invalido');
    assert.equal(motivo(pedido({ endereco: { ...endereco, street: 5 } })), 'endereco_invalido');
    assert.equal(motivo(pedido({ endereco: 'Rua A' })), 'endereco_invalido');
    assert.equal(conferirPedido(pedido()).endereco, null);
  });

  it('total e chave da tentativa', () => {
    assert.equal(motivo(pedido({ totalEsperado: 0 })), 'pedido_invalido');
    assert.equal(motivo(pedido({ totalEsperado: '80' })), 'pedido_invalido');
    assert.equal(motivo(pedido({ totalEsperado: Number.NaN })), 'pedido_invalido');
    assert.equal(motivo(pedido({ chaveDaTentativa: 'curta' })), 'pedido_invalido');
    assert.equal(motivo(pedido({ chaveDaTentativa: 'com espaço 123' })), 'pedido_invalido');
    assert.equal(motivo(pedido({ chaveDaTentativa: undefined })), 'pedido_invalido');
  });

  it('unidade ausente vira a padrão', () => {
    assert.equal(conferirPedido(pedido({ itens: [{ pid: 'a', size: 'M', quantity: 1 }] })).locationId, 'principal');
  });
});

describe('revisão da L22', () => {
  it('endereço longo: o identificador corta o endereço, nunca o número, e é o mesmo no código Pix', async () => {
    assert.equal(identificadorDoPedido('loja_de_roupas_da_maria_eduarda', 41), 'LOJADEROUPASDAMARIAEDUA41');
    assert.equal(identificadorDoPedido('loja_de_roupas_da_maria_eduarda', 12345).length, 25);
    assert.ok(identificadorDoPedido('loja_de_roupas_da_maria_eduarda', 12345).endsWith('12345'));
    const repo = new PedidosFalso();
    const longa = 'loja_de_roupas_da_maria_eduarda';
    for (const [k, v] of [...repo.docs.entries()]) {
      repo.docs.set(k.replace(`stores/${LOJA}`, `stores/${longa}`), v);
    }
    await criarPedido(repo, ANA, pedido({ storeId: longa }), AGORA);
    const pg = repo.docs.get(`stores/${longa}/orders/41`)!.pagamento as Record<string, string>;
    assert.equal(pg.identificador, 'LOJADEROUPASDAMARIAEDUA41');
    assert.ok(pg.copiaECola.includes(`0525${pg.identificador}`));
  });

  it('assinatura suspensa (cobertura + 5 dias passou) com active ainda true → loja_nao_recebe', async () => {
    const repo = new PedidosFalso();
    const loja = repo.docs.get(`stores/${LOJA}`)!;
    repo.docs.set(`stores/${LOJA}`, {
      ...loja,
      subscription: { startedAt: new Date('2026-08-01T00:00:00Z'), trialEndsAt: new Date('2026-11-01T00:00:00Z') },
    });
    assert.equal(await motivoDe(criarPedido(repo, ANA, pedido(), AGORA)), 'loja_nao_recebe');
    semGravar(repo);
  });

  it('assinatura: grátis, paga, na carência e sem datas vendem; Timestamp do Firestore vale', () => {
    const ts = (iso: string) => ({ toDate: () => new Date(iso) });
    assert.equal(assinaturaSuspensa(undefined, AGORA), false);
    assert.equal(assinaturaSuspensa({}, AGORA), false);
    assert.equal(assinaturaSuspensa({ trialEndsAt: ts('2027-01-01T00:00:00Z') }, AGORA), false);
    // Venceu em 19/12: carência até 24/12.
    assert.equal(assinaturaSuspensa({ trialEndsAt: ts('2026-12-19T00:00:00Z') }, AGORA), false);
    assert.equal(assinaturaSuspensa({ trialEndsAt: ts('2026-12-17T15:00:00Z') }, AGORA), true);
    assert.equal(
      assinaturaSuspensa({ trialEndsAt: ts('2026-10-01T00:00:00Z'), paidUntil: ts('2027-01-01T00:00:00Z') }, AGORA),
      false,
    );
    // Sem trialEndsAt: início + 90 dias.
    assert.equal(assinaturaSuspensa({ startedAt: ts('2026-09-01T00:00:00Z') }, AGORA), true);
    assert.equal(assinaturaSuspensa({ startedAt: ts('2026-10-01T00:00:00Z') }, AGORA), false);
  });

  it('tamanho com nome repetido no cadastro: só o primeiro (o cobrado) perde estoque', async () => {
    const repo = new PedidosFalso();
    repo.docs.set(`stores/${LOJA}/products/camisa`, {
      name: 'Camisa',
      sizes: [
        { name: 'M', price: 50, stockByLocation: { principal: 2 } },
        { name: 'M', price: 50, stockByLocation: { principal: 9 } },
      ],
    });
    await criarPedido(repo, ANA, pedido({ itens: [{ pid: 'camisa', size: 'M', quantity: 2 }], totalEsperado: 100 }), AGORA);
    assert.deepEqual(repo.doc('products/camisa')!.sizes, [
      { name: 'M', price: 50, stockByLocation: { principal: 0 } },
      { name: 'M', price: 50, stockByLocation: { principal: 9 } },
    ]);
  });

  it('revisor: a baixa grava mudanca venda_site (L38), com id novo a cada pedido', async () => {
    const repo = new PedidosFalso();
    // Antes: a última gravação do app (L39) deixou uma mudanca de entrada.
    const inicial = { ...repo.doc('products/camisa')!, mudanca: { id: 'app0000000000000001', motivo: 'entrada' } };
    repo.docs.set(`stores/${LOJA}/products/camisa`, inicial);
    await criarPedido(repo, ANA, pedido(), AGORA);
    const depois1 = repo.doc('products/camisa')!;
    // Sem `mudanca` nova, a história do estoque conta a venda do site como correção.
    assert.equal(motivoDoEvento(inicial, depois1), 'venda_site');
    await criarPedido(repo, BIA, pedido({ itens: [{ pid: 'camisa', size: 'M', quantity: 1 }], totalEsperado: 50 }), AGORA);
    const depois2 = repo.doc('products/camisa')!;
    assert.equal(motivoDoEvento(depois1, depois2), 'venda_site');
  });

  it('data preferida fora de 2000–2100 é recusa do pedido, não falha do banco', () => {
    for (const preferredDate of [8.64e15, '0099-01-01T00:00:00Z', '2200-01-01']) {
      assert.throws(
        () => conferirPedido(pedido({ entrega: { method: 'retirada', preferredDate } })),
        (e: unknown) => e instanceof ErroPedido && e.motivo === 'pedido_invalido',
      );
    }
  });
});

describe('identificador e frases', () => {
  it('identificador: slug em maiúsculas sem _ nem - e o número', () => {
    assert.equal(identificadorDoPedido('loja_ju', 41), 'LOJAJU41');
    assert.equal(identificadorDoPedido('aal', 7), 'AAL7');
    assert.equal(identificadorDoPedido('arm-da-ju', 3), 'ARMDAJU3');
  });

  it('cada recusa vira HttpsError com frase em português e o motivo', () => {
    const e = paraHttpsError(new ErroPedido('loja_nao_recebe'));
    assert.equal(e.code, 'failed-precondition');
    assert.equal(e.message, 'Esta loja ainda não vende pelo site.');
    assert.deepEqual(e.details, { motivo: 'loja_nao_recebe' });
    assert.equal(paraHttpsError(new ErroPedido('muitos_aguardando')).code, 'resource-exhausted');
    assert.deepEqual(paraHttpsError(new ErroPedido('sem_estoque', { item: 'Camisa' })).details, {
      motivo: 'sem_estoque',
      item: 'Camisa',
    });
  });
});

describe('FirestorePedidos (banco real, Firestore falso)', () => {
  function bancoFalso() {
    const docs = new Map(bancoInicial());
    const passos: string[] = [];
    type Filtro = [string, unknown];
    const consulta = (col: string, filtros: Filtro[] = [], limite = Infinity) => ({
      tipo: 'consulta' as const,
      col,
      where: (campo: string, _op: string, valor: unknown) => consulta(col, [...filtros, [campo, valor]], limite),
      limit: (n: number) => consulta(col, filtros, n),
      ler: () => {
        const achados = [...docs.entries()]
          .filter(([k]) => k.startsWith(`${col}/`) && !k.slice(col.length + 1).includes('/'))
          .filter(([, v]) => filtros.every(([c, x]) => v[c] === x))
          .slice(0, limite);
        return { size: achados.length, docs: achados.map(([k, v]) => ({ id: k.split('/').pop()!, data: () => v })) };
      },
    });
    const ref = (path: string) => ({ tipo: 'doc' as const, path, collection: (c: string) => colecao(`${path}/${c}`) });
    const colecao = (col: string) => Object.assign(consulta(col), { doc: (id: string) => ref(`${col}/${id}`) });
    const db = {
      collection: (c: string) => colecao(c),
      runTransaction: async <T>(f: (tx: unknown) => Promise<T>) => {
        const fila: Array<() => void> = [];
        let gravou = false;
        const tx = {
          get: async (r: ReturnType<typeof ref> | ReturnType<typeof consulta>) => {
            assert.ok(!gravou, 'leitura depois de gravação');
            if (r.tipo === 'consulta') {
              passos.push(`query ${r.col}`);
              return r.ler();
            }
            passos.push(`get ${r.path}`);
            return {
              exists: docs.has(r.path),
              data: () => docs.get(r.path),
              get: (c: string) => docs.get(r.path)?.[c],
            };
          },
          set: (r: { path: string }, d: Record<string, unknown>, o?: { merge?: boolean }) => {
            gravou = true;
            passos.push(`set${o?.merge ? '+merge' : ''} ${r.path}`);
            fila.push(() => docs.set(r.path, o?.merge ? { ...docs.get(r.path), ...d } : d));
          },
          create: (r: { path: string }, d: Record<string, unknown>) => {
            gravou = true;
            passos.push(`create ${r.path}`);
            fila.push(() => {
              if (docs.has(r.path)) throw new Error('ALREADY_EXISTS');
              docs.set(r.path, d);
            });
          },
        };
        const r = await f(tx);
        const copia = new Map(docs);
        try {
          fila.forEach((p) => p());
        } catch (e) {
          docs.clear();
          copia.forEach((v, k) => docs.set(k, v));
          throw e;
        }
        return r;
      },
    };
    return { db: db as unknown as Firestore, docs, passos };
  }

  it('lê tudo antes de gravar e grava com create/merge, a hora do servidor nos campos', async () => {
    const { db, docs, passos } = bancoFalso();
    assert.deepEqual(await criarPedido(new FirestorePedidos(db), ANA, pedido(), AGORA), { orderId: '41', total: 80 });
    const p = `stores/${LOJA}`;
    assert.deepEqual(passos.filter((s) => !s.startsWith('get') && !s.startsWith('query')), [
      `set+merge ${p}/products/camisa`,
      `set+merge ${p}/products/bone`,
      `set ${p}/counters/ordercounter`,
      `create ${p}/orders/41`,
      `create ${p}/pedidoTentativas/${idDaTentativa('ana', 'tentativa-0001')}`,
    ]);
    assert.ok(passos.includes(`query ${p}/orders`));
    assert.ok(passos.includes(`get ${p}/customers/ana`));
    const o = docs.get(`${p}/orders/41`)!;
    assert.equal(o.status, 4);
    assert.equal(o.date?.constructor?.name, 'ServerTimestampTransform');
    assert.equal(docs.get(`${p}/products/camisa`)!.name, 'Camisa');
  });

  it('a mesma tentativa só lê a marca e devolve o pedido', async () => {
    const { db, passos } = bancoFalso();
    const repo = new FirestorePedidos(db);
    await criarPedido(repo, ANA, pedido(), AGORA);
    passos.length = 0;
    assert.deepEqual(await criarPedido(repo, ANA, pedido(), AGORA), { orderId: '41', total: 80 });
    assert.deepEqual(passos, [`get stores/${LOJA}/pedidoTentativas/${idDaTentativa('ana', 'tentativa-0001')}`]);
  });

  it('pedido aguardando conta pela consulta (user + status 4)', async () => {
    const { db, docs } = bancoFalso();
    for (const n of [1, 2, 3]) docs.set(`stores/${LOJA}/orders/${n}`, { user: 'ana', status: 4 });
    assert.equal(await motivoDe(criarPedido(new FirestorePedidos(db), ANA, pedido(), AGORA)), 'muitos_aguardando');
  });

  it('lerPix: sem chave conta como sem Pix', () => {
    assert.equal(lerPix(undefined), undefined);
    assert.equal(lerPix({ chave: '' }), undefined);
    assert.deepEqual(lerPix({ chave: 'k', liberado: 'sim' }), {
      chave: 'k',
      recebedor: '',
      cidade: '',
      whatsapp: '',
      liberado: false,
    });
  });
});
