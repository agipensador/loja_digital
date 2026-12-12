// "Conectar ao A2" (L11), sem Firebase: o lojista pede, o painel-mestre
// guarda a chave, e qualquer um dos dois desconecta. Recebe o banco por
// parâmetro para ser testado com um falso.
//
// A situação mora em `stores/{id}.a2Connection {estado, em, por}`; só as
// funções gravam ali (regra). A chave mora em
// `platform_secrets/a2/stores/{id}` e nunca volta para o aparelho.

/** O mesmo formato que o A2 aceita para `storeId` (`offer-contract.ts`). */
export const STORE_KEY_FORMATO = /^[a-z0-9][a-z0-9_-]{1,63}$/;
/** Chave do A2: sem espaço, de 16 a 512 caracteres (o `key:issue` gera 43). */
export const CHAVE_FORMATO = /^\S{16,512}$/;

export type EstadoDaConexao = 'pedido' | 'conectada' | 'desconectada';

export interface ConexaoA2 {
  estado: EstadoDaConexao;
  em: Date;
  /**
   * uid do dono ou sócio que mudou, ou `plataforma` quando foi o painel:
   * `stores/{id}` é de leitura pública e o uid do superadmin não sai dali.
   */
  por: string;
}

export interface LojaParaConexao {
  active: boolean;
  masters: string[];
  conexao?: { estado?: unknown };
}

export interface RepositorioConexao {
  loja(storeId: string): Promise<LojaParaConexao | undefined>;
  ehSuperadmin(uid: string): Promise<boolean>;
  /** O nome da loja no A2 da chave já guardada; sem chave, `undefined`. */
  storeKeyGuardado(storeId: string): Promise<string | undefined>;
  gravarConexao(storeId: string, conexao: ConexaoA2): Promise<void>;
  /** Grava a chave e marca `conectada` juntos (um lote só). */
  guardarChave(
    storeId: string,
    segredo: { chave: string; storeKey: string; em: Date; por: string },
    conexao: ConexaoA2,
  ): Promise<void>;
  /**
   * Marca `desconectada` e apaga as ofertas da loja. Cada oferta apagada
   * dispara a retirada no A2 (L3), que ainda usa a chave: por isso a chave
   * fica guardada. Devolve quantas ofertas saíram.
   */
  desconectar(storeId: string, conexao: ConexaoA2): Promise<number>;
}

export type MotivoConexao =
  | 'sem_login'
  | 'loja_invalida'
  | 'loja_nao_existe'
  | 'loja_inativa'
  | 'so_dono'
  | 'so_plataforma'
  | 'chave_invalida'
  | 'store_key_invalida'
  | 'store_key_em_uso'
  | 'falha_temporaria';

type Codigo =
  | 'unauthenticated'
  | 'invalid-argument'
  | 'not-found'
  | 'failed-precondition'
  | 'permission-denied'
  | 'internal';

const ERROS: Record<MotivoConexao, { codigo: Codigo; frase: string }> = {
  sem_login: { codigo: 'unauthenticated', frase: 'Entre na sua conta.' },
  loja_invalida: { codigo: 'invalid-argument', frase: 'Loja não informada.' },
  loja_nao_existe: { codigo: 'not-found', frase: 'Loja não encontrada.' },
  loja_inativa: {
    codigo: 'failed-precondition',
    frase: 'A loja está desativada. Fale com a InfoRizz.',
  },
  so_dono: {
    codigo: 'permission-denied',
    frase: 'Só o dono ou um sócio da loja pode fazer isso.',
  },
  so_plataforma: {
    codigo: 'permission-denied',
    frase: 'Só o painel da plataforma guarda a chave do A2.',
  },
  chave_invalida: {
    codigo: 'invalid-argument',
    frase: 'Chave do A2 inválida: cole a chave inteira, sem espaços.',
  },
  store_key_invalida: {
    codigo: 'invalid-argument',
    frase: 'Nome da loja no A2 inválido: letras minúsculas, números, _ e -.',
  },
  store_key_em_uso: {
    codigo: 'failed-precondition',
    frase:
      'A loja está conectada com outro nome no A2. Desconecte antes de mudar o nome (as ofertas antigas saem pelo nome antigo).',
  },
  falha_temporaria: {
    codigo: 'internal',
    frase: 'Não foi possível agora. Tente de novo em instantes.',
  },
};

export class ErroConexao extends Error {
  readonly codigo: Codigo;
  constructor(readonly motivo: MotivoConexao) {
    super(ERROS[motivo].frase);
    this.name = 'ErroConexao';
    this.codigo = ERROS[motivo].codigo;
  }
}

type Auth = { uid?: unknown } | null | undefined;

function uidDe(auth: Auth): string {
  const uid = typeof auth?.uid === 'string' ? auth.uid : '';
  if (!uid) throw new ErroConexao('sem_login');
  return uid;
}

