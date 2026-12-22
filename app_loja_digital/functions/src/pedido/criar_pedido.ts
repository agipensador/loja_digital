// `criarPedido` (L22, ficha LOJA-pix-direto, fatia 3): o pedido nasce no
// servidor, aguardando pagamento. Sem Firebase: o banco entra por parâmetro
// (`RepositorioPedidos`) para ser testado com um falso.
//
// O site manda só o que o cliente escolheu e o total que ele viu. Aqui se lê
// preço, estoque, frete e o Pix da loja do BANCO (conta da L21), se baixa o
// estoque, numera e grava `orders/{n}` com `status: 4` e o mapa `pagamento`.
// Tudo numa transação: nada é gravado se alguma conferência recusa.
//
// A chave Pix vai para o pedido (o cliente precisa dela para pagar), nunca
// para o log nem para a frase de erro (Head, 13/12).
import { createHash } from 'node:crypto';
import { IDENTIFICADOR_MAX, montarPix } from './brcode';
import {
  AreaDoBanco,
  areaDaEntrega,
  calcularPedido,
  ItemDoPedido,
  METODOS,
  MotivoDaConta,
  ProdutoDoBanco,
  TamanhoDoBanco,
  UNIDADE_PADRAO,
  UnidadeDoBanco,
} from './conta';

/** Status gravado por índice (`Status.pendingPayment` de `order.dart`). */
export const STATUS_AGUARDANDO = 4;
/** Prazo para pagar (dono, 14/12). */
export const PRAZO_HORAS = 24;
/** No máximo 3 pedidos aguardando por cliente em cada loja (ficha, regra 6). */
export const AGUARDANDO_MAX = 3;
/** Rótulo de `orders/{id}.payment` que as telas de hoje mostram. */
export const ROTULO_PAGAMENTO = 'Pix direto para a loja';
/** Itens diferentes num pedido (o carrinho de uma loja pequena cabe folgado). */
export const LINHAS_MAX = 50;
const TEXTO_ENDERECO_MAX = 200;

export type MotivoPedido =
  | MotivoDaConta
  | 'sem_login'
  | 'loja_invalida'
  | 'pedido_invalido'
  | 'endereco_invalido'
  | 'sem_cadastro'
  | 'loja_nao_recebe'
  | 'unidade_invalida'
  | 'total_mudou'
  | 'muitos_aguardando'
  | 'falha_temporaria';

type Codigo =
  | 'unauthenticated'
  | 'invalid-argument'
  | 'failed-precondition'
  | 'resource-exhausted'
  | 'aborted'
  | 'internal';

const ERROS: Record<MotivoPedido, { codigo: Codigo; frase: string }> = {
  sem_login: { codigo: 'unauthenticated', frase: 'Entre na sua conta para fechar o pedido.' },
  loja_invalida: { codigo: 'invalid-argument', frase: 'Loja não informada.' },
  pedido_invalido: { codigo: 'invalid-argument', frase: 'Pedido incompleto. Volte ao carrinho e tente de novo.' },
  endereco_invalido: { codigo: 'invalid-argument', frase: 'Informe o endereço de entrega.' },
  sem_cadastro: { codigo: 'failed-precondition', frase: 'Entre na loja antes de fechar o pedido.' },
  loja_nao_recebe: { codigo: 'failed-precondition', frase: 'Esta loja ainda não vende pelo site.' },
  unidade_invalida: { codigo: 'failed-precondition', frase: 'Esta unidade da loja não está mais disponível.' },
  total_mudou: {
    codigo: 'aborted',
    frase: 'O valor do pedido mudou. Confira o carrinho antes de continuar.',
  },
  muitos_aguardando: {
    codigo: 'resource-exhausted',
    frase: `Você já tem ${AGUARDANDO_MAX} pedidos aguardando pagamento nesta loja. Pague ou cancele um deles antes de fazer outro.`,
  },
  pedido_vazio: { codigo: 'invalid-argument', frase: 'O carrinho está vazio.' },
  quantidade_invalida: { codigo: 'invalid-argument', frase: 'Quantidade inválida no carrinho.' },
  produto_sumiu: { codigo: 'failed-precondition', frase: 'Um produto do carrinho não está mais à venda.' },
  tamanho_sumiu: { codigo: 'failed-precondition', frase: 'Uma opção escolhida não existe mais.' },
  preco_invalido: { codigo: 'failed-precondition', frase: 'Um produto do carrinho está sem preço. Fale com a loja.' },
  sem_estoque: { codigo: 'failed-precondition', frase: 'Um produto do carrinho acabou.' },
  entrega_indisponivel: {
    codigo: 'failed-precondition',
    frase: 'Esta forma de entrega não está disponível para o endereço.',
  },
  valor_alto: { codigo: 'invalid-argument', frase: 'O valor do pedido passa do limite do site.' },
  falha_temporaria: { codigo: 'internal', frase: 'Não foi possível agora. Tente de novo em instantes.' },
};

