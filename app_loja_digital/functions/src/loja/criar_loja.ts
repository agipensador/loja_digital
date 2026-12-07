// Caso de uso `criarLoja` (L6), sem Firebase: recebe o repositório por
// parâmetro para ser testado com um banco falso.
import {
  conferirChamador,
  conferirPedido,
  DocumentoLoja,
  ErroLoja,
  montarLoja,
} from './regras';

/** Resultado da gravação feita numa transação só. */
export type ResultadoGravacao = 'criada' | 'slug_ocupado' | 'ja_tem_loja';

export interface RepositorioLojas {
  /** `users/{uid}.blocked == true`. Usuário sem documento não está bloqueado. */
  contaBloqueada(uid: string): Promise<boolean>;
  /**
   * Numa transação: se `stores/{slug}` existe → `slug_ocupado`; se já há loja
   * com `createdBy == uid` → `ja_tem_loja`; senão cria o documento.
   */
  gravarSeLivre(uid: string, slug: string, doc: DocumentoLoja): Promise<ResultadoGravacao>;
}

export interface LojaCriada {
  storeId: string;
  slug: string;
  nome: string;
  trialEndsAt: string;
}

export async function criarLoja(
  repo: RepositorioLojas,
  auth: Parameters<typeof conferirChamador>[0],
  dados: unknown,
  agora: Date = new Date(),
): Promise<LojaCriada> {
  const { uid } = conferirChamador(auth);
  const pedido = conferirPedido(dados);

  const doc = montarLoja(uid, pedido, agora);
  let resultado: ResultadoGravacao;
  try {
    if (await repo.contaBloqueada(uid)) throw new ErroLoja('conta_bloqueada');
    resultado = await repo.gravarSeLivre(uid, pedido.slug, doc);
  } catch (e) {
    if (e instanceof ErroLoja) throw e;
    // Erro passageiro do banco: nada foi gravado (transação), pode repetir.
    // Só o uid e o erro vão para o log (nome e slug, não).
    console.error(`criarLoja: falha do banco (uid ${uid})`, e);
    throw new ErroLoja('falha_temporaria');
  }
  if (resultado !== 'criada') throw new ErroLoja(resultado);

  return {
    storeId: pedido.slug,
    slug: pedido.slug,
    nome: pedido.nome,
    trialEndsAt: doc.subscription.trialEndsAt.toISOString(),
  };
}
