// História do estoque (L38), sem Firebase: compara o produto antes e depois
// de uma gravação e diz o que mudou em cada variante e unidade, e quanto o
// mês soma. Formatos na ficha `_hub/fichas/LOJA-armarinhos-da-ju.md`
// ("Formatos"): `stockMoves/{evento}` e `stockMonths/{aaaa-mm}`.

/** Motivos que o app grava em `mudanca.motivo`. */
export const MOTIVOS_DO_APP = [
  'entrada',
  'venda_balcao',
  'perda',
  'correcao',
  'importacao',
  'venda_site',
  'cancelamento',
] as const;

export type MotivoDoApp = (typeof MOTIVOS_DO_APP)[number];

/**
 * Motivos que só o servidor põe: produto excluído (não é perda) e produto
 * que volta da lixeira. Ficam fora das somas; só mexem no valor.
 */
export type Motivo = MotivoDoApp | 'produto_excluido' | 'produto_restaurado';

/** Unidade padrão (igual a `kDefaultLocationId` do app). */
export const UNIDADE_PADRAO = 'principal';

export interface Variante {
  nome: string;
  preco: number;
  /** locationId → quantidade. */
  estoque: Record<string, number>;
}

/** O que interessa do documento do produto (o resto é ignorado). */
export interface DocumentoDoProduto {
  name?: unknown;
  deleted?: unknown;
  sizes?: unknown;
  mudanca?: unknown;
}

export interface Movimento {
  variante: string;
  locationId: string;
  antes: number;
  depois: number;
  delta: number;
}

export interface SomaDoMes {
  entrou: number;
  vendeu: number;
  perdeu: number;
}

export interface Evento {
  productId: string;
  /** Id do evento do Firestore: o mesmo evento entregue duas vezes conta uma. */
  eventoId: string;
  /** Hora da gravação (a do evento, não a de agora). */
  em: Date;
  /** Quem gravou, vindo do evento (uid, ou o tipo quando não há uid). */
  por: string;
  antes: DocumentoDoProduto | undefined;
  depois: DocumentoDoProduto | undefined;
}

export interface RegistroDoMovimento extends Movimento {
  /** Id do documento em `stockMoves`: `<evento>-<n>`. */
  id: string;
  productId: string;
  /**
   * `<produto>|<hora ISO>|<id>`: o histórico de um produto, do mais novo
   * ao mais velho, com o índice automático de um campo só (L39).
   */
  ordem: string;
  nome: string;
  motivo: Motivo;
  por: string;
  em: Date;
}

export interface Resultado {
  /** `aaaa-mm` no fuso de São Paulo. */
  mes: string;
  motivo: Motivo;
  movimentos: RegistroDoMovimento[];
  /** Soma do mês inteiro deste evento. */
  soma: SomaDoMes;
  /**
   * Em centavos inteiros: somado no banco com `increment`, o centavo não
   * vira dízima (revisão da L38).
   */
  variacaoDoValorEmCentavos: number;
  /** Para `produtos/{pid}` do mês; `undefined` quando o evento não soma nada. */
  produto: ({ nome: string } & SomaDoMes) | undefined;
}

const numero = (v: unknown): number =>
  typeof v === 'number' && Number.isFinite(v) ? v : 0;

const inteiro = (v: unknown): number => Math.trunc(numero(v));

/**
 * `sizes` como o app grava (`ItemSize.toMap`). Formato antigo (`stock`
 * único) vale como estoque da unidade padrão, igual ao `ItemSize.fromMap`.
 * Lista ausente, mapa ou item torto: o que não é variante é ignorado.
 */
export function lerVariantes(sizes: unknown): Variante[] {
  if (!Array.isArray(sizes)) return [];
  const variantes: Variante[] = [];
  for (const s of sizes) {
    if (!s || typeof s !== 'object') continue;
    const m = s as Record<string, unknown>;
    const estoque: Record<string, number> = {};
    if (m.stockByLocation && typeof m.stockByLocation === 'object') {
      for (const [unidade, q] of Object.entries(m.stockByLocation as Record<string, unknown>)) {
        estoque[unidade] = inteiro(q);
      }
    } else {
      estoque[UNIDADE_PADRAO] = inteiro(m.stock);
    }
    variantes.push({ nome: typeof m.name === 'string' ? m.name : '', preco: numero(m.price), estoque });
  }
  return variantes;
}

