// Regra pura do "Receber por Pix" (L20): formato da chave, do WhatsApp, do
// recebedor e da cidade, e os erros com a frase da tela. Sem Firebase.
// Formato do documento: ficha `_hub/fichas/LOJA-pix-direto.md`, "Formatos".

export type TipoChave = 'cpf' | 'cnpj' | 'email' | 'celular' | 'aleatoria';
export const TIPOS: readonly TipoChave[] = ['cpf', 'cnpj', 'email', 'celular', 'aleatoria'];

/** O código Pix aceita até 25 no nome e 15 na cidade (ficha, regra 10). */
export const RECEBEDOR_MAX = 25;
export const CIDADE_MAX = 15;
/** Limite do Banco Central para chave e-mail. */
export const EMAIL_MAX = 77;

export type MotivoRecebimento =
  | 'sem_login'
  | 'loja_invalida'
  | 'loja_nao_existe'
  | 'so_dono'
  | 'so_plataforma'
  | 'tipo_invalido'
  | 'chave_invalida'
  | 'recebedor_invalido'
  | 'cidade_invalida'
  | 'whatsapp_invalido'
  | 'pedido_invalido'
  | 'sem_chave'
  | 'chave_mudou'
  | 'falha_temporaria';

type Codigo =
  | 'unauthenticated'
  | 'invalid-argument'
  | 'not-found'
  | 'failed-precondition'
  | 'permission-denied'
  | 'internal';

const ERROS: Record<MotivoRecebimento, { codigo: Codigo; frase: string }> = {
  sem_login: { codigo: 'unauthenticated', frase: 'Entre na sua conta.' },
  loja_invalida: { codigo: 'invalid-argument', frase: 'Loja não informada.' },
  loja_nao_existe: { codigo: 'not-found', frase: 'Loja não encontrada.' },
  so_dono: {
    codigo: 'permission-denied',
    frase: 'Só o dono ou um sócio da loja pode informar o Pix.',
  },
  so_plataforma: {
    codigo: 'permission-denied',
    frase: 'Só o painel da plataforma libera o recebimento.',
  },
  tipo_invalido: {
    codigo: 'invalid-argument',
    frase: 'Escolha o tipo da chave: CPF, CNPJ, e-mail, celular ou aleatória.',
  },
  chave_invalida: {
    codigo: 'invalid-argument',
    frase: 'Chave Pix inválida para o tipo escolhido. Confira os números.',
  },
  recebedor_invalido: {
    codigo: 'invalid-argument',
    frase: `Informe o nome de quem recebe, com até ${RECEBEDOR_MAX} letras.`,
  },
  cidade_invalida: {
    codigo: 'invalid-argument',
    frase: `Informe a cidade, com até ${CIDADE_MAX} letras.`,
  },
  whatsapp_invalido: {
    codigo: 'invalid-argument',
    frase: 'WhatsApp inválido: informe DDD e número, ex.: (11) 91234-5678.',
  },
  pedido_invalido: { codigo: 'invalid-argument', frase: 'Diga se libera ou não.' },
  sem_chave: {
    codigo: 'failed-precondition',
    frase: 'A loja ainda não informou a chave Pix.',
  },
  chave_mudou: {
    codigo: 'failed-precondition',
    frase: 'A loja trocou o Pix enquanto você conferia. Confira de novo.',
  },
  falha_temporaria: {
    codigo: 'internal',
    frase: 'Não foi possível agora. Tente de novo em instantes.',
  },
};

export class ErroRecebimento extends Error {
  readonly codigo: Codigo;
  constructor(readonly motivo: MotivoRecebimento) {
    super(ERROS[motivo].frase);
    this.name = 'ErroRecebimento';
    this.codigo = ERROS[motivo].codigo;
  }
}

function todosIguais(d: string): boolean {
  return /^(\d)\1*$/.test(d);
}

/** Dígito verificador "módulo 11" com os pesos dados (CPF e CNPJ). */
function dv(numeros: string, pesos: number[], cpf: boolean): number {
  const soma = pesos.reduce((s, p, i) => s + Number(numeros[i]) * p, 0);
  if (cpf) {
    const r = (soma * 10) % 11;
    return r === 10 ? 0 : r;
  }
  const r = soma % 11;
  return r < 2 ? 0 : 11 - r;
}

