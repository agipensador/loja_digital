import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import {
  calcular,
  lerVariantes,
  mesDeSaoPaulo,
  motivoDoEvento,
  movimentos,
  type DocumentoDoProduto,
  type Evento,
} from '../src/estoque/historia';
import { registrarMudanca, Somar, type BancoDoEstoque, type Escrita } from '../src/estoque/registrar';

const tamanho = (name: string, price: number, stockByLocation: Record<string, number>) => ({
  name,
  price,
  stockByLocation,
});

const produto = (extra: DocumentoDoProduto = {}): DocumentoDoProduto => ({
  name: 'Linha azul',
  deleted: false,
  sizes: [tamanho('Único', 10, { principal: 5 })],
  ...extra,
});

const EM = new Date('2026-12-21T15:00:00Z');

const evento = (antes: DocumentoDoProduto | undefined, depois: DocumentoDoProduto | undefined, extra: Partial<Evento> = {}): Evento => ({
  productId: 'p1',
  eventoId: 'ev1',
  em: EM,
  por: 'donaJu',
  antes,
  depois,
  ...extra,
});

const mudanca = (id: string, motivo: string) => ({ id, motivo });

/** Banco falso: marcas num conjunto e documentos num mapa, com `Somar` e junção. */
class Banco implements BancoDoEstoque {
  marcas = new Set<string>();
  docs = new Map<string, Record<string, unknown>>();

  async gravarUmaVez(marca: string, escritas: Escrita[]): Promise<boolean> {
    if (this.marcas.has(marca)) return false;
    for (const e of escritas) {
      const atual = e.juntar ? (this.docs.get(e.caminho) ?? {}) : {};
      this.docs.set(e.caminho, juntar(atual, e.dados));
    }
    this.marcas.add(marca);
    return true;
  }
}

function juntar(atual: Record<string, unknown>, novo: Record<string, unknown>): Record<string, unknown> {
  const r: Record<string, unknown> = { ...atual };
  for (const [k, v] of Object.entries(novo)) {
    if (v instanceof Somar) r[k] = ((r[k] as number | undefined) ?? 0) + v.n;
    else if (v && typeof v === 'object' && !(v instanceof Date)) {
      r[k] = juntar((r[k] as Record<string, unknown>) ?? {}, v as Record<string, unknown>);
    } else r[k] = v;
  }
  return r;
}

describe('ler variantes', () => {
  it('formato antigo (stock único) vale para a unidade padrão', () => {
    assert.deepEqual(lerVariantes([{ name: 'P', price: 2, stock: 3 }]), [
      { nome: 'P', preco: 2, estoque: { principal: 3 } },
    ]);
  });

  it('lista ausente, mapa ou item torto não quebram', () => {
    assert.deepEqual(lerVariantes(undefined), []);
    assert.deepEqual(lerVariantes({}), []);
    assert.deepEqual(lerVariantes([null, 'x', { stockByLocation: { a: '2' } }]), [
      { nome: '', preco: 0, estoque: { a: 0 } },
    ]);
  });
});