const excluido = (doc: DocumentoDoProduto | undefined) => !doc || doc.deleted === true;

/** Estoque que conta: produto apagado ou na lixeira não tem nenhum. */
export function estoqueQueConta(doc: DocumentoDoProduto | undefined): Variante[] {
  return excluido(doc) ? [] : lerVariantes(doc!.sizes);
}

/**
 * Junta as variantes de antes e de depois. Primeiro pelo nome; as que
 * sobram, pela posição na lista (variante renomeada: mesma posição, nome
 * novo, e não vira uma saída e uma entrada). O resto fica sozinho.
 */
export function parear(
  antes: Variante[],
  depois: Variante[],
): Array<{ antes?: Variante; depois?: Variante }> {
  const usadasAntes = new Set<number>();
  const par = new Map<number, number>(); // depois → antes
  depois.forEach((d, i) => {
    const j = antes.findIndex((a, k) => !usadasAntes.has(k) && a.nome === d.nome);
    if (j >= 0) {
      usadasAntes.add(j);
      par.set(i, j);
    }
  });
  // Pela posição só quando o número de variantes é o mesmo: se uma saiu e
  // outra foi renomeada na mesma gravação, a posição já não diz quem é quem
  // (revisão da L38), e vale saída de uma e entrada da outra.
  depois.forEach((_, i) => {
    if (antes.length !== depois.length) return;
    if (par.has(i) || usadasAntes.has(i)) return;
    usadasAntes.add(i);
    par.set(i, i);
  });
  const pares: Array<{ antes?: Variante; depois?: Variante }> = depois.map((d, i) =>
    par.has(i) ? { antes: antes[par.get(i)!], depois: d } : { depois: d },
  );
  antes.forEach((a, k) => {
    if (!usadasAntes.has(k)) pares.push({ antes: a });
  });
  return pares;
}

/** Cada variante e unidade cujo número mudou, em ordem fixa. */
export function movimentos(antes: Variante[], depois: Variante[]): Movimento[] {
  const lista: Movimento[] = [];
  for (const p of parear(antes, depois)) {
    const ea = p.antes?.estoque ?? {};
    const ed = p.depois?.estoque ?? {};
    const unidades = [...new Set([...Object.keys(ea), ...Object.keys(ed)])].sort();
    for (const u of unidades) {
      const a = ea[u] ?? 0;
      const d = ed[u] ?? 0;
      if (a === d) continue;
      lista.push({ variante: (p.depois ?? p.antes)!.nome, locationId: u, antes: a, depois: d, delta: d - a });
    }
  }
  return lista;
}

/** Preço × quantidade de todas as variantes e unidades, em centavos. */
export function valorEmCentavos(variantes: Variante[]): number {
  let total = 0;
  for (const v of variantes) {
    for (const q of Object.values(v.estoque)) total += Math.round(v.preco * 100) * q;
  }
  return total;
}

function lerMudanca(doc: DocumentoDoProduto | undefined): { id: string; motivo: MotivoDoApp } | undefined {
  const m = doc?.mudanca;
  if (!m || typeof m !== 'object') return undefined;
  const { id, motivo } = m as Record<string, unknown>;
  if (typeof id !== 'string' || !id) return undefined;
  if (!(MOTIVOS_DO_APP as readonly unknown[]).includes(motivo)) return undefined;
  return { id, motivo: motivo as MotivoDoApp };
}

/**
 * Motivo da gravação. Excluir e restaurar vêm do `deleted` (ou do documento
 * apagado). Produto novo sem `mudanca` é entrada. No resto vale a `mudanca`
 * que veio junto; sem ela, com motivo desconhecido ou com o mesmo `id` da
 * gravação anterior (quem gravou não disse o que fez), é correção.
 */
