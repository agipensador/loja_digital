import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { calcularPedido, EntradaDaConta, ProdutoDoBanco } from '../src/pedido/conta';

const CAMISETA: ProdutoDoBanco = {
  name: 'Camiseta Básica',
  images: ['https://img/camiseta.jpg', 'https://img/2.jpg'],
  thumbs: ['https://img/camiseta_t.jpg'],
  sizes: [
    { name: 'P', price: 59.9, stockByLocation: { principal: 3, centro: 1 } },
    { name: 'M', price: 0.1, stockByLocation: { principal: 50 } },
  ],
};

const BONE: ProdutoDoBanco = {
  name: 'Boné 🧢',
  images: ['https://img/bone.jpg'],
  thumbs: [''],
  // Formato antigo: estoque único, da unidade padrão.
  sizes: [{ name: 'Único', price: 35, stock: 2 }],
};

function entrada(e: Partial<EntradaDaConta> = {}): EntradaDaConta {
  return {
    itens: [{ pid: 'camiseta', size: 'P', quantity: 2 }],
    produtos: { camiseta: CAMISETA, bone: BONE },
    unidade: {
      id: 'principal',
      offersPickup: true,
      offersShipping: true,
      offersOwnDelivery: true,
      offersUber: true,
      shippingFee: 25.5,
      uberFee: 12,
    },
    areas: [
      { locationId: 'principal', fee: 8, districts: ['São Leopoldo'], active: true },
      { locationId: 'principal', fee: 5, districts: ['Centro'], active: false },
      { locationId: 'centro', fee: 3, districts: ['Moinhos de Vento'], active: true },
      { locationId: 'principal', fee: 10, districts: ['Moinhos de Vento'], active: true },
    ],
    endereco: { bairro: 'Rio Branco', cidade: 'Sao Leopoldo' },
    metodo: 'retirada',
    ...e,
  };
}