describe('o que mudou em cada variante e unidade', () => {
  it('só a unidade que mudou vira movimento', () => {
    const antes = lerVariantes([tamanho('M', 10, { principal: 5, centro: 2 })]);
    const depois = lerVariantes([tamanho('M', 10, { principal: 3, centro: 2 })]);
    assert.deepEqual(movimentos(antes, depois), [
      { variante: 'M', locationId: 'principal', antes: 5, depois: 3, delta: -2 },
    ]);
  });

  it('unidade nova e unidade que sumiu contam do zero', () => {
    const antes = lerVariantes([tamanho('M', 10, { centro: 2 })]);
    const depois = lerVariantes([tamanho('M', 10, { principal: 4 })]);
    assert.deepEqual(movimentos(antes, depois), [
      { variante: 'M', locationId: 'centro', antes: 2, depois: 0, delta: -2 },
      { variante: 'M', locationId: 'principal', antes: 0, depois: 4, delta: 4 },
    ]);
  });

  it('variante renomeada na mesma posição não vira saída e entrada', () => {
    const antes = lerVariantes([tamanho('Azul', 10, { principal: 5 }), tamanho('Rosa', 10, { principal: 1 })]);
    const depois = lerVariantes([tamanho('Azul royal', 10, { principal: 5 }), tamanho('Rosa', 10, { principal: 1 })]);
    assert.deepEqual(movimentos(antes, depois), []);
    // Renomeada e com o número mexido: só a diferença, com o nome novo.
    const mexida = lerVariantes([tamanho('Azul royal', 10, { principal: 7 }), tamanho('Rosa', 10, { principal: 1 })]);
    assert.deepEqual(movimentos(antes, mexida), [
      { variante: 'Azul royal', locationId: 'principal', antes: 5, depois: 7, delta: 2 },
    ]);
  });

  it('variantes trocadas de lugar se acham pelo nome', () => {
    const antes = lerVariantes([tamanho('P', 10, { principal: 1 }), tamanho('G', 10, { principal: 2 })]);
    const depois = lerVariantes([tamanho('G', 10, { principal: 2 }), tamanho('P', 10, { principal: 1 })]);
    assert.deepEqual(movimentos(antes, depois), []);
  });

  it('uma variante sai e outra é renomeada na mesma gravação: sem trocar de lugar', () => {
    const antes = lerVariantes([tamanho('A', 10, { principal: 5 }), tamanho('B', 10, { principal: 3 })]);
    const depois = lerVariantes([tamanho('B2', 10, { principal: 3 })]);
    assert.deepEqual(movimentos(antes, depois), [
      { variante: 'B2', locationId: 'principal', antes: 0, depois: 3, delta: 3 },
      { variante: 'A', locationId: 'principal', antes: 5, depois: 0, delta: -5 },
      { variante: 'B', locationId: 'principal', antes: 3, depois: 0, delta: -3 },
    ]);
  });

  it('variante apagada com estoque é uma saída', () => {
    const antes = lerVariantes([tamanho('P', 10, { principal: 1 }), tamanho('G', 10, { principal: 2 })]);
    const depois = lerVariantes([tamanho('P', 10, { principal: 1 })]);
    assert.deepEqual(movimentos(antes, depois), [
      { variante: 'G', locationId: 'principal', antes: 2, depois: 0, delta: -2 },
    ]);
  });
});

describe('motivo', () => {
  it('vem da mudanca nova', () => {
    const antes = produto({ mudanca: mudanca('a', 'entrada') });
    assert.equal(motivoDoEvento(antes, produto({ mudanca: mudanca('b', 'venda_balcao') })), 'venda_balcao');
  });

  it('id repetido, ausente ou motivo desconhecido vira correção', () => {
    const antes = produto({ mudanca: mudanca('a', 'entrada') });
    assert.equal(motivoDoEvento(antes, produto({ mudanca: mudanca('a', 'venda_balcao') })), 'correcao');
    assert.equal(motivoDoEvento(antes, produto()), 'correcao');
    assert.equal(motivoDoEvento(antes, produto({ mudanca: { id: '', motivo: 'perda' } })), 'correcao');
    assert.equal(motivoDoEvento(antes, produto({ mudanca: mudanca('b', 'roubo') })), 'correcao');
  });

  it('produto novo é entrada, ou o motivo que veio (importação)', () => {
    assert.equal(motivoDoEvento(undefined, produto()), 'entrada');
    assert.equal(motivoDoEvento(undefined, produto({ mudanca: mudanca('a', 'importacao') })), 'importacao');
  });

  it('excluir (lixeira ou apagado) e restaurar vêm do deleted', () => {
    assert.equal(motivoDoEvento(produto(), produto({ deleted: true })), 'produto_excluido');
    assert.equal(motivoDoEvento(produto(), undefined), 'produto_excluido');
    assert.equal(motivoDoEvento(produto({ deleted: true }), produto()), 'produto_restaurado');
  });
});

describe('mês de São Paulo', () => {
  it('a virada é à meia-noite de Brasília, não à de Greenwich', () => {
    assert.equal(mesDeSaoPaulo(new Date('2027-01-01T02:59:59Z')), '2026-12');
    assert.equal(mesDeSaoPaulo(new Date('2027-01-01T03:00:00Z')), '2027-01');
  });
});

