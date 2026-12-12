// Envio da oferta ao A2 (L3): a parte que é só regra, sem Firebase nem rede.
//
// O documento `a2_offers/{id}` é gravado pelo app da loja (tela "Publicar no
// A2", `lib/models/a2_offer.dart` → `toContract`). Este módulo decide o que
// vai para o A2 e lê o que ele responde. A porta do A2 é
// `relationship_repository/a2_backend/amplify/functions/offer-ingest` e o
// contrato está em `shared/offer-contract.ts` de lá.

/** Versão do contrato que a Loja envia (a única que o A2 entende hoje). */
export const VERSAO_DO_CONTRATO = 1;

/** Cabeçalho da chave da loja na porta do A2 (`offer-request.ts` de lá). */
export const CABECALHO_DA_CHAVE = 'x-store-key';

/**
 * Campos do documento que são a oferta. Mudou um deles → envia de novo.
 *
 * Fora daqui de propósito: `a2Sync` (gravado por esta função; sem isto ela
 * dispararia a si mesma em laço), `status` e `reviewNote` (vêm do A2, L10) e
 * `updatedAt` (o app grava a hora a cada salvamento, mesmo sem mudar nada).
 */
export const CAMPOS_DA_OFERTA = [
  'storeId',
  'productId',
  'title',
  'description',
  'price',
  'images',
  'category',
  'metadata',
  'contractVersion',
] as const;

export type Oferta = Record<string, unknown>;

/** Só a oferta, sem o que é do servidor ou do A2. */
export function conteudoDaOferta(doc: Oferta): Oferta {
  const conteudo: Oferta = {};
  for (const campo of CAMPOS_DA_OFERTA) {
    if (doc[campo] !== undefined) conteudo[campo] = doc[campo];
  }
  return conteudo;
}

/** A gravação mudou a oferta? (`false` = foi só `a2Sync`, status etc.) */
export function mudouAOferta(antes: Oferta | undefined, depois: Oferta | undefined): boolean {
  if (!antes || !depois) return antes !== depois;
  return !iguais(conteudoDaOferta(antes), conteudoDaOferta(depois));
}

function iguais(a: unknown, b: unknown): boolean {
  if (a === b) return true;
  if (typeof a !== 'object' || typeof b !== 'object' || a === null || b === null) {
    return false;
  }
  if (Array.isArray(a) !== Array.isArray(b)) return false;
  if (Array.isArray(a) && Array.isArray(b)) {
    return a.length === b.length && a.every((v, i) => iguais(v, b[i]));
  }
  const ra = a as Record<string, unknown>;
  const rb = b as Record<string, unknown>;
  const chaves = Object.keys(ra);
  if (chaves.length !== Object.keys(rb).length) return false;
  return chaves.every((k) => Object.prototype.hasOwnProperty.call(rb, k) && iguais(ra[k], rb[k]));
}

/**
 * Situações que um reenvio do mesmo conteúdo pode resolver (a rede voltou, a
 * chave foi colada, a loja foi reativada…). `enviada` já está no A2;
 * `recusada` só muda com conteúdo novo.
 */
const ESPERANDO_REENVIO = new Set([
  'falhou',
  'conflito',
  'nao_autorizada',
  'sem_chave',
  'sem_configuracao',
  'loja_inativa',
]);

/**
 * Esta gravação pede um envio ao A2?
 *
 * - conteúdo novo (ou oferta nova): sim;
 * - gravação que mexeu em `a2Sync`: não — foi esta função (a hora `em` muda
 *   em toda gravação dela), e reenviar seria o laço;
 * - gravação do resultado do A2 (`status`, `reviewNote`, L10): não;
 * - outra gravação sem conteúdo novo (o app regravando a oferta, o "Tentar de
 *   novo" da L10): só se a oferta nunca chegou ao A2 ou parou numa situação
 *   que um reenvio resolve.
 */
export function precisaEnviar(antes: Oferta | undefined, depois: Oferta): boolean {
  if (mudouAOferta(antes, depois)) return true;
  if (!antes || !iguais(antes.a2Sync, depois.a2Sync)) return false;
  // O resultado do A2 (L10) nunca reenvia, nem numa oferta parada: se o A2
  // gravasse o mesmo resultado a cada falha, cada gravação puxaria outro
  // envio. O "Tentar de novo" regrava só `updatedAt`.
  if (!iguais(antes.status, depois.status) || !iguais(antes.reviewNote, depois.reviewNote)) {
    return false;
  }
  const sync = depois.a2Sync as { estado?: unknown } | undefined;
  return !sync || ESPERANDO_REENVIO.has(String(sync.estado));
}

/** Loja e produto da oferta, ou `undefined` se o documento não os tem. */
export function donoDaOferta(doc: Oferta): { storeId: string; productId: string } | undefined {
  const { storeId, productId } = doc;
  if (typeof storeId !== 'string' || !storeId) return undefined;
  if (typeof productId !== 'string' || !productId) return undefined;
  return { storeId, productId };
}

/**
 * Página do produto no site único (L7): `<site>/<loja>#/produto/<id>`.
 * É o botão "abrir na loja" da vitrine do A2.
 */
