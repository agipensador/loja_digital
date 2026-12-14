// O código Pix copia-e-cola (L21, ficha LOJA-pix-direto, seção "Formatos"):
// QR estático do padrão do Banco Central (BR Code), com valor e
// identificador. Função pura: não fala com banco nem intermediário.
//
// Cada campo é id (2) + tamanho (2) + valor. O fim é `6304` + CRC16-CCITT
// (polinômio 0x1021, início 0xFFFF) de tudo até `6304`, em 4 hexadecimais.

export const RECEBEDOR_MAX = 25;
export const CIDADE_MAX = 15;
export const IDENTIFICADOR_MAX = 25;
/** Campo 26: 4 + 14 (`br.gov.bcb.pix`) + 4 + chave cabe em 99 com até 77. */
export const CHAVE_MAX = 77;
/** Sem identificador, o padrão manda `***`. */
export const SEM_IDENTIFICADOR = '***';

export interface EntradaDoPix {
  /** Chave já conferida e normalizada pela L20 (`guardarPixDaLoja`). */
  chave: string;
  recebedor: string;
  cidade: string;
  /** Em reais. */
  valor: number;
  identificador: string;
}

export type MotivoDoPix = 'chave_invalida' | 'recebedor_invalido' | 'cidade_invalida' | 'valor_invalido';

export type ResultadoDoPix = { ok: true; codigo: string } | { ok: false; motivo: MotivoDoPix };

/** CRC16-CCITT (FALSE): polinômio 0x1021, início 0xFFFF, sem reflexão. */
export function crc16(texto: string): string {
  let crc = 0xffff;
  for (const byte of Buffer.from(texto, 'utf8')) {
    crc ^= byte << 8;
    for (let i = 0; i < 8; i++) {
      crc = crc & 0x8000 ? ((crc << 1) ^ 0x1021) & 0xffff : (crc << 1) & 0xffff;
    }
  }
  return crc.toString(16).toUpperCase().padStart(4, '0');
}

function campo(id: string, valor: string): string {
  if (valor.length > 99) throw new Error(`campo ${id} passa de 99`);
  return id + String(valor.length).padStart(2, '0') + valor;
}

function semAcento(v: string): string {
  return v.normalize('NFD').replace(/[̀-ͯ]/g, '');
}

/**
 * Nome e cidade no código: sem acento, só letras, números, espaço, ponto e
 * hífen (emoji e símbolo saem), espaços repetidos viram um, cortado no teto.
 */
export function limparTexto(v: string, max: number): string {
  return semAcento(v)
    .replace(/[^A-Za-z0-9 .-]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, max)
    .trim();
}

/** Identificador: maiúsculas, só A-Z e 0-9, até 25; vazio vira `***`. */
export function limparIdentificador(v: string): string {
  const limpo = semAcento(v).toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, IDENTIFICADOR_MAX);
  return limpo === '' ? SEM_IDENTIFICADOR : limpo;
}

/** Valor com ponto e 2 casas (1234.5 → `1234.50`); `null` fora de 0,01..999.999,99. */
export function formatarValor(valor: number): string | null {
  if (typeof valor !== 'number' || !Number.isFinite(valor)) return null;
  const c = Math.round(valor * 100);
  if (c < 1 || c >= 100_000_000) return null;
  return `${Math.floor(c / 100)}.${String(c % 100).padStart(2, '0')}`;
}

/** Monta o código Pix estático, campo a campo, com o CRC no fim. */
export function montarPix(e: EntradaDoPix): ResultadoDoPix {
  const chave = typeof e.chave === 'string' ? e.chave.trim() : '';
  // A chave vai como está (a L20 já normalizou); só ASCII visível, sem espaço.
  if (chave === '' || chave.length > CHAVE_MAX || !/^[\x21-\x7e]+$/.test(chave)) {
    return { ok: false, motivo: 'chave_invalida' };
  }
  const recebedor = limparTexto(typeof e.recebedor === 'string' ? e.recebedor : '', RECEBEDOR_MAX);
  if (recebedor === '') return { ok: false, motivo: 'recebedor_invalido' };
  const cidade = limparTexto(typeof e.cidade === 'string' ? e.cidade : '', CIDADE_MAX);
  if (cidade === '') return { ok: false, motivo: 'cidade_invalida' };
  const valor = formatarValor(e.valor);
  if (valor === null) return { ok: false, motivo: 'valor_invalido' };
  const identificador = limparIdentificador(typeof e.identificador === 'string' ? e.identificador : '');

  const semCrc =
    campo('00', '01') +
    campo('26', campo('00', 'br.gov.bcb.pix') + campo('01', chave)) +
    campo('52', '0000') +
    campo('53', '986') +
    campo('54', valor) +
    campo('58', 'BR') +
    campo('59', recebedor) +
    campo('60', cidade) +
    campo('62', campo('05', identificador)) +
    '6304';
  return { ok: true, codigo: semCrc + crc16(semCrc) };
}
