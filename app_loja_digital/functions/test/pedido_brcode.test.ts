import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { crc16, formatarValor, limparIdentificador, limparTexto, montarPix } from '../src/pedido/brcode';

/** Lê os campos id+tamanho+valor de um trecho do código. */
function campos(s: string): Map<string, string> {
  const m = new Map<string, string>();
  let i = 0;
  while (i < s.length) {
    const id = s.slice(i, i + 2);
    const n = Number(s.slice(i + 2, i + 4));
    m.set(id, s.slice(i + 4, i + 4 + n));
    i += 4 + n;
  }
  return m;
}

const BASE = {
  chave: '123e4567-e12b-12d1-a456-426655440000',
  recebedor: 'Loja da Ju',
  cidade: 'Porto Alegre',
  valor: 59.9,
  identificador: 'AAL41',
};

function codigo(e: Partial<typeof BASE> & Record<string, unknown> = {}): string {
  const r = montarPix({ ...BASE, ...e } as typeof BASE);
  assert.ok(r.ok, `recusou: ${JSON.stringify(r)}`);
  return r.codigo;
}

describe('crc16 (CRC16-CCITT, polinômio 0x1021, início 0xFFFF)', () => {
  it('bate com o exemplo de QR estático do Manual de Padrões para Iniciação do Pix (Banco Central)', () => {
    // Fonte: Banco Central do Brasil, "Manual de Padrões para Iniciação do Pix",
    // exemplo de BR Code estático (chave aleatória, "Fulano de Tal", BRASILIA).
    const exemplo =
      '00020126580014br.gov.bcb.pix0136123e4567-e12b-12d1-a456-426655440000' +
      '5204000053039865802BR5913Fulano de Tal6008BRASILIA62070503***6304';
    assert.equal(crc16(exemplo), '1D3D');
  });

  it('bate com o valor de checagem do catálogo de CRC (CRC-16/CCITT-FALSE de "123456789" = 29B1)', () => {
    // Fonte: "Catalogue of parametrised CRC algorithms" (reveng.sourceforge.io),
    // CRC-16/IBM-3740 (antigo CCITT-FALSE), check = 0x29B1.
    assert.equal(crc16('123456789'), '29B1');
  });

  it('sempre 4 hexadecimais maiúsculos, com zero à esquerda', () => {
    for (const s of ['', 'a', '6304', 'Pix']) assert.match(crc16(s), /^[0-9A-F]{4}$/);
    assert.equal(crc16(''), 'FFFF');
  });
});