export function enderecoDoProduto(site: string, storeId: string, productId: string): string {
  const base = site.trim().replace(/\/+$/, '');
  return `${base}/${encodeURIComponent(storeId)}#/produto/${encodeURIComponent(productId)}`;
}

/**
 * O corpo do `POST` ao A2.
 *
 * `storeId` no contrato é a chave da loja **no A2** ([storeKey]); quase
 * sempre é o próprio id da loja, mas quem emitiu a chave pode ter usado
 * outro (`npm run key:issue -- --store-key`). `status` e `reviewNote` nunca
 * vão: quem decide é o A2. Retirada leva o conteúdo inteiro porque o A2
 * valida o contrato inteiro (título obrigatório) também na retirada.
 */
export function corpoDoEnvio(
  doc: Oferta,
  opcoes: { storeKey: string; site: string; retirada: boolean },
): Oferta {
  const dono = donoDaOferta(doc);
  if (!dono) throw new Error('oferta sem storeId ou productId');
  const corpo: Oferta = {
    storeId: opcoes.storeKey,
    productId: dono.productId,
    title: doc.title,
    description: doc.description,
    price: doc.price,
    currency: 'BRL',
    // O A2 recusa a oferta inteira acima de 10 imagens; o app não limita.
    images: Array.isArray(doc.images) ? doc.images.slice(0, 10) : doc.images,
    category: doc.category,
    metadata: doc.metadata,
    url: enderecoDoProduto(opcoes.site, dono.storeId, dono.productId),
    withdrawn: opcoes.retirada,
    contractVersion: VERSAO_DO_CONTRATO,
  };
  const hora = paraIso(doc.updatedAt);
  if (hora) corpo.updatedAt = hora;
  // Campo vazio não vai: o A2 recusa `null` em alguns e ignora em outros.
  for (const [k, v] of Object.entries(corpo)) {
    if (v === undefined || v === null) delete corpo[k];
  }
  return corpo;
}

/** `Timestamp` do Firestore (ou Date) → ISO-8601; o resto → `undefined`. */
function paraIso(valor: unknown): string | undefined {
  if (valor instanceof Date) return valor.toISOString();
  if (typeof valor === 'object' && valor !== null) {
    const toDate = (valor as { toDate?: unknown }).toDate;
    if (typeof toDate === 'function') {
      const data = toDate.call(valor) as Date;
      return data instanceof Date && !Number.isNaN(data.getTime()) ? data.toISOString() : undefined;
    }
  }
  return undefined;
}

/**
 * Situação do envio, gravada em `a2_offers/{id}.a2Sync.estado`. A tela do
 * lojista mostra a frase de `erro` (L10).
 */
export type EstadoDoEnvio =
  | 'enviada'
  | 'recusada'
  | 'nao_autorizada'
  | 'conflito'
  | 'falhou'
  | 'sem_chave'
  | 'sem_configuracao'
  | 'loja_inativa';

export interface Leitura {
  estado: EstadoDoEnvio;
  /** Frase para o lojista. Vazia quando deu certo. */
  erro: string;
  /** `true` = não adianta tentar de novo (deu certo, ou o A2 recusou). */
  final: boolean;
}

export const FRASES: Record<Exclude<EstadoDoEnvio, 'enviada' | 'recusada'>, string> = {
  nao_autorizada:
    'O A2 não aceitou a chave desta loja (chave trocada ou loja desligada no A2). Fale com a InfoRizz.',
  conflito: 'A oferta mudou no A2 durante o envio. Tente enviar de novo.',
  falhou: 'O A2 não respondeu depois de 5 tentativas. Tente enviar de novo mais tarde.',
  sem_chave: 'Esta loja ainda não está ligada ao A2. Fale com a InfoRizz.',
  sem_configuracao: 'O envio ao A2 ainda não foi ligado na plataforma. Fale com a InfoRizz.',
  loja_inativa: 'A loja está desativada: nada é enviado ao A2 enquanto ela estiver assim.',
};

/**
 * O que a resposta do A2 quer dizer. 400 (contrato), 401/403 (chave) e 409
 * (conflito) não se repetem; rede, 429 e 5xx, sim.
 */
export function lerResposta(status: number, corpo: unknown): Leitura {
  const r = (typeof corpo === 'object' && corpo !== null ? corpo : {}) as Record<string, unknown>;
  if (status >= 200 && status < 300 && r.ok !== false) {
    return { estado: 'enviada', erro: '', final: true };
  }
  if (status === 400) {
    const erros = Array.isArray(r.errors) ? r.errors.filter((e) => typeof e === 'string') : [];
    const detalhe = erros.length > 0 ? `: ${erros.join('; ')}` : '.';
    return { estado: 'recusada', erro: `O A2 recusou a oferta${detalhe}`.slice(0, 500), final: true };
  }
  if (status === 401 || status === 403) {
    return { estado: 'nao_autorizada', erro: FRASES.nao_autorizada, final: true };
  }
  if (status === 409) return { estado: 'conflito', erro: FRASES.conflito, final: true };
  return { estado: 'falhou', erro: FRASES.falhou, final: false };
}