export function motivoDoEvento(
  antes: DocumentoDoProduto | undefined,
  depois: DocumentoDoProduto | undefined,
): Motivo {
  if (antes && !excluido(antes) && excluido(depois)) return 'produto_excluido';
  if (antes && excluido(antes) && !excluido(depois)) return 'produto_restaurado';
  const nova = lerMudanca(depois);
  if (!antes) return nova?.motivo ?? 'entrada';
  if (!nova) return 'correcao';
  if (lerMudanca(antes)?.id === nova.id) return 'correcao';
  return nova.motivo;
}

/**
 * Quanto um movimento soma no mês. Entrada conta o que entrou; venda
 * (balcão ou site) e perda contam o que saiu. As três têm sinal: o
 * "Desfazer" do painel (L39) grava o mesmo motivo com a diferença ao
 * contrário, e a soma do mês volta ao que era. Importação só conta o que
 * entrou (planilha que baixa o número é acerto, não saída). Cancelamento
 * desconta da venda. Correção, exclusão e restauração não somam (só mexem
 * no valor).
 */
export function somar(motivo: Motivo, delta: number): SomaDoMes {
  const soma = { entrou: 0, vendeu: 0, perdeu: 0 };
  switch (motivo) {
    case 'entrada':
      soma.entrou = delta;
      break;
    case 'importacao':
      soma.entrou = Math.max(delta, 0);
      break;
    case 'venda_balcao':
    case 'venda_site':
      soma.vendeu = -delta;
      break;
    case 'cancelamento':
      soma.vendeu = -Math.max(delta, 0);
      break;
    case 'perda':
      soma.perdeu = -delta;
      break;
    default:
      break;
  }
  return soma;
}

const FUSO_DE_SAO_PAULO = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'America/Sao_Paulo',
  year: 'numeric',
  month: '2-digit',
});

/** `aaaa-mm` do instante [em] no fuso de São Paulo. */
export function mesDeSaoPaulo(em: Date): string {
  const partes = FUSO_DE_SAO_PAULO.formatToParts(em);
  const ano = partes.find((p) => p.type === 'year')!.value;
  const mes = partes.find((p) => p.type === 'month')!.value;
  return `${ano}-${mes}`;
}

const nomeDoProduto = (doc: DocumentoDoProduto | undefined) =>
  typeof doc?.name === 'string' ? doc.name : '';

/**
 * O que gravar para um evento do produto; `undefined` quando nem estoque nem
 * valor mudaram (descrição, foto, `updatedAt`...).
 */
export function calcular(evento: Evento): Resultado | undefined {
  const antes = estoqueQueConta(evento.antes);
  const depois = estoqueQueConta(evento.depois);
  const lista = movimentos(antes, depois);
  const variacaoDoValorEmCentavos = valorEmCentavos(depois) - valorEmCentavos(antes);
  if (lista.length === 0 && variacaoDoValorEmCentavos === 0) return undefined;

  const motivo = motivoDoEvento(evento.antes, evento.depois);
  const nome = nomeDoProduto(evento.depois) || nomeDoProduto(evento.antes);
  const soma = { entrou: 0, vendeu: 0, perdeu: 0 };
  const registros = lista.map((m, n) => {
    const s = somar(motivo, m.delta);
    soma.entrou += s.entrou;
    soma.vendeu += s.vendeu;
    soma.perdeu += s.perdeu;
    const id = `${evento.eventoId}-${n}`;
    return {
      ...m,
      id,
      productId: evento.productId,
      ordem: `${evento.productId}|${evento.em.toISOString()}|${id}`,
      nome,
      motivo,
      por: evento.por,
      em: evento.em,
    };
  });
  const somou = soma.entrou !== 0 || soma.vendeu !== 0 || soma.perdeu !== 0;
  return {
    mes: mesDeSaoPaulo(evento.em),
    motivo,
    movimentos: registros,
    soma,
    variacaoDoValorEmCentavos,
    produto: somou ? { nome, ...soma } : undefined,
  };
}