/** Erro com a frase da tela; `extra` vai em `details` (nome do item, total novo). */
export class ErroPedido extends Error {
  readonly codigo: Codigo;
  constructor(
    readonly motivo: MotivoPedido,
    readonly extra: { item?: string; total?: number } = {},
  ) {
    super(ERROS[motivo].frase);
    this.name = 'ErroPedido';
    this.codigo = ERROS[motivo].codigo;
  }
}

// ---------------------------------------------------------------------------
// Entrada
// ---------------------------------------------------------------------------

export interface EnderecoDoPedido {
  street: string;
  number: string;
  complement: string;
  district: string;
  zipCode: string;
  city: string;
  state: string;
}

export interface PedidoConferido {
  storeId: string;
  itens: { pid: string; size: string; quantity: number }[];
  locationId: string;
  endereco: EnderecoDoPedido | null;
  metodo: string;
  zoneId: string;
  preferredDate: Date | null;
  totalEsperado: number;
  chaveDaTentativa: string;
}

type Auth = { uid?: unknown } | null | undefined;

function uidDe(auth: Auth): string {
  const uid = typeof auth?.uid === 'string' ? auth.uid : '';
  if (!uid) throw new ErroPedido('sem_login');
  return uid;
}

function idValido(v: unknown, max = 128): v is string {
  return typeof v === 'string' && v.length > 0 && v.length <= max && !v.includes('/') && v !== '.' && v !== '..';
}

function textoEndereco(v: unknown): string | null {
  if (v === undefined || v === null) return '';
  if (typeof v !== 'string') return null;
  const t = v.trim().replace(/\s+/g, ' ');
  if ([...t].length > TEXTO_ENDERECO_MAX || /\p{Cc}/u.test(t)) return null;
  return t;
}

/** Endereço no formato de `Address.toMap`; `null` se veio torto. */
function conferirEndereco(v: unknown): EnderecoDoPedido | null {
  if (!v || typeof v !== 'object' || Array.isArray(v)) return null;
  const d = v as Record<string, unknown>;
  const e: Partial<EnderecoDoPedido> = {};
  for (const k of ['street', 'number', 'complement', 'district', 'zipCode', 'city', 'state'] as const) {
    const t = textoEndereco(d[k]);
    if (t === null) return null;
    e[k] = t;
  }
  return e as EnderecoDoPedido;
}

function dataPreferida(v: unknown): Date | null | undefined {
  if (v === undefined || v === null || v === '') return null;
  if (typeof v !== 'string' && typeof v !== 'number') return undefined;
  const d = new Date(v);
  // Faixa de bom senso (e dentro do Timestamp do Firestore): dado torto do
  // cliente é recusa, não "falha do banco" ao gravar.
  const ano = d.getUTCFullYear();
  return Number.isFinite(d.getTime()) && ano >= 2000 && ano <= 2100 ? d : undefined;
}

