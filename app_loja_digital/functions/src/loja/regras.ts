// Regra pura da criação de loja (L6): sem Firestore, sem Firebase. Tudo que
// decide "pode ou não pode" e "o que se grava" está aqui, com teste.
import { SLUGS_RESERVADOS } from './reservados';

/** Mesmo formato do painel da plataforma (`admin_dashboard.dart`). */
export const SLUG_FORMATO = /^[a-z][a-z0-9_]{2,30}$/;
export const NOME_MAX = 60;
/** Iguais a `PlatformBilling` em `lib/models/plan.dart`. */
export const DIAS_GRATIS = 90;
export const TAXA_DA_PLATAFORMA = 0.99;
export const PLANO_INICIAL = 'unica';

/** Código do erro devolvido ao app (vira `HttpsError`). */
export type CodigoErro =
  | 'unauthenticated'
  | 'failed-precondition'
  | 'invalid-argument'
  | 'already-exists'
  | 'permission-denied'
  | 'internal';

/** Motivo exato, para a tela (L8) decidir o que mostrar. */
export type MotivoErro =
  | 'sem_login'
  | 'email_nao_confirmado'
  | 'conta_bloqueada'
  | 'nome_vazio'
  | 'nome_longo'
  | 'slug_formato'
  | 'slug_reservado'
  | 'slug_ocupado'
  | 'ja_tem_loja'
  | 'falha_temporaria';

const ERROS: Record<MotivoErro, { codigo: CodigoErro; frase: string }> = {
  sem_login: { codigo: 'unauthenticated', frase: 'Entre na sua conta para criar a loja.' },
  email_nao_confirmado: {
    codigo: 'failed-precondition',
    frase: 'Confirme o seu e-mail antes de criar a loja. Procure o link na sua caixa de entrada.',
  },
  conta_bloqueada: {
    codigo: 'permission-denied',
    frase: 'Esta conta está bloqueada e não pode criar loja. Fale com a InfoRizz.',
  },
  nome_vazio: { codigo: 'invalid-argument', frase: 'Dê um nome para a loja.' },
  nome_longo: {
    codigo: 'invalid-argument',
    frase: `O nome da loja pode ter até ${NOME_MAX} letras.`,
  },
  slug_formato: {
    codigo: 'invalid-argument',
    frase:
      'O endereço deve começar com letra e ter de 3 a 31 caracteres: letras minúsculas, números e _ (ex.: loja_da_ju).',
  },
  slug_reservado: {
    codigo: 'invalid-argument',
    frase: 'Este endereço é reservado. Escolha outro.',
  },
  slug_ocupado: {
    codigo: 'already-exists',
    frase: 'Este endereço já é de outra loja. Escolha outro.',
  },
  ja_tem_loja: {
    codigo: 'already-exists',
    frase: 'Esta conta já criou uma loja. Para ter mais de uma, fale com a InfoRizz (plano Multilojas).',
  },
  falha_temporaria: {
    codigo: 'internal',
    frase: 'Não foi possível criar a loja agora. Tente de novo em instantes.',
  },
};

export class ErroLoja extends Error {
  readonly codigo: CodigoErro;
  constructor(readonly motivo: MotivoErro) {
    super(ERROS[motivo].frase);
    this.name = 'ErroLoja';
    this.codigo = ERROS[motivo].codigo;
  }
}

export interface PedidoValido {
  nome: string;
  slug: string;
}

/** Quem chama: o que importa do `request.auth` do callable. */
export interface Chamador {
  uid: string;
}

/** Login e e-mail confirmado (antes de qualquer leitura no banco). */
export function conferirChamador(
  auth: { uid?: unknown; token?: { email_verified?: unknown } } | null | undefined,
): Chamador {
  const uid = typeof auth?.uid === 'string' ? auth.uid : '';
  if (!uid) throw new ErroLoja('sem_login');
  if (auth?.token?.email_verified !== true) throw new ErroLoja('email_nao_confirmado');
  return { uid };
}

/**
 * Nome: espaços das pontas saem e os do meio viram um só. Slug: só as pontas
 * saem; maiúscula não é corrigida (a tela mostra o endereço como ficará).
 */
export function conferirPedido(dados: unknown): PedidoValido {
  const d = (dados ?? {}) as { nome?: unknown; slug?: unknown };
  const nome = typeof d.nome === 'string' ? d.nome.trim().replace(/\s+/g, ' ') : '';
  if (!nome) throw new ErroLoja('nome_vazio');
  if ([...nome].length > NOME_MAX) throw new ErroLoja('nome_longo');
  const slug = typeof d.slug === 'string' ? d.slug.trim() : '';
  if (!SLUG_FORMATO.test(slug)) throw new ErroLoja('slug_formato');
  if (SLUGS_RESERVADOS.has(slug)) throw new ErroLoja('slug_reservado');
  return { nome, slug };
}

/**
 * O documento `stores/{slug}` — os mesmos campos do painel e do
 * `tool/provision_store.js`, com o chamador já como dono (não há e-mail
 * pendente: quem cria já confirmou o e-mail e já é o dono).
 */
export function montarLoja(uid: string, pedido: PedidoValido, agora: Date) {
  const fimDoGratis = new Date(agora.getTime() + DIAS_GRATIS * 24 * 60 * 60 * 1000);
  return {
    name: pedido.nome,
    slug: pedido.slug,
    active: true,
    ownerUid: uid,
    masters: [uid],
    pendingOwnerEmail: '',
    plan: PLANO_INICIAL,
    subscription: {
      startedAt: agora,
      trialEndsAt: fimDoGratis,
      paidUntil: null,
      lastPaymentAt: null,
      lastPaymentMethod: '',
      paidCycles: 0,
    },
    serviceFee: { amount: TAXA_DA_PLATAFORMA, paidBy: 'store' },
    createdBy: uid,
    createdAt: agora,
  };
}

export type DocumentoLoja = ReturnType<typeof montarLoja>;
