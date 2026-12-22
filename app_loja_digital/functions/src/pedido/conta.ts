// A conta do pedido (L21, ficha LOJA-pix-direto, fatia 2): função pura, sem
// Firestore. Recebe o que o cliente escolheu e os documentos do banco, e
// devolve o pedido com preço, imagem e frete do BANCO — nunca do aparelho.
// A `criarPedido` (L22) lê os documentos e chama esta função.
//
// Espelha o app: `cart_manager.dart` (soma), `delivery_option.dart` (frete),
// `item_size.dart` (estoque por unidade), `delivery_zone.dart` (área cobre o
// bairro ou a cidade) e `roundMoney` de `order.dart`. A conta é feita em
// centavos inteiros para não acumular erro de vírgula.

/** Chaves gravadas em `OrderShipping.method` (iguais a `DeliveryMethods`). */
export const METODOS = ['entrega_propria', 'retirada', 'uber', 'correios'] as const;
export type MetodoEntrega = (typeof METODOS)[number];

/** Unidade padrão (igual a `kDefaultLocationId` de `item_size.dart`). */
export const UNIDADE_PADRAO = 'principal';
/** Teto de unidades de um mesmo item num pedido. */
export const QUANTIDADE_MAX = 99;
/** Pedido de 1 milhão ou mais é erro de cadastro, não venda. */
export const VALOR_MAX_CENTAVOS = 100_000_000;

/** O que o cliente escolheu: só identificadores e quantidade. */
export interface ItemEscolhido {
  pid: string;
  size: string;
  quantity: number;
}

/** `sizes[]` de `products/{pid}` como está no banco. */
export interface TamanhoDoBanco {
  name?: unknown;
  price?: unknown;
  stockByLocation?: unknown;
  /** Formato antigo: estoque único, vale para a unidade padrão. */
  stock?: unknown;
}

/** `products/{pid}` como está no banco. */
export interface ProdutoDoBanco {
  name?: unknown;
  images?: unknown;
  thumbs?: unknown;
  sizes?: unknown;
  deleted?: unknown;
}

/** `locations/{id}` (a unidade que atende), com o id do documento. */
export interface UnidadeDoBanco {
  id: string;
  /** UF da unidade; vazia (formato antigo) não restringe a entrega própria. */
  state?: unknown;
  offersPickup?: unknown;
  offersShipping?: unknown;
  offersOwnDelivery?: unknown;
  offersUber?: unknown;
  shippingFee?: unknown;
  uberFee?: unknown;
}

/** `deliveryZones/{id}` como está no banco. */
export interface AreaDoBanco {
  locationId?: unknown;
  fee?: unknown;
  districts?: unknown;
  active?: unknown;
}

export interface EntradaDaConta {
  itens: ItemEscolhido[];
  /** Produtos lidos do banco, por pid. Pid ausente = produto sumiu. */
  produtos: Record<string, ProdutoDoBanco | undefined>;
  unidade: UnidadeDoBanco;
  /** Áreas de entrega própria da loja (as de outra unidade são ignoradas). */
  areas: AreaDoBanco[];
  /** Endereço de entrega: bairro e cidade escolhem a área; a UF tem de ser a da unidade. */
  endereco: { bairro?: string; cidade?: string; estado?: string };
  metodo: string;
}

/** Item como vai para o pedido (os campos de `orders/{id}.items` que o app lê). */
export interface ItemDoPedido {
  pid: string;
  size: string;
  quantity: number;
  locationId: string;
  name: string;
  price: number;
  image: string;
}

export type MotivoDaConta =
  | 'pedido_vazio'
  | 'quantidade_invalida'
  | 'produto_sumiu'
  | 'tamanho_sumiu'
  | 'preco_invalido'
  | 'sem_estoque'
  | 'entrega_indisponivel'
  | 'valor_alto';

export type ResultadoDaConta =
  | {
      ok: true;
      itens: ItemDoPedido[];
      productsPrice: number;
      deliveryPrice: number;
      serviceFee: 0;
      platformFee: 0;
      price: number;
    }
  | { ok: false; motivo: MotivoDaConta; item?: string };

function texto(v: unknown): string {
  return typeof v === 'string' ? v : '';
}

function bool(v: unknown, padrao: boolean): boolean {
  return typeof v === 'boolean' ? v : padrao;
}

/** Valor em reais do banco → centavos; `null` se não for número finito. */
function centavos(v: unknown): number | null {
  if (typeof v !== 'number' || !Number.isFinite(v)) return null;
  return Math.round(v * 100);
}

function reais(c: number): number {
  return c / 100;
}

/** Igual a `DeliveryZone.normalizeDistrict`: sem acento, minúsculas, sem borda. */
export function normalizarLugar(v: string): string {
  return v.normalize('NFD').replace(/[̀-ͯ]/g, '').trim().toLowerCase();
}

function estoqueNaUnidade(t: TamanhoDoBanco, unidade: string): number {
  const porUnidade = t.stockByLocation;
  if (porUnidade && typeof porUnidade === 'object' && !Array.isArray(porUnidade)) {
    const q = (porUnidade as Record<string, unknown>)[unidade];
    return typeof q === 'number' && Number.isFinite(q) ? Math.trunc(q) : 0;
  }
  // Formato antigo: o estoque único é da unidade padrão.
  if (unidade !== UNIDADE_PADRAO) return 0;
  return typeof t.stock === 'number' && Number.isFinite(t.stock) ? Math.trunc(t.stock) : 0;
}

