// A plataforma põe e tira Administrador (sócio, `masters`) de qualquer loja
// (L44). Sem Firebase: recebe o banco por parâmetro para ser testado com um
// falso. Ficha `_hub/fichas/LOJA-equipe-pelo-painel.md` (Formatos e Regras).
//
// Só o superadmin chama. Tudo o que decide (loja, cadastro da pessoa, equipe,
// bloqueio) é lido na mesma transação que grava `masters` e o registro em
// `stores/{id}/equipeHistorico`: dois toques ou dois painéis não duplicam.
// O registro guarda só códigos de conta; e-mail e nome nunca vão ao banco do
// registro nem ao log.

export type MotivoEquipe =
  | 'sem_login'
  | 'so_plataforma'
  | 'loja_invalida'
  | 'loja_nao_existe'
  | 'pedido_invalido'
  | 'loja_sem_dono'
  | 'nao_entrou_na_loja'
  | 'email_nao_confirmado'
  | 'ja_e_da_equipe'
  | 'conta_bloqueada'
  | 'limite_de_socios'
  | 'dono_nao_sai'
  | 'nao_e_socio'
  | 'falha_temporaria';

type Codigo =
  | 'unauthenticated'
  | 'permission-denied'
  | 'invalid-argument'
  | 'not-found'
  | 'failed-precondition'
  | 'already-exists'
  | 'internal';

/** Até 3 em `masters`, contando o dono (`StoreAccount.maxMasters` do app). */
export const MAX_SOCIOS = 3;

// Frases da ficha (agente não muda). As duas do cadastro são as de
// `recusaParaEquipe` (lib/models/cadastro_na_loja.dart), como estão.
const ERROS: Record<MotivoEquipe, { codigo: Codigo; frase: string }> = {
  sem_login: { codigo: 'unauthenticated', frase: 'Entre na sua conta.' },
  so_plataforma: {
    codigo: 'permission-denied',
    frase: 'Só a equipe da plataforma muda os administradores por aqui.',
  },
  loja_invalida: { codigo: 'invalid-argument', frase: 'Loja não informada.' },
  loja_nao_existe: { codigo: 'not-found', frase: 'Loja não encontrada.' },
  pedido_invalido: {
    codigo: 'invalid-argument',
    frase: 'Informe o e-mail de quem entra ou a conta de quem sai.',
  },
  loja_sem_dono: {
    codigo: 'failed-precondition',
    frase: 'Esta loja ainda não tem dono. O dono precisa entrar primeiro.',
  },
  nao_entrou_na_loja: {
    codigo: 'failed-precondition',
    frase:
      'Ninguém com este e-mail entrou nesta loja. A pessoa precisa abrir a loja e tocar em "Entrar" primeiro.',
  },
  email_nao_confirmado: {
    codigo: 'failed-precondition',
    frase:
      'Esta pessoa ainda não confirmou o e-mail. Peça para ela abrir o link que recebeu por e-mail e depois abrir a loja de novo.',
  },
  ja_e_da_equipe: {
    codigo: 'already-exists',
    frase: 'Esta pessoa já faz parte da equipe. Se for funcionária, a loja precisa tirá-la antes.',
  },
  conta_bloqueada: { codigo: 'failed-precondition', frase: 'Esta conta está bloqueada na plataforma.' },
  limite_de_socios: { codigo: 'failed-precondition', frase: 'Esta loja já tem 3 donos ou sócios.' },
  dono_nao_sai: { codigo: 'failed-precondition', frase: 'O dono da loja não sai por aqui.' },
  nao_e_socio: { codigo: 'not-found', frase: 'Esta pessoa não é administradora desta loja.' },
  falha_temporaria: { codigo: 'internal', frase: 'Não foi possível agora. Tente de novo em instantes.' },
};

export class ErroEquipe extends Error {
  readonly codigo: Codigo;
  constructor(readonly motivo: MotivoEquipe) {
    super(ERROS[motivo].frase);
    this.name = 'ErroEquipe';
    this.codigo = ERROS[motivo].codigo;
  }
}

/** Quem a ação procura: pelo e-mail (adicionar) ou pela conta (remover). */
export type Alvo = { tipo: 'email'; email: string } | { tipo: 'uid'; uid: string };

/** O `customers/{uid}` achado pelo e-mail, com o que a regra precisa saber dele. */
export interface Cadastro {
  uid: string;
  emailVerificado: boolean;
  /** Tem `stores/{id}/staff/{uid}` (funcionário ou gerente). */
  ehStaff: boolean;
  /** `users/{uid}.blocked == true`. */
  bloqueado: boolean;
}

/** O que a transação leu. `cadastro` só vem quando o alvo é um e-mail. */
export interface Retrato {
  loja: { masters: string[]; ownerUid: string } | undefined;
  cadastro: Cadastro | undefined;
}

export interface Registro {
  acao: 'adicionou' | 'removeu';
  alvoUid: string;
  porUid: string;
  origem: 'plataforma';
  em: unknown;
}

/** O que se grava, na mesma transação: `masters` da loja e um registro. */
export interface Mudanca {
  masters: string[];
  registro: Registro;
}

export interface RepositorioEquipe {
  ehSuperadmin(uid: string): Promise<boolean>;
  /**
   * Numa transação: lê a loja (e, para e-mail, o cadastro, a equipe e o
   * bloqueio da pessoa), chama `decidir` e grava o que ela devolver. Se
   * `decidir` lança, nada é gravado e o erro sobe.
   */
  mudar(storeId: string, alvo: Alvo, decidir: (r: Retrato) => Mudanca): Promise<Mudanca>;
}

type Auth = { uid?: unknown } | null | undefined;