describe('calcular um evento', () => {
  it('venda no balcão: um movimento, soma em vendeu e o valor baixa', () => {
    const r = calcular(
      evento(
        produto({ mudanca: mudanca('a', 'entrada') }),
        produto({ sizes: [tamanho('Único', 10, { principal: 2 })], mudanca: mudanca('b', 'venda_balcao') }),
      ),
    )!;
    assert.equal(r.mes, '2026-12');
    assert.deepEqual(r.soma, { entrou: 0, vendeu: 3, perdeu: 0 });
    assert.equal(r.variacaoDoValorEmCentavos, -3000);
    assert.deepEqual(r.produto, { nome: 'Linha azul', entrou: 0, vendeu: 3, perdeu: 0 });
    assert.deepEqual(r.movimentos, [
      {
        id: 'ev1-0',
        productId: 'p1',
        ordem: 'p1|2026-12-21T15:00:00.000Z|ev1-0',
        nome: 'Linha azul',
        variante: 'Único',
        locationId: 'principal',
        antes: 5,
        depois: 2,
        delta: -3,
        motivo: 'venda_balcao',
        por: 'donaJu',
        em: EM,
      },
    ]);
  });

  it('só venda soma em vendeu; cancelamento desconta; perda e entrada no seu lugar', () => {
    const com = (motivo: string, q: number) =>
      calcular(
        evento(
          produto({ mudanca: mudanca('a', 'entrada') }),
          produto({ sizes: [tamanho('Único', 10, { principal: q })], mudanca: mudanca('b', motivo) }),
        ),
      )!.soma;
    assert.deepEqual(com('venda_site', 4), { entrou: 0, vendeu: 1, perdeu: 0 });
    assert.deepEqual(com('cancelamento', 7), { entrou: 0, vendeu: -2, perdeu: 0 });
    assert.deepEqual(com('perda', 1), { entrou: 0, vendeu: 0, perdeu: 4 });
    assert.deepEqual(com('entrada', 15), { entrou: 10, vendeu: 0, perdeu: 0 });
    assert.deepEqual(com('importacao', 6), { entrou: 1, vendeu: 0, perdeu: 0 });
    assert.deepEqual(com('correcao', 0), { entrou: 0, vendeu: 0, perdeu: 0 });
  });

  it('o "Desfazer" (mesmo motivo, diferença ao contrário) desconta a soma', () => {
    const com = (motivo: string, q: number) =>
      calcular(
        evento(
          produto({ mudanca: mudanca('a', 'entrada') }),
          produto({ sizes: [tamanho('Único', 10, { principal: q })], mudanca: mudanca('b', motivo) }),
        ),
      )!.soma;
    assert.deepEqual(com('entrada', 2), { entrou: -3, vendeu: 0, perdeu: 0 });
    assert.deepEqual(com('venda_balcao', 8), { entrou: 0, vendeu: -3, perdeu: 0 });
    assert.deepEqual(com('perda', 6), { entrou: 0, vendeu: 0, perdeu: -1 });
    // Planilha que baixa o número é acerto: não desconta a entrada.
    assert.deepEqual(com('importacao', 2), { entrou: 0, vendeu: 0, perdeu: 0 });
  });

  it('correção não entra em produtos do mês, mas mexe no valor', () => {
    const r = calcular(evento(produto(), produto({ sizes: [tamanho('Único', 10, { principal: 4 })] })))!;
    assert.equal(r.motivo, 'correcao');
    assert.equal(r.produto, undefined);
    assert.equal(r.variacaoDoValorEmCentavos, -1000);
    assert.equal(r.movimentos.length, 1);
  });

  it('produto criado é entrada de tudo que tem', () => {
    const r = calcular(evento(undefined, produto({ sizes: [tamanho('P', 2.5, { principal: 4, centro: 1 })] })))!;
    assert.equal(r.motivo, 'entrada');
    assert.deepEqual(r.soma, { entrou: 5, vendeu: 0, perdeu: 0 });
    assert.equal(r.variacaoDoValorEmCentavos, 1250);
    assert.deepEqual(
      r.movimentos.map((m) => [m.id, m.locationId, m.delta]),
      [
        ['ev1-0', 'centro', 1],
        ['ev1-1', 'principal', 4],
      ],
    );
  });

  it('produto excluído não é perda: fora das somas, baixa o valor', () => {
    const r = calcular(evento(produto(), produto({ deleted: true })))!;
    assert.equal(r.motivo, 'produto_excluido');
    assert.deepEqual(r.soma, { entrou: 0, vendeu: 0, perdeu: 0 });
    assert.equal(r.produto, undefined);
    assert.equal(r.variacaoDoValorEmCentavos, -5000);
    assert.equal(r.movimentos[0].delta, -5);
  });

  it('mexer no estoque de produto que está na lixeira não conta', () => {
    const naLixeira = produto({ deleted: true });
    assert.equal(calcular(evento(naLixeira, { ...naLixeira, sizes: [tamanho('Único', 10, { principal: 9 })] })), undefined);
  });

  it('mudança só de preço muda o valor, sem movimento', () => {
    const r = calcular(evento(produto(), produto({ sizes: [tamanho('Único', 12.3, { principal: 5 })] })))!;
    assert.deepEqual(r.movimentos, []);
    assert.equal(r.variacaoDoValorEmCentavos, 1150);
    assert.equal(r.produto, undefined);
  });

  it('nome, descrição ou foto sem estoque nem preço: nada a registrar', () => {
    assert.equal(calcular(evento(produto(), produto({ name: 'Linha azul royal' }))), undefined);
  });

  it('centavos não viram dízima', () => {
    const r = calcular(
      evento(produto({ sizes: [tamanho('Único', 0.1, { principal: 1 })] }), produto({ sizes: [tamanho('Único', 0.1, { principal: 3 })] })),
    )!;
    assert.equal(r.variacaoDoValorEmCentavos, 20);
  });
});