describe('montarPix', () => {
  it('monta campo a campo como a ficha manda, com o CRC do resto no fim', () => {
    const c = codigo();
    assert.ok(c.startsWith('000201'));
    const corpo = c.slice(0, -4);
    assert.ok(corpo.endsWith('6304'));
    assert.equal(c.slice(-4), crc16(corpo));
    const f = campos(corpo.slice(0, -4));
    assert.deepEqual([...f.keys()], ['00', '26', '52', '53', '54', '58', '59', '60', '62']);
    assert.equal(f.get('00'), '01');
    const conta = campos(f.get('26')!);
    assert.equal(conta.get('00'), 'br.gov.bcb.pix');
    assert.equal(conta.get('01'), BASE.chave);
    assert.equal(f.get('52'), '0000');
    assert.equal(f.get('53'), '986');
    assert.equal(f.get('54'), '59.90');
    assert.equal(f.get('58'), 'BR');
    assert.equal(f.get('59'), 'Loja da Ju');
    assert.equal(f.get('60'), 'Porto Alegre');
    assert.equal(campos(f.get('62')!).get('05'), 'AAL41');
  });

  it('reproduz o exemplo do Banco Central quando recebe os mesmos dados (com valor)', () => {
    const c = codigo({ recebedor: 'Fulano de Tal', cidade: 'BRASILIA', valor: 10, identificador: '' });
    assert.equal(
      c.slice(0, -4),
      '00020126580014br.gov.bcb.pix0136123e4567-e12b-12d1-a456-426655440000' +
        '520400005303986540510.005802BR5913Fulano de Tal6008BRASILIA62070503***6304',
    );
  });

  it('1234.5 vira 1234.50; centavo quebrado arredonda; 1 centavo vale', () => {
    assert.equal(formatarValor(1234.5), '1234.50');
    assert.equal(formatarValor(0.1 + 0.2), '0.30');
    assert.equal(formatarValor(19.999), '20.00');
    assert.equal(formatarValor(0.01), '0.01');
    assert.equal(formatarValor(999999.99), '999999.99');
    assert.equal(campos(codigo({ valor: 1234.5 }).slice(0, -8)).get('54'), '1234.50');
  });

  it('recusa valor 0, negativo, não número e de 1 milhão ou mais', () => {
    for (const valor of [0, -5, 0.004, NaN, Infinity, 1_000_000, 2_500_000.5]) {
      assert.deepEqual(montarPix({ ...BASE, valor }), { ok: false, motivo: 'valor_invalido' }, String(valor));
    }
    assert.deepEqual(montarPix({ ...BASE, valor: '10' as unknown as number }), {
      ok: false,
      motivo: 'valor_invalido',
    });
  });

  it('nome e cidade sem acento, sem emoji, cortados em 25 e 15', () => {
    const c = codigo({
      recebedor: 'Confecções São João 👕 & Filhos Ltda Me',
      cidade: 'São José dos Pinhais',
    });
    const f = campos(c.slice(0, -8));
    assert.equal(f.get('59'), 'Confeccoes Sao Joao Filho');
    assert.equal(f.get('59')!.length, 25);
    assert.equal(f.get('60'), 'Sao Jose dos Pi');
    assert.match(c, /^[\x20-\x7e]+$/);
    assert.equal(limparTexto('  Ana   Paula  ', 25), 'Ana Paula');
    assert.equal(limparTexto('Loja ABC Comercio de Rou pas', 25), 'Loja ABC Comercio de Rou');
  });

  it('nome ou cidade que fica vazio depois de limpar é recusado', () => {
    assert.deepEqual(montarPix({ ...BASE, recebedor: '👕🛍️' }), { ok: false, motivo: 'recebedor_invalido' });
    assert.deepEqual(montarPix({ ...BASE, recebedor: '   ' }), { ok: false, motivo: 'recebedor_invalido' });
    assert.deepEqual(montarPix({ ...BASE, cidade: '' }), { ok: false, motivo: 'cidade_invalida' });
  });

  it('identificador só A-Z e 0-9, até 25; vazio vira ***', () => {
    assert.equal(limparIdentificador('aal-41'), 'AAL41');
    assert.equal(limparIdentificador('Lója Çá 7'), 'LOJACA7');
    assert.equal(limparIdentificador('A'.repeat(30)), 'A'.repeat(25));
    assert.equal(limparIdentificador('---'), '***');
    assert.equal(campos(campos(codigo({ identificador: '🙂' }).slice(0, -8)).get('62')!).get('05'), '***');
  });

  it('chave vazia, com espaço, com acento ou maior que 77 é recusada; e-mail e celular passam como vieram', () => {
    for (const chave of ['', '   ', 'a b@c.com', 'joão@x.com', 'x'.repeat(78)]) {
      assert.deepEqual(montarPix({ ...BASE, chave }), { ok: false, motivo: 'chave_invalida' }, chave);
    }
    const email = campos(campos(codigo({ chave: 'loja@exemplo.com' }).slice(0, -8)).get('26')!).get('01');
    assert.equal(email, 'loja@exemplo.com');
    const cel = campos(campos(codigo({ chave: '+5551999998888' }).slice(0, -8)).get('26')!).get('01');
    assert.equal(cel, '+5551999998888');
    // Chave no teto (77) ainda cabe no campo 26 (99).
    assert.equal(codigo({ chave: 'x'.repeat(77) }).includes('2699'), true);
  });

  it('o mesmo pedido dá sempre o mesmo código (nada de hora ou sorteio)', () => {
    assert.equal(codigo(), codigo());
  });
});