/** Confere a forma do pedido (sem banco). Valor torto → `pedido_invalido`. */
export function conferirPedido(dados: unknown): PedidoConferido {
  const d = (dados && typeof dados === 'object' ? dados : {}) as Record<string, unknown>;

  const storeId = d.storeId;
  if (typeof storeId !== 'string' || !/^[a-z0-9][a-z0-9_-]{1,63}$/.test(storeId)) {
    throw new ErroPedido('loja_invalida');
  }

  if (!Array.isArray(d.itens)) throw new ErroPedido('pedido_invalido');
  if (d.itens.length === 0) throw new ErroPedido('pedido_vazio');
  if (d.itens.length > LINHAS_MAX) throw new ErroPedido('pedido_invalido');
  const itens: PedidoConferido['itens'] = [];
  let locationId: string | undefined;
  for (const bruto of d.itens) {
    const i = (bruto && typeof bruto === 'object' ? bruto : {}) as Record<string, unknown>;
    if (!idValido(i.pid) || typeof i.size !== 'string' || i.size.length > 100) {
      throw new ErroPedido('pedido_invalido');
    }
    const unidade = i.locationId === undefined || i.locationId === null || i.locationId === '' ? UNIDADE_PADRAO : i.locationId;
    if (!idValido(unidade)) throw new ErroPedido('pedido_invalido');
    // Um pedido por unidade (como o app sempre gravou).
    if (locationId !== undefined && locationId !== unidade) throw new ErroPedido('pedido_invalido');
    locationId = unidade;
    // A quantidade é conferida pela conta (L21): número inteiro de 1 a 99.
    itens.push({ pid: i.pid, size: i.size, quantity: i.quantity as number });
  }

  const entrega = (d.entrega && typeof d.entrega === 'object' ? d.entrega : {}) as Record<string, unknown>;
  const metodo = entrega.method;
  if (typeof metodo !== 'string' || !(METODOS as readonly string[]).includes(metodo)) {
    throw new ErroPedido('pedido_invalido');
  }
  const zoneId = entrega.zoneId === undefined || entrega.zoneId === null ? '' : entrega.zoneId;
  if (typeof zoneId !== 'string' || (zoneId !== '' && !idValido(zoneId))) throw new ErroPedido('pedido_invalido');
  const preferredDate = dataPreferida(entrega.preferredDate);
  if (preferredDate === undefined) throw new ErroPedido('pedido_invalido');

  // Retirada não precisa de endereço; as outras formas precisam de rua,
  // bairro, cidade e UF (a área e a UF da unidade dependem deles).
  let endereco: EnderecoDoPedido | null = null;
  if (d.endereco !== undefined && d.endereco !== null) {
    endereco = conferirEndereco(d.endereco);
    if (!endereco) throw new ErroPedido('endereco_invalido');
  }
  if (metodo !== 'retirada') {
    const e = endereco;
    if (!e || !e.street || !e.district || !e.city || !e.state) throw new ErroPedido('endereco_invalido');
  }

  const totalEsperado = d.totalEsperado;
  if (typeof totalEsperado !== 'number' || !Number.isFinite(totalEsperado) || totalEsperado <= 0) {
    throw new ErroPedido('pedido_invalido');
  }

  const chave = d.chaveDaTentativa;
  if (typeof chave !== 'string' || !/^[A-Za-z0-9_-]{8,100}$/.test(chave)) throw new ErroPedido('pedido_invalido');

  return {
    storeId,
    itens,
    locationId: locationId ?? UNIDADE_PADRAO,
    endereco,
    metodo,
    zoneId,
    preferredDate,
    totalEsperado,
    chaveDaTentativa: chave,
  };
}

// ---------------------------------------------------------------------------
// Banco
// ---------------------------------------------------------------------------

/** O Pix da loja como está em `stores/{id}/recebimento/pix` (L20). */
export interface PixGuardado {
  chave: string;
  recebedor: string;
  cidade: string;
  whatsapp: string;
  liberado: boolean;
}

/** Tudo o que a transação lê, antes de qualquer gravação. */
export interface Leitura {
  /** A mesma chave do mesmo cliente já criou um pedido. */
  jaCriado: { orderId: string; total: number } | undefined;
  loja: { active?: unknown; recebePix?: unknown; subscription?: unknown } | undefined;
  pix: PixGuardado | undefined;
  /** `stores/{id}/customers/{uid}` (L30); ausente = não entrou na loja. */
  cliente: { name?: unknown } | undefined;
  /** Pedidos deste cliente nesta loja com `status: 4` (lidos até AGUARDANDO_MAX + 1). */
  aguardando: number;
  /** `counters/ordercounter.current`; documento ausente = 0. */
  contador: unknown;
  produtos: Record<string, ProdutoDoBanco | undefined>;
  /** `locations/{id}`; ausente = `undefined`. */
  unidade: Omit<UnidadeDoBanco, 'id'> | undefined;
  /** `deliveryZones` da loja, com o id do documento. */
  areas: (AreaDoBanco & { id: string })[];
}