describe('calcularPedido — itens', () => {
  it('usa nome, preço e imagem do banco e soma em centavos', () => {
    const r = calcularPedido(entrada());
    assert.ok(r.ok);
    assert.deepEqual(r.itens, [
      {
        pid: 'camiseta',
        size: 'P',
        quantity: 2,
        locationId: 'principal',
        name: 'Camiseta Básica',
        price: 59.9,
        image: 'https://img/camiseta_t.jpg',
      },
    ]);
    assert.equal(r.productsPrice, 119.8);
    assert.equal(r.deliveryPrice, 0);
    assert.equal(r.serviceFee, 0);
    assert.equal(r.platformFee, 0);
    assert.equal(r.price, 119.8);
  });

  it('dez itens de 0,10 dão 1,00 certinho (sem erro de vírgula)', () => {
    const r = calcularPedido(entrada({ itens: [{ pid: 'camiseta', size: 'M', quantity: 10 }] }));
    assert.ok(r.ok);
    assert.equal(r.price, 1);
  });

  it('item repetido vira uma linha só, somado; o estoque confere o total', () => {
    const r = calcularPedido(
      entrada({
        itens: [
          { pid: 'camiseta', size: 'P', quantity: 1 },
          { pid: 'bone', size: 'Único', quantity: 1 },
          { pid: 'camiseta', size: 'P', quantity: 2 },
        ],
      }),
    );
    assert.ok(r.ok);
    assert.deepEqual(
      r.itens.map((i) => [i.pid, i.quantity]),
      [
        ['camiseta', 3],
        ['bone', 1],
      ],
    );
    assert.equal(r.productsPrice, 214.7);
    const demais = calcularPedido(
      entrada({
        itens: [
          { pid: 'camiseta', size: 'P', quantity: 2 },
          { pid: 'camiseta', size: 'P', quantity: 2 },
        ],
      }),
    );
    assert.deepEqual(demais, { ok: false, motivo: 'sem_estoque', item: 'Camiseta Básica' });
  });

  it('nome com emoji passa como está; miniatura vazia cai na imagem', () => {
    const r = calcularPedido(entrada({ itens: [{ pid: 'bone', size: 'Único', quantity: 2 }] }));
    assert.ok(r.ok);
    assert.equal(r.itens[0].name, 'Boné 🧢');
    assert.equal(r.itens[0].image, 'https://img/bone.jpg');
  });

  it('produto sem imagem leva imagem vazia', () => {
    const r = calcularPedido(
      entrada({ produtos: { camiseta: { ...CAMISETA, images: [], thumbs: [] } } }),
    );
    assert.ok(r.ok);
    assert.equal(r.itens[0].image, '');
  });

  it('pedido vazio é recusado', () => {
    assert.deepEqual(calcularPedido(entrada({ itens: [] })), { ok: false, motivo: 'pedido_vazio' });
  });

  it('quantidade 0, negativa, quebrada, texto, acima de 99, ou 99 somada passando: quantidade_invalida', () => {
    for (const quantity of [0, -1, 1.5, NaN, 100, '2' as unknown as number]) {
      assert.deepEqual(
        calcularPedido(entrada({ itens: [{ pid: 'camiseta', size: 'M', quantity }] })),
        { ok: false, motivo: 'quantidade_invalida' },
        String(quantity),
      );
    }
    assert.deepEqual(
      calcularPedido(
        entrada({
          itens: [
            { pid: 'camiseta', size: 'M', quantity: 50 },
            { pid: 'camiseta', size: 'M', quantity: 50 },
          ],
        }),
      ),
      { ok: false, motivo: 'quantidade_invalida' },
    );
  });

  it('produto que não existe, apagado ou pid vazio: produto_sumiu', () => {
    for (const pid of ['nao_existe', '']) {
      assert.deepEqual(calcularPedido(entrada({ itens: [{ pid, size: 'P', quantity: 1 }] })), {
        ok: false,
        motivo: 'produto_sumiu',
      });
    }
    assert.deepEqual(
      calcularPedido(entrada({ produtos: { camiseta: { ...CAMISETA, deleted: true } } })),
      { ok: false, motivo: 'produto_sumiu' },
    );
  });

  it('tamanho que não existe mais: tamanho_sumiu com o nome', () => {
    assert.deepEqual(calcularPedido(entrada({ itens: [{ pid: 'camiseta', size: 'GG', quantity: 1 }] })), {
      ok: false,
      motivo: 'tamanho_sumiu',
      item: 'Camiseta Básica',
    });
  });

  it('preço 0, negativo ou que não é número: preco_invalido com o nome', () => {
    for (const price of [0, -10, '59.9', null, NaN]) {
      const p = { name: 'Meia', sizes: [{ name: 'U', price, stockByLocation: { principal: 9 } }] };
      assert.deepEqual(
        calcularPedido(entrada({ produtos: { meia: p }, itens: [{ pid: 'meia', size: 'U', quantity: 1 }] })),
        { ok: false, motivo: 'preco_invalido', item: 'Meia' },
        String(price),
      );
    }
  });

  it('sem estoque na unidade que atende: sem_estoque com o nome', () => {
    assert.deepEqual(calcularPedido(entrada({ itens: [{ pid: 'camiseta', size: 'P', quantity: 4 }] })), {
      ok: false,
      motivo: 'sem_estoque',
      item: 'Camiseta Básica',
    });
    // Outra unidade: vale o estoque dela (1), e o formato antigo não conta lá.
    const centro = { ...entrada().unidade, id: 'centro' };
    assert.equal(calcularPedido(entrada({ unidade: centro, itens: [{ pid: 'camiseta', size: 'P', quantity: 1 }] })).ok, true);
    assert.deepEqual(
      calcularPedido(entrada({ unidade: centro, itens: [{ pid: 'camiseta', size: 'P', quantity: 2 }] })),
      { ok: false, motivo: 'sem_estoque', item: 'Camiseta Básica' },
    );
    assert.deepEqual(
      calcularPedido(entrada({ unidade: centro, itens: [{ pid: 'bone', size: 'Único', quantity: 1 }] })),
      { ok: false, motivo: 'sem_estoque', item: 'Boné 🧢' },
    );
  });

  it('pedido de 1 milhão ou mais é recusado; logo abaixo passa', () => {
    const caro = (price: number) => ({
      name: 'Joia',
      sizes: [{ name: 'U', price, stockByLocation: { principal: 99 } }],
    });
    const item = [{ pid: 'joia', size: 'U', quantity: 1 }];
    assert.deepEqual(calcularPedido(entrada({ produtos: { joia: caro(1_000_000) }, itens: item })), {
      ok: false,
      motivo: 'valor_alto',
    });
    const r = calcularPedido(entrada({ produtos: { joia: caro(999_999.99) }, itens: item }));
    assert.ok(r.ok);
    assert.equal(r.price, 999_999.99);
  });
});