/** Igual a `Product.coverThumb`: miniatura da 1ª imagem, senão a imagem. */
function capa(p: ProdutoDoBanco): string {
  const imagens = Array.isArray(p.images) ? p.images : [];
  const miniaturas = Array.isArray(p.thumbs) ? p.thumbs : [];
  if (imagens.length === 0) return '';
  const m = texto(miniaturas[0]);
  return m !== '' ? m : texto(imagens[0]);
}

function quantidadeValida(q: unknown): q is number {
  return typeof q === 'number' && Number.isInteger(q) && q >= 1 && q <= QUANTIDADE_MAX;
}

/**
 * A área de entrega própria que atende o endereço: ativa, da unidade, no
 * mesmo estado e cobrindo o bairro ou a cidade. A primeira que cobre vale.
 */
export function areaDaEntrega<A extends AreaDoBanco>(
  unidade: UnidadeDoBanco,
  areas: A[],
  endereco: EntradaDaConta['endereco'],
): A | undefined {
  // Igual a `DeliveryZonesManager.zoneFor`: área nunca cai em outro estado.
  const ufDaUnidade = texto(unidade.state).trim().toUpperCase();
  if (ufDaUnidade !== '' && ufDaUnidade !== (endereco.estado ?? '').trim().toUpperCase()) return undefined;
  const bairro = normalizarLugar(endereco.bairro ?? '');
  const cidade = normalizarLugar(endereco.cidade ?? '');
  return areas.find((a) => {
    if (!bool(a.active, true)) return false;
    const daUnidade = typeof a.locationId === 'string' ? a.locationId : UNIDADE_PADRAO;
    if (daUnidade !== unidade.id) return false;
    const lugares = Array.isArray(a.districts) ? a.districts.map((d) => normalizarLugar(texto(d))) : [];
    return (bairro !== '' && lugares.includes(bairro)) || (cidade !== '' && lugares.includes(cidade));
  });
}

/** Frete em centavos do método escolhido, ou `null` se a unidade não oferece. */
function frete(e: EntradaDaConta): number | null {
  const u = e.unidade;
  switch (e.metodo) {
    case 'retirada':
      return bool(u.offersPickup, true) ? 0 : null;
    case 'correios':
      return bool(u.offersShipping, true) ? centavos(u.shippingFee ?? 0) : null;
    case 'uber':
      return bool(u.offersUber, false) ? centavos(u.uberFee ?? 0) : null;
    case 'entrega_propria': {
      if (!bool(u.offersOwnDelivery, false)) return null;
      const area = areaDaEntrega(u, e.areas, e.endereco);
      return area ? centavos(area.fee ?? 0) : null;
    }
    default:
      return null;
  }
}

/**
 * Faz a conta do pedido com os dados do banco. Sem taxa de serviço no Pix
 * direto (Head, 13/12): `serviceFee` e `platformFee` são 0. Item repetido
 * (mesmo produto e tamanho) é somado numa linha só.
 */
export function calcularPedido(e: EntradaDaConta): ResultadoDaConta {
  if (!Array.isArray(e.itens) || e.itens.length === 0) return { ok: false, motivo: 'pedido_vazio' };

  // Junta as linhas repetidas, na ordem em que apareceram.
  const juntos = new Map<string, ItemEscolhido>();
  for (const i of e.itens) {
    if (!quantidadeValida(i?.quantity)) return { ok: false, motivo: 'quantidade_invalida' };
    const chave = JSON.stringify([texto(i.pid), texto(i.size)]);
    const ja = juntos.get(chave);
    if (ja) ja.quantity += i.quantity;
    else juntos.set(chave, { pid: texto(i.pid), size: texto(i.size), quantity: i.quantity });
  }

  const itens: ItemDoPedido[] = [];
  let produtosCentavos = 0;
  for (const i of juntos.values()) {
    if (i.quantity > QUANTIDADE_MAX) return { ok: false, motivo: 'quantidade_invalida' };
    const p = i.pid === '' || !Object.hasOwn(e.produtos, i.pid) ? undefined : e.produtos[i.pid];
    if (!p || p.deleted === true) return { ok: false, motivo: 'produto_sumiu' };
    const nome = texto(p.name);
    const tamanhos = Array.isArray(p.sizes) ? (p.sizes as TamanhoDoBanco[]) : [];
    const t = tamanhos.find((s) => s && texto(s.name) === i.size);
    if (!t) return { ok: false, motivo: 'tamanho_sumiu', item: nome };
    const preco = centavos(t.price);
    if (preco === null || preco <= 0) return { ok: false, motivo: 'preco_invalido', item: nome };
    if (estoqueNaUnidade(t, e.unidade.id) < i.quantity) return { ok: false, motivo: 'sem_estoque', item: nome };
    produtosCentavos += preco * i.quantity;
    itens.push({
      pid: i.pid,
      size: i.size,
      quantity: i.quantity,
      locationId: e.unidade.id,
      name: nome,
      price: reais(preco),
      image: capa(p),
    });
  }

  const freteCentavos = frete(e);
  if (freteCentavos === null || freteCentavos < 0) return { ok: false, motivo: 'entrega_indisponivel' };

  const total = produtosCentavos + freteCentavos;
  if (total >= VALOR_MAX_CENTAVOS) return { ok: false, motivo: 'valor_alto' };

  return {
    ok: true,
    itens,
    productsPrice: reais(produtosCentavos),
    deliveryPrice: reais(freteCentavos),
    serviceFee: 0,
    platformFee: 0,
    price: reais(total),
  };
}