/** Uma gravação: caminho relativo à loja (`orders/7`, sempre coleção/doc). */
export interface Gravacao {
  caminho: string;
  dados: Record<string, unknown>;
  /**
   * `mesclar`: só os campos dados mudam (produto); `substituir`: documento
   * inteiro (contador); `criar`: falha se já existe — um contador atrasado
   * nunca sobrescreve um pedido que já existe.
   */
  modo: 'mesclar' | 'substituir' | 'criar';
  /** O repositório acrescenta este campo com a hora do servidor. */
  campoDaHora?: string;
}

export type Decisao =
  | { tipo: 'ja_existe'; orderId: string; total: number }
  | { tipo: 'criar'; orderId: string; total: number; gravacoes: Gravacao[] };

export interface RepositorioPedidos {
  /**
   * Numa transação: lê o que `Leitura` pede, chama `decidir` e aplica as
   * `gravacoes` na ordem. Se `decidir` lança, nada é gravado e o erro sobe.
   */
  executar(
    storeId: string,
    uid: string,
    alvo: { pids: string[]; locationId: string; tentativaId: string },
    decidir: (l: Leitura) => Decisao,
  ): Promise<Decisao>;
}

/**
 * Id do documento que guarda a tentativa: a chave combinada com o uid (ficha,
 * "troca de conta"). Outra conta com a mesma chave cai em outro documento.
 */
export function idDaTentativa(uid: string, chave: string): string {
  return createHash('sha256').update(`${uid}\n${chave}`).digest('hex');
}

/**
 * `AAL41`: o endereço da loja em maiúsculas, sem `_` nem `-`, e o número,
 * até 25 (Pix). Endereço longo é cortado, nunca o número: é ele que o
 * lojista procura no extrato.
 */
export function identificadorDoPedido(storeId: string, numero: number): string {
  const n = String(numero);
  return `${storeId.toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, Math.max(0, IDENTIFICADOR_MAX - n.length))}${n}`;
}

/** Período grátis e carência (iguais a `PlatformBilling` de `plan.dart`). */
export const DIAS_GRATIS = 90;
export const DIAS_CARENCIA = 5;

function data(v: unknown): Date | undefined {
  if (v instanceof Date) return Number.isFinite(v.getTime()) ? v : undefined;
  const toDate = (v as { toDate?: unknown } | null | undefined)?.toDate;
  return typeof toDate === 'function' ? (toDate.call(v) as Date) : undefined;
}

/**
 * Assinatura suspensa, pelas datas, como `Subscription.statusAt` do app:
 * passou da cobertura (grátis ou paga, a maior) mais a carência. O app não
 * deixa vender (`StoreAccount.canSell`), mesmo com `active` ainda `true`.
 */
export function assinaturaSuspensa(subscription: unknown, agora: Date): boolean {
  const s = (subscription && typeof subscription === 'object' ? subscription : {}) as Record<string, unknown>;
  const inicio = data(s.startedAt);
  const fimGratis = data(s.trialEndsAt) ?? (inicio ? new Date(inicio.getTime() + DIAS_GRATIS * 86400_000) : undefined);
  // Sem datas, o app conta a partir de agora: período grátis, não suspensa.
  if (!fimGratis) return false;
  const pago = data(s.paidUntil);
  const coberta = pago && pago > fimGratis ? pago : fimGratis;
  return agora.getTime() >= coberta.getTime() + DIAS_CARENCIA * 86400_000;
}

function centavos(v: number): number {
  return Math.round(v * 100);
}