export function cpfValido(d: string): boolean {
  if (!/^\d{11}$/.test(d) || todosIguais(d)) return false;
  const d1 = dv(d, [10, 9, 8, 7, 6, 5, 4, 3, 2], true);
  const d2 = dv(d, [11, 10, 9, 8, 7, 6, 5, 4, 3, 2], true);
  return d1 === Number(d[9]) && d2 === Number(d[10]);
}

export function cnpjValido(d: string): boolean {
  if (!/^\d{14}$/.test(d) || todosIguais(d)) return false;
  const p1 = [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
  const d1 = dv(d, p1, false);
  const d2 = dv(d, [6, ...p1], false);
  return d1 === Number(d[12]) && d2 === Number(d[13]);
}

/**
 * Celular brasileiro em dígitos nacionais (DDD + número), aceitando máscara e
 * DDI 55. `soMovel`: 11 dígitos com 9 na frente do número (a chave Pix é de
 * celular); senão vale também o fixo de 10 (WhatsApp Business num fixo).
 * Devolve só os dígitos nacionais, ou `undefined`.
 */
function telefoneNacional(bruto: string, soMovel: boolean): string | undefined {
  const limpo = bruto.replace(/[\s().-]/g, '');
  if (!/^\+?\d+$/.test(limpo)) return undefined;
  let d = limpo.replace('+', '');
  if (limpo.startsWith('+') || d.length > 11) {
    if (!d.startsWith('55')) return undefined;
    d = d.slice(2);
  }
  // DDD de 11 a 99 (nenhum começa nem termina em 0).
  if (!/^[1-9][1-9]/.test(d)) return undefined;
  if (d.length === 11) return d[2] === '9' ? d : undefined;
  if (d.length === 10 && !soMovel) return /^[2-5]$/.test(d[2]) ? d : undefined;
  return undefined;
}

/** Tipo + chave como a pessoa digitou → a chave no formato do Pix. */
export function normalizarChave(tipo: TipoChave, bruta: string): string | undefined {
  const t = bruta.trim();
  switch (tipo) {
    case 'cpf':
    case 'cnpj': {
      const d = t.replace(/[\s./-]/g, '');
      return (tipo === 'cpf' ? cpfValido(d) : cnpjValido(d)) ? d : undefined;
    }
    case 'email': {
      const e = t.toLowerCase();
      return e.length <= EMAIL_MAX && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e) ? e : undefined;
    }
    case 'celular': {
      const n = telefoneNacional(t, true);
      return n ? `+55${n}` : undefined;
    }
    case 'aleatoria': {
      const u = t.toLowerCase();
      return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(u)
        ? u
        : undefined;
    }
  }
}

/** WhatsApp da loja: só dígitos, com 55 (ficha). Sem DDI, o 55 entra. */
export function normalizarWhatsapp(bruto: string): string | undefined {
  const n = telefoneNacional(bruto.trim(), false);
  return n ? `55${n}` : undefined;
}

function texto(v: unknown, max: number): string | undefined {
  if (typeof v !== 'string') return undefined;
  const t = v.trim().replace(/\s+/g, ' ');
  // Sem caractere de controle (vai para o código Pix e para a tela).
  if (!t || [...t].length > max || /\p{Cc}/u.test(t)) return undefined;
  return t;
}

export interface PixDaLoja {
  tipo: TipoChave;
  chave: string;
  recebedor: string;
  cidade: string;
  whatsapp: string;
}

/** Confere e normaliza o pedido do `guardarPixDaLoja`. */
export function conferirPix(dados: unknown): PixDaLoja {
  const d = (dados ?? {}) as Record<string, unknown>;
  const tipo = d.tipo;
  if (typeof tipo !== 'string' || !(TIPOS as readonly string[]).includes(tipo)) {
    throw new ErroRecebimento('tipo_invalido');
  }
  const chave =
    typeof d.chave === 'string' ? normalizarChave(tipo as TipoChave, d.chave) : undefined;
  if (!chave) throw new ErroRecebimento('chave_invalida');
  const recebedor = texto(d.recebedor, RECEBEDOR_MAX);
  if (!recebedor) throw new ErroRecebimento('recebedor_invalido');
  const cidade = texto(d.cidade, CIDADE_MAX);
  if (!cidade) throw new ErroRecebimento('cidade_invalida');
  const whatsapp = typeof d.whatsapp === 'string' ? normalizarWhatsapp(d.whatsapp) : undefined;
  if (!whatsapp) throw new ErroRecebimento('whatsapp_invalido');
  return { tipo: tipo as TipoChave, chave, recebedor, cidade, whatsapp };
}
