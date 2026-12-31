// "Receber por Pix" (L20), sem Firebase: a loja guarda em que Pix recebe e a
// InfoRizz libera. Recebe o banco por parâmetro para ser testado com um falso.
//
// O Pix mora em `stores/{id}/recebimento/pix` (lido só pelo master e pelo
// superadmin, gravado só aqui). Em `stores/{id}`, que é público, vai só
// `recebePix`. A chave nunca vai para o log nem para a frase de erro.
import { conferirPix, ErroRecebimento, PixDaLoja } from './pix';

export interface Recebimento extends PixDaLoja {
  liberado: boolean;
  /** uid do superadmin que liberou ou desligou por último; `null` depois de uma troca. */
  liberadoPor: string | null;
  liberadoEm: unknown;
  atualizadoEm: unknown;
}

/** O que se grava, na mesma transação: o Pix e o `recebePix` da loja. */
export interface Mudanca {
  /** `undefined` = o documento do Pix não muda (loja sem chave desligada). */
  recebimento?: Recebimento;
  recebePix: boolean;
}

export interface RepositorioRecebimento {
  loja(storeId: string): Promise<{ masters: string[] } | undefined>;
  ehSuperadmin(uid: string): Promise<boolean>;
  /**
   * Numa transação: lê o Pix atual, chama `decidir` e grava o que ela
   * devolver. Se `decidir` lança, nada é gravado e o erro sobe.
   */
  atualizar(storeId: string, decidir: (atual: Recebimento | undefined) => Mudanca): Promise<Mudanca>;
}

type Auth = { uid?: unknown } | null | undefined;

function uidDe(auth: Auth): string {
  const uid = typeof auth?.uid === 'string' ? auth.uid : '';
  if (!uid) throw new ErroRecebimento('sem_login');
  return uid;
}

/** Mesmo formato de `a2/conexao.ts` (lojas antigas do painel também valem). */
function storeIdDe(dados: unknown): string {
  const id = (dados as { storeId?: unknown } | null | undefined)?.storeId;
  if (typeof id !== 'string' || !/^[a-z0-9][a-z0-9_-]{1,63}$/.test(id)) {
    throw new ErroRecebimento('loja_invalida');
  }
  return id;
}

/** Erro do banco vira "tente de novo" (sem dados no log); erro da regra passa. */
async function noBanco<T>(rotulo: string, passo: () => Promise<T>): Promise<T> {
  try {
    return await passo();
  } catch (e) {
    if (e instanceof ErroRecebimento) throw e;
    console.error(`${rotulo}: falha do banco`, e instanceof Error ? e.message : e);
    throw new ErroRecebimento('falha_temporaria');
  }
}

/**
 * Trocar a chave (ou o tipo) ou o recebedor de uma loja liberada desliga a
 * liberação (Head, 13/12): a InfoRizz olha de novo antes de a loja receber
 * no Pix novo. WhatsApp e cidade mudam sem desligar.
 */
export function precisaLiberarDeNovo(atual: PixDaLoja, novo: PixDaLoja): boolean {
  return atual.tipo !== novo.tipo || atual.chave !== novo.chave || atual.recebedor !== novo.recebedor;
}

/**
 * `guardarPixDaLoja({storeId, tipo, chave, recebedor, cidade, whatsapp})` —
 * só o dono ou um sócio (masters). Devolve se a loja segue liberada.
 */
export async function guardarPixDaLoja(
  repo: RepositorioRecebimento,
  auth: Auth,
  dados: unknown,
  agora: Date = new Date(),
): Promise<{ liberado: boolean }> {
  const uid = uidDe(auth);
  const storeId = storeIdDe(dados);
  const pix = conferirPix(dados);
  return noBanco('guardarPixDaLoja', async () => {
    const loja = await repo.loja(storeId);
    if (!loja) throw new ErroRecebimento('loja_nao_existe');
    if (!loja.masters.includes(uid)) throw new ErroRecebimento('so_dono');
    const feito = await repo.atualizar(storeId, (atual) => {
      // Mesmo Pix: fica como estava (liberado, ou suspenso com quem decidiu).
      const mesmo = !!atual && !precisaLiberarDeNovo(atual, pix);
      const segue = mesmo && atual.liberado;
      const recebimento: Recebimento = {
        ...pix,
        liberado: segue,
        liberadoPor: mesmo ? atual.liberadoPor : null,
        liberadoEm: mesmo ? atual.liberadoEm : null,
        atualizadoEm: agora,
      };
      return { recebimento, recebePix: segue };
    });
    return { liberado: feito.recebePix };
  });
}

/** O Pix que a pessoa do painel olhou antes de liberar. */
function conferidoDe(dados: unknown): { tipo: string; chave: string; recebedor: string } {
  const c = (dados as { conferido?: unknown }).conferido as Record<string, unknown> | null | undefined;
  if (typeof c?.tipo !== 'string' || typeof c.chave !== 'string' || typeof c.recebedor !== 'string') {
    throw new ErroRecebimento('pedido_invalido');
  }
  return { tipo: c.tipo, chave: c.chave, recebedor: c.recebedor };
}

/**
 * `liberarRecebimento({storeId, liberar, conferido})` — só superadmin. Para
 * liberar, `conferido` ({tipo, chave, recebedor}) é o Pix que a pessoa olhou:
 * se a loja trocou no meio → `chave_mudou` (L23). Liberar sem chave guardada
 * → `sem_chave`. Desligar sem chave só garante `recebePix: false`.
 */
export async function liberarRecebimento(
  repo: RepositorioRecebimento,
  auth: Auth,
  dados: unknown,
  agora: Date = new Date(),
): Promise<{ liberado: boolean }> {
  const uid = uidDe(auth);
  const storeId = storeIdDe(dados);
  const liberar = (dados as { liberar?: unknown }).liberar;
  if (typeof liberar !== 'boolean') throw new ErroRecebimento('pedido_invalido');
  const conferido = liberar ? conferidoDe(dados) : undefined;
  return noBanco('liberarRecebimento', async () => {
    if (!(await repo.ehSuperadmin(uid))) throw new ErroRecebimento('so_plataforma');
    if (!(await repo.loja(storeId))) throw new ErroRecebimento('loja_nao_existe');
    const feito = await repo.atualizar(storeId, (atual) => {
      if (!atual) {
        if (liberar) throw new ErroRecebimento('sem_chave');
        return { recebePix: false };
      }
      if (
        conferido &&
        (conferido.tipo !== atual.tipo ||
          conferido.chave !== atual.chave ||
          conferido.recebedor !== atual.recebedor)
      ) {
        throw new ErroRecebimento('chave_mudou');
      }
      return {
        recebimento: { ...atual, liberado: liberar, liberadoPor: uid, liberadoEm: agora },
        recebePix: liberar,
      };
    });
    return { liberado: feito.recebePix };
  });
}