function storeIdDe(dados: unknown): string {
  const id = (dados as { storeId?: unknown } | null | undefined)?.storeId;
  // Mesmo formato do slug da loja (`loja/regras.ts`), mais folgado: lojas
  // antigas do painel também valem.
  if (typeof id !== 'string' || !/^[a-z0-9][a-z0-9_-]{1,63}$/.test(id)) {
    throw new ErroConexao('loja_invalida');
  }
  return id;
}

/** Quem aparece em `a2Connection.por` (público): o painel não leva uid. */
export const POR_PLATAFORMA = 'plataforma';

/** Erro do banco vira "tente de novo"; erro da regra passa como está. */
async function noBanco<T>(rotulo: string, passo: () => Promise<T>): Promise<T> {
  try {
    return await passo();
  } catch (e) {
    if (e instanceof ErroConexao) throw e;
    console.error(`${rotulo}: falha do banco`, e instanceof Error ? e.message : e);
    throw new ErroConexao('falha_temporaria');
  }
}

function estadoAtual(loja: LojaParaConexao): EstadoDaConexao | undefined {
  const e = loja.conexao?.estado;
  return e === 'pedido' || e === 'conectada' || e === 'desconectada' ? e : undefined;
}

/**
 * `pedirConexaoA2({storeId})` — dono ou sócio. Já pedida ou conectada: nada
 * muda (chamar de novo não apaga a data do pedido).
 */
export async function pedirConexao(
  repo: RepositorioConexao,
  auth: Auth,
  dados: unknown,
  agora: Date = new Date(),
): Promise<{ estado: EstadoDaConexao }> {
  const uid = uidDe(auth);
  const storeId = storeIdDe(dados);
  return noBanco('pedirConexaoA2', async () => {
    const loja = await repo.loja(storeId);
    if (!loja) throw new ErroConexao('loja_nao_existe');
    if (!loja.masters.includes(uid)) throw new ErroConexao('so_dono');
    if (!loja.active) throw new ErroConexao('loja_inativa');
    const atual = estadoAtual(loja);
    if (atual === 'pedido' || atual === 'conectada') return { estado: atual };
    await repo.gravarConexao(storeId, { estado: 'pedido', em: agora, por: uid });
    return { estado: 'pedido' };
  });
}

/**
 * `guardarChaveA2({storeId, chave, storeKey?})` — só superadmin. Grava a
 * chave e marca `conectada`. A chave nunca volta na resposta nem no log.
 * `storeKey` é o nome da loja no A2; vazio = o da chave já guardada, ou o
 * próprio `storeId`. Com a loja conectada o nome não muda: a retirada das
 * ofertas que já estão no A2 sai pelo nome com que entraram.
 */
export async function guardarChave(
  repo: RepositorioConexao,
  auth: Auth,
  dados: unknown,
  agora: Date = new Date(),
): Promise<{ estado: EstadoDaConexao; storeKey: string }> {
  const uid = uidDe(auth);
  const storeId = storeIdDe(dados);
  const d = (dados ?? {}) as { chave?: unknown; storeKey?: unknown };
  const chave = typeof d.chave === 'string' ? d.chave.trim() : '';
  if (!CHAVE_FORMATO.test(chave)) throw new ErroConexao('chave_invalida');
  const pedida = typeof d.storeKey === 'string' ? d.storeKey.trim() : '';
  if (pedida && !STORE_KEY_FORMATO.test(pedida)) throw new ErroConexao('store_key_invalida');
  return noBanco('guardarChaveA2', async () => {
    if (!(await repo.ehSuperadmin(uid))) throw new ErroConexao('so_plataforma');
    const loja = await repo.loja(storeId);
    if (!loja) throw new ErroConexao('loja_nao_existe');
    const guardado = await repo.storeKeyGuardado(storeId);
    const storeKey = pedida || guardado || storeId;
    if (estadoAtual(loja) === 'conectada' && guardado && storeKey !== guardado) {
      throw new ErroConexao('store_key_em_uso');
    }
    await repo.guardarChave(
      storeId,
      { chave, storeKey, em: agora, por: uid },
      { estado: 'conectada', em: agora, por: POR_PLATAFORMA },
    );
    return { estado: 'conectada', storeKey };
  });
}

/**
 * `desconectarA2({storeId})` — dono, sócio ou superadmin. Marca
 * `desconectada` e tira as ofertas da loja do A2.
 */
export async function desconectar(
  repo: RepositorioConexao,
  auth: Auth,
  dados: unknown,
  agora: Date = new Date(),
): Promise<{ estado: EstadoDaConexao; retiradas: number }> {
  const uid = uidDe(auth);
  const storeId = storeIdDe(dados);
  return noBanco('desconectarA2', async () => {
    const loja = await repo.loja(storeId);
    if (!loja) throw new ErroConexao('loja_nao_existe');
    const ehDaLoja = loja.masters.includes(uid);
    if (!ehDaLoja && !(await repo.ehSuperadmin(uid))) {
      throw new ErroConexao('so_dono');
    }
    const retiradas = await repo.desconectar(storeId, {
      estado: 'desconectada',
      em: agora,
      por: ehDaLoja ? uid : POR_PLATAFORMA,
    });
    return { estado: 'desconectada', retiradas };
  });
}