describe('registrar no banco', () => {
  const venda = () =>
    evento(
      produto({ mudanca: mudanca('a', 'entrada') }),
      produto({ sizes: [tamanho('Único', 10, { principal: 2 })], mudanca: mudanca('b', 'venda_balcao') }),
    );

  it('grava o movimento, a soma do mês e a marca do evento', async () => {
    const banco = new Banco();
    const r = await registrarMudanca(banco, 'armarinhosdaju', venda());
    assert.equal(r.registrado, true);
    assert.ok(banco.marcas.has('stores/armarinhosdaju/stockEventos/ev1'));
    const mov = banco.docs.get('stores/armarinhosdaju/stockMoves/ev1-0')!;
    assert.equal(mov.motivo, 'venda_balcao');
    assert.equal(mov.delta, -3);
    assert.equal(mov.por, 'donaJu');
    assert.deepEqual(banco.docs.get('stores/armarinhosdaju/stockMonths/2026-12'), {
      entrou: 0,
      vendeu: 3,
      perdeu: 0,
      variacaoDoValorEmCentavos: -3000,
    });
    assert.deepEqual(banco.docs.get('stores/armarinhosdaju/stockMonths/2026-12/produtos/p1'), {
      nome: 'Linha azul',
      entrou: 0,
      vendeu: 3,
      perdeu: 0,
    });
    assert.equal(mov.ordem, 'p1|2026-12-21T15:00:00.000Z|ev1-0');
  });

  it('o mesmo evento duas vezes conta uma', async () => {
    const banco = new Banco();
    await registrarMudanca(banco, 'armarinhosdaju', venda());
    const r = await registrarMudanca(banco, 'armarinhosdaju', venda());
    assert.deepEqual(r, { registrado: false, motivo: 'ja_contado' });
    assert.equal(banco.docs.get('stores/armarinhosdaju/stockMonths/2026-12')!.vendeu, 3);
  });

  it('dois eventos do mês somam', async () => {
    const banco = new Banco();
    await registrarMudanca(banco, 'armarinhosdaju', venda());
    await registrarMudanca(banco, 'armarinhosdaju', { ...venda(), eventoId: 'ev2' });
    const mes = banco.docs.get('stores/armarinhosdaju/stockMonths/2026-12')!;
    assert.equal(mes.vendeu, 6);
    assert.equal(mes.variacaoDoValorEmCentavos, -6000);
    assert.deepEqual(banco.docs.get('stores/armarinhosdaju/stockMonths/2026-12/produtos/p1'), {
      nome: 'Linha azul',
      entrou: 0,
      vendeu: 6,
      perdeu: 0,
    });
  });

  it('sem mudança de estoque nem de valor não grava nada', async () => {
    const banco = new Banco();
    const r = await registrarMudanca(banco, 'armarinhosdaju', evento(produto(), produto({ name: 'Outro nome' })));
    assert.deepEqual(r, { registrado: false, motivo: 'sem_mudanca' });
    assert.equal(banco.docs.size, 0);
    assert.equal(banco.marcas.size, 0);
  });

  it('só preço: soma o valor no mês, sem movimento e sem produtos', async () => {
    const banco = new Banco();
    await registrarMudanca(banco, 'armarinhosdaju', evento(produto(), produto({ sizes: [tamanho('Único', 11, { principal: 5 })] })));
    assert.deepEqual([...banco.docs.keys()], ['stores/armarinhosdaju/stockMonths/2026-12']);
    assert.equal(banco.docs.get('stores/armarinhosdaju/stockMonths/2026-12')!.variacaoDoValorEmCentavos, 500);
  });
});