describe('calcularPedido — frete', () => {
  it('retirada é 0', () => {
    const r = calcularPedido(entrada({ metodo: 'retirada' }));
    assert.ok(r.ok);
    assert.equal(r.deliveryPrice, 0);
  });

  it('Correios é o shippingFee da unidade', () => {
    const r = calcularPedido(entrada({ metodo: 'correios' }));
    assert.ok(r.ok);
    assert.equal(r.deliveryPrice, 25.5);
    assert.equal(r.price, 145.3);
  });

  it('motoboy é o uberFee da unidade (a estimativa por distância não entra)', () => {
    const r = calcularPedido(entrada({ metodo: 'uber' }));
    assert.ok(r.ok);
    assert.equal(r.deliveryPrice, 12);
  });

  it('entrega própria: taxa da área ativa da unidade que cobre a cidade ou o bairro, sem ligar para acento', () => {
    const porCidade = calcularPedido(entrada({ metodo: 'entrega_propria' }));
    assert.ok(porCidade.ok);
    assert.equal(porCidade.deliveryPrice, 8);
    // Moinhos: a área da unidade "centro" (3) não vale para a "principal" (10).
    const porBairro = calcularPedido(
      entrada({ metodo: 'entrega_propria', endereco: { bairro: ' moinhos de vento ', cidade: 'Porto Alegre' } }),
    );
    assert.ok(porBairro.ok);
    assert.equal(porBairro.deliveryPrice, 10);
  });

  it('entrega própria sem área que cubra, só área inativa, ou endereço vazio: entrega_indisponivel', () => {
    for (const endereco of [
      { bairro: 'Centro', cidade: 'Porto Alegre' },
      { bairro: 'Partenon', cidade: 'Porto Alegre' },
      { bairro: '', cidade: '' },
      {},
    ]) {
      assert.deepEqual(calcularPedido(entrada({ metodo: 'entrega_propria', endereco })), {
        ok: false,
        motivo: 'entrega_indisponivel',
      });
    }
  });

  it('entrega própria: endereço em outra UF que a da unidade não cai na área (como o zoneFor do app)', () => {
    const unidade = { id: 'principal', offersOwnDelivery: true, state: 'RS' };
    const fora = calcularPedido(
      entrada({ metodo: 'entrega_propria', unidade, endereco: { bairro: 'Centro', cidade: 'Sao Leopoldo', estado: 'SP' } }),
    );
    assert.deepEqual(fora, { ok: false, motivo: 'entrega_indisponivel' });
    const dentro = calcularPedido(
      entrada({ metodo: 'entrega_propria', unidade, endereco: { bairro: 'Centro', cidade: 'Sao Leopoldo', estado: ' rs ' } }),
    );
    assert.ok(dentro.ok);
    // Unidade sem UF (formato antigo) não restringe.
    assert.ok(calcularPedido(entrada({ metodo: 'entrega_propria', endereco: { cidade: 'Sao Leopoldo', estado: 'SP' } })).ok);
  });

  it('pid com nome de propriedade de objeto (constructor, __proto__) é produto_sumiu', () => {
    for (const pid of ['constructor', '__proto__', 'toString']) {
      assert.deepEqual(calcularPedido(entrada({ itens: [{ pid, size: 'P', quantity: 1 }] })), {
        ok: false,
        motivo: 'produto_sumiu',
      });
    }
  });

  it('área sem locationId é da unidade padrão', () => {
    const r = calcularPedido(
      entrada({ metodo: 'entrega_propria', areas: [{ fee: 6.5, districts: ['Sao Leopoldo'] }] }),
    );
    assert.ok(r.ok);
    assert.equal(r.deliveryPrice, 6.5);
  });

  it('método que a unidade não oferece: entrega_indisponivel', () => {
    const nada = { id: 'principal', offersPickup: false, offersShipping: false };
    for (const metodo of ['retirada', 'correios', 'uber', 'entrega_propria']) {
      assert.deepEqual(calcularPedido(entrada({ unidade: nada, metodo })), {
        ok: false,
        motivo: 'entrega_indisponivel',
      });
    }
  });

  it('padrões do app: sem campo, retirada e Correios valem; motoboy e entrega própria não', () => {
    const vazia = { id: 'principal' };
    assert.equal(calcularPedido(entrada({ unidade: vazia, metodo: 'retirada' })).ok, true);
    const correios = calcularPedido(entrada({ unidade: vazia, metodo: 'correios' }));
    assert.ok(correios.ok);
    assert.equal(correios.deliveryPrice, 0);
    assert.equal(calcularPedido(entrada({ unidade: vazia, metodo: 'uber' })).ok, false);
    assert.equal(calcularPedido(entrada({ unidade: vazia, metodo: 'entrega_propria' })).ok, false);
  });

  it('método desconhecido ou taxa torta no banco (negativa, texto): entrega_indisponivel', () => {
    assert.deepEqual(calcularPedido(entrada({ metodo: 'drone' })), { ok: false, motivo: 'entrega_indisponivel' });
    for (const shippingFee of [-1, '25', NaN]) {
      assert.deepEqual(
        calcularPedido(entrada({ metodo: 'correios', unidade: { id: 'principal', shippingFee } })),
        { ok: false, motivo: 'entrega_indisponivel' },
        String(shippingFee),
      );
    }
  });
});