/** Estoque novo dos tamanhos de um produto, no formato de `ItemSize.toMap`. */
function baixarEstoque(produto: ProdutoDoBanco, itens: ItemDoPedido[], unidade: string): Record<string, unknown>[] {
  const tamanhos = (Array.isArray(produto.sizes) ? produto.sizes : []) as TamanhoDoBanco[];
  // Só o primeiro tamanho com o nome escolhido: é o que a conta cobrou e
  // conferiu (`find`); um nome repetido por erro de cadastro não perde estoque.
  const baixado = new Set<string>();
  return tamanhos.map((t) => {
    const nome = typeof t?.name === 'string' ? t.name : '';
    const primeiro = !baixado.has(nome);
    baixado.add(nome);
    const porUnidade: Record<string, number> = {};
    if (t?.stockByLocation && typeof t.stockByLocation === 'object' && !Array.isArray(t.stockByLocation)) {
      for (const [k, v] of Object.entries(t.stockByLocation as Record<string, unknown>)) {
        porUnidade[k] = typeof v === 'number' && Number.isFinite(v) ? Math.trunc(v) : 0;
      }
    } else {
      // Formato antigo (estoque único) vira estoque da unidade padrão, como
      // `ItemSize.fromMap` faz no app.
      porUnidade[UNIDADE_PADRAO] = typeof t?.stock === 'number' && Number.isFinite(t.stock) ? Math.trunc(t.stock) : 0;
    }
    const levado = primeiro ? itens.filter((i) => i.size === nome).reduce((s, i) => s + i.quantity, 0) : 0;
    if (levado > 0) porUnidade[unidade] = Math.max(0, (porUnidade[unidade] ?? 0) - levado);
    return { name: nome, price: t?.price ?? 0, stockByLocation: porUnidade };
  });
}

/**
 * A decisão da transação, pura: confere a leitura e devolve as gravações na
 * ordem (estoque, contador, pedido, tentativa) ou lança `ErroPedido`.
 */