function uidDe(auth: Auth): string {
  const uid = typeof auth?.uid === 'string' ? auth.uid : '';
  if (!uid) throw new ErroEquipe('sem_login');
  return uid;
}

/** Mesmo formato de `recebimento.ts` e `a2/conexao.ts`. */
function storeIdDe(dados: unknown): string {
  const id = (dados as { storeId?: unknown } | null | undefined)?.storeId;
  if (typeof id !== 'string' || !/^[a-z0-9][a-z0-9_-]{1,63}$/.test(id)) {
    throw new ErroEquipe('loja_invalida');
  }
  return id;
}

/** E-mail em minúsculas e sem espaços nas pontas (como o app grava em `customers`). */
export function normalizarEmail(email: string): string {
  return email.trim().toLowerCase();
}

/**
 * Lê `acao` e o alvo. E-mail: sem espaço no meio, com um `@` entre dois
 * pedaços, até 254 letras. Conta: o formato de uid do Firebase (sem `/`,
 * para não virar outro caminho no banco).
 */
export function lerPedido(dados: unknown): { acao: 'adicionar' | 'remover'; alvo: Alvo } {
  const d = (dados ?? {}) as { acao?: unknown; email?: unknown; uid?: unknown };
  if (d.acao === 'adicionar') {
    const email = typeof d.email === 'string' ? normalizarEmail(d.email) : '';
    if (!email || email.length > 254 || !/^[^\s@]+@[^\s@]+$/.test(email)) {
      throw new ErroEquipe('pedido_invalido');
    }
    return { acao: 'adicionar', alvo: { tipo: 'email', email } };
  }
  if (d.acao === 'remover') {
    const uid = typeof d.uid === 'string' ? d.uid : '';
    if (!/^[A-Za-z0-9_-]{1,128}$/.test(uid)) throw new ErroEquipe('pedido_invalido');
    return { acao: 'remover', alvo: { tipo: 'uid', uid } };
  }
  throw new ErroEquipe('pedido_invalido');
}

/**
 * A regra, pura: o que muda em `masters` e o registro, ou o erro. Chamada
 * dentro da transação com o que acabou de ser lido.
 */
export function decidirMudanca(
  acao: 'adicionar' | 'remover',
  alvo: Alvo,
  r: Retrato,
  porUid: string,
  agora: unknown,
): Mudanca {
  const loja = r.loja;
  if (!loja) throw new ErroEquipe('loja_nao_existe');
  if (acao === 'adicionar') {
    // Loja esperando o `pendingOwnerEmail`: a regra do dono exige `masters`
    // vazio para ele assumir.
    if (loja.masters.length === 0) throw new ErroEquipe('loja_sem_dono');
    const c = r.cadastro;
    if (!c) throw new ErroEquipe('nao_entrou_na_loja');
    if (!c.emailVerificado) throw new ErroEquipe('email_nao_confirmado');
    if (c.bloqueado) throw new ErroEquipe('conta_bloqueada');
    if (loja.masters.includes(c.uid) || c.uid === loja.ownerUid || c.ehStaff) {
      throw new ErroEquipe('ja_e_da_equipe');
    }
    if (loja.masters.length >= MAX_SOCIOS) throw new ErroEquipe('limite_de_socios');
    return {
      masters: [...loja.masters, c.uid],
      registro: { acao: 'adicionou', alvoUid: c.uid, porUid, origem: 'plataforma', em: agora },
    };
  }
  if (alvo.tipo !== 'uid') throw new ErroEquipe('pedido_invalido');
  const uid = alvo.uid;
  if (loja.ownerUid && uid === loja.ownerUid) throw new ErroEquipe('dono_nao_sai');
  if (!loja.masters.includes(uid)) throw new ErroEquipe('nao_e_socio');
  // Loja antiga sem `ownerUid`: o último sócio é o dono de fato. Tirá-lo
  // deixaria `masters` vazio sem `pendingOwnerEmail` (a regra do app exige
  // pelo menos 1), e a própria função recusaria pôr outro (`loja_sem_dono`).
  if (loja.masters.length === 1) throw new ErroEquipe('dono_nao_sai');
  return {
    masters: loja.masters.filter((m) => m !== uid),
    registro: { acao: 'removeu', alvoUid: uid, porUid, origem: 'plataforma', em: agora },
  };
}

/**
 * Erro do banco vira "tente de novo". No log vai só o código ou o nome do
 * erro, nunca a mensagem (que pode trazer o e-mail da consulta).
 */
async function noBanco<T>(passo: () => Promise<T>): Promise<T> {
  try {
    return await passo();
  } catch (e) {
    if (e instanceof ErroEquipe) throw e;
    const codigo = (e as { code?: unknown } | null)?.code;
    const nome = e instanceof Error ? e.name : typeof e;
    console.error('mudarAdministrador: falha do banco', typeof codigo === 'string' || typeof codigo === 'number' ? codigo : nome);
    throw new ErroEquipe('falha_temporaria');
  }
}

/**
 * `mudarAdministrador({storeId, acao: 'adicionar', email})` ou
 * `({storeId, acao: 'remover', uid})` → `{masters}`. Só superadmin; o
 * superadmin não entra em `masters`.
 */
export async function mudarAdministrador(
  repo: RepositorioEquipe,
  auth: Auth,
  dados: unknown,
  agora: Date = new Date(),
): Promise<{ masters: string[] }> {
  const uid = uidDe(auth);
  const storeId = storeIdDe(dados);
  const { acao, alvo } = lerPedido(dados);
  return noBanco(async () => {
    if (!(await repo.ehSuperadmin(uid))) throw new ErroEquipe('so_plataforma');
    const feito = await repo.mudar(storeId, alvo, (r) => decidirMudanca(acao, alvo, r, uid, agora));
    return { masters: feito.masters };
  });
}