export function decidirPedido(p: PedidoConferido, uid: string, l: Leitura, agora: Date): Decisao {
  // A mesma tentativa devolve o mesmo pedido, mesmo que a loja tenha mudado.
  if (l.jaCriado) return { tipo: 'ja_existe', ...l.jaCriado };

  if (!l.cliente) throw new ErroPedido('sem_cadastro');
  const pix = l.pix;
  if (
    !l.loja ||
    l.loja.active !== true ||
    assinaturaSuspensa(l.loja.subscription, agora) ||
    l.loja.recebePix !== true ||
    !pix ||
    !pix.liberado ||
    !pix.chave ||
    !pix.whatsapp
  ) {
    throw new ErroPedido('loja_nao_recebe');
  }
  if (l.aguardando >= AGUARDANDO_MAX) throw new ErroPedido('muitos_aguardando');

  // Lojas sem unidade cadastrada usam a padrão como unidade virtual (app).
  if (!l.unidade && p.locationId !== UNIDADE_PADRAO) throw new ErroPedido('unidade_invalida');
  const unidade: UnidadeDoBanco = { ...(l.unidade ?? {}), id: p.locationId };

  // Entrega própria com área escolhida: só essa área vale (o cliente viu a
  // taxa dela); a conta confere se ela cobre o endereço e é desta unidade.
  const areas = p.metodo === 'entrega_propria' && p.zoneId !== '' ? l.areas.filter((a) => a.id === p.zoneId) : l.areas;
  const enderecoDaConta = { bairro: p.endereco?.district, cidade: p.endereco?.city, estado: p.endereco?.state };
  const conta = calcularPedido({
    itens: p.itens,
    produtos: l.produtos,
    unidade,
    areas,
    endereco: enderecoDaConta,
    metodo: p.metodo,
  });
  if (!conta.ok) throw new ErroPedido(conta.motivo, conta.item ? { item: conta.item } : {});

  if (centavos(conta.price) !== centavos(p.totalEsperado)) throw new ErroPedido('total_mudou', { total: conta.price });

  const atual = typeof l.contador === 'number' && Number.isInteger(l.contador) && l.contador >= 0 ? l.contador : 0;
  const numero = atual + 1;
  const orderId = String(numero);
  const identificador = identificadorDoPedido(p.storeId, numero);
  const codigo = montarPix({
    chave: pix.chave,
    recebedor: pix.recebedor,
    cidade: pix.cidade,
    valor: conta.price,
    identificador,
  });
  if (!codigo.ok) {
    // Pix guardado estragado: a loja não recebe até o dono salvar de novo.
    console.error(`criarPedido: ${p.storeId} com Pix guardado inválido (${codigo.motivo})`);
    throw new ErroPedido('loja_nao_recebe');
  }

  const gravacoes: Gravacao[] = [];
  const porProduto = new Map<string, ItemDoPedido[]>();
  for (const i of conta.itens) porProduto.set(i.pid, [...(porProduto.get(i.pid) ?? []), i]);
  // `mudanca` com id novo (um por tentativa): a história do estoque (L38)
  // conta a baixa como venda do site, e não como correção.
  const mudanca = { id: `site${idDaTentativa(uid, p.chaveDaTentativa).slice(0, 20)}`, motivo: 'venda_site' };
  for (const [pid, itens] of porProduto) {
    gravacoes.push({
      caminho: `products/${pid}`,
      dados: { sizes: baixarEstoque(l.produtos[pid]!, itens, p.locationId), mudanca },
      modo: 'mesclar',
      campoDaHora: 'updatedAt',
    });
  }
  gravacoes.push({ caminho: 'counters/ordercounter', dados: { current: numero }, modo: 'substituir' });

  // A área que a conta usou (com a escolhida, é ela mesma).
  const zoneUsada = p.metodo === 'entrega_propria' ? (areaDaEntrega(unidade, areas, enderecoDaConta)?.id ?? '') : '';
  const nome = typeof l.cliente.name === 'string' ? l.cliente.name.trim() : '';
  gravacoes.push({
    caminho: `orders/${orderId}`,
    modo: 'criar',
    campoDaHora: 'date',
    dados: {
      items: conta.itens,
      price: conta.price,
      productsPrice: conta.productsPrice,
      deliveryPrice: conta.deliveryPrice,
      serviceFee: 0,
      platformFee: 0,
      user: uid,
      address: p.endereco ?? {},
      status: STATUS_AGUARDANDO,
      payment: ROTULO_PAGAMENTO,
      locationId: p.locationId,
      shipping: {
        method: p.metodo,
        carrier: '',
        trackingCode: '',
        trackingUrl: '',
        shippedAt: null,
        scheduledDate: null,
        preferredDate: p.preferredDate,
        zoneId: zoneUsada,
      },
      cliente: { nome },
      pagamento: {
        forma: 'pix_loja',
        situacao: 'aguardando',
        valor: conta.price,
        venceEm: new Date(agora.getTime() + PRAZO_HORAS * 3600_000),
        identificador,
        copiaECola: codigo.codigo,
        recebedor: pix.recebedor,
        whatsappDaLoja: pix.whatsapp,
        chaveDaTentativa: p.chaveDaTentativa,
      },
    },
  });
  gravacoes.push({
    caminho: `pedidoTentativas/${idDaTentativa(uid, p.chaveDaTentativa)}`,
    modo: 'criar',
    campoDaHora: 'em',
    dados: { uid, orderId, total: conta.price },
  });

  return { tipo: 'criar', orderId, total: conta.price, gravacoes };
}

/** Erro do banco vira "tente de novo" (sem dados no log); erro da regra passa. */
async function noBanco<T>(passo: () => Promise<T>): Promise<T> {
  try {
    return await passo();
  } catch (e) {
    if (e instanceof ErroPedido) throw e;
    console.error('criarPedido: falha do banco', e instanceof Error ? e.message : e);
    throw new ErroPedido('falha_temporaria');
  }
}

/**
 * `criarPedido({storeId, itens[{pid, size, quantity, locationId}], endereco,
 * entrega{method, zoneId, preferredDate}, totalEsperado, chaveDaTentativa})`
 * → `{orderId, total}`.
 */
export async function criarPedido(
  repo: RepositorioPedidos,
  auth: Auth,
  dados: unknown,
  agora: Date = new Date(),
): Promise<{ orderId: string; total: number }> {
  const uid = uidDe(auth);
  const p = conferirPedido(dados);
  const pids = [...new Set(p.itens.map((i) => i.pid))];
  const d = await noBanco(() =>
    repo.executar(
      p.storeId,
      uid,
      { pids, locationId: p.locationId, tentativaId: idDaTentativa(uid, p.chaveDaTentativa) },
      (l) => decidirPedido(p, uid, l, agora),
    ),
  );
  return { orderId: d.orderId, total: d.total };
}
