// Caso de uso da história do estoque (L38): do evento do produto às
// gravações em `stockMoves` e `stockMonths`, uma vez só por evento. O banco
// entra por parâmetro para ser testado sem Firebase.
import { calcular, type Evento, type Resultado } from './historia';

/** Soma ao valor que já está no banco (vira `FieldValue.increment`). */
export class Somar {
  constructor(readonly n: number) {}
}

export interface Escrita {
  caminho: string;
  dados: Record<string, unknown>;
  /** `true` = junta com o que existe (mês); `false` = documento inteiro (movimento). */
  juntar: boolean;
}

export interface BancoDoEstoque {
  /**
   * Numa transação: se o documento [marca] já existe, não grava nada e
   * devolve `false` (evento já contado). Senão grava as [escritas] e a marca.
   */
  gravarUmaVez(marca: string, escritas: Escrita[], em: Date): Promise<boolean>;
}

/** Marca de evento já contado: só o servidor lê e grava (regra `false`). */
export const caminhoDaMarca = (storeId: string, eventoId: string) =>
  `stores/${storeId}/stockEventos/${eventoId}`;

/** As gravações de um evento: um documento por movimento e a soma do mês. */
export function escritasDoEvento(storeId: string, r: Resultado): Escrita[] {
  const escritas: Escrita[] = r.movimentos.map((m) => ({
    caminho: `stores/${storeId}/stockMoves/${m.id}`,
    juntar: false,
    dados: {
      productId: m.productId,
      ordem: m.ordem,
      nome: m.nome,
      variante: m.variante,
      locationId: m.locationId,
      antes: m.antes,
      depois: m.depois,
      delta: m.delta,
      motivo: m.motivo,
      por: m.por,
      em: m.em,
    },
  }));
  const caminhoDoMes = `stores/${storeId}/stockMonths/${r.mes}`;
  escritas.push({
    caminho: caminhoDoMes,
    juntar: true,
    dados: {
      entrou: new Somar(r.soma.entrou),
      vendeu: new Somar(r.soma.vendeu),
      perdeu: new Somar(r.soma.perdeu),
      variacaoDoValorEmCentavos: new Somar(r.variacaoDoValorEmCentavos),
    },
  });
  // Um documento por produto, e não um mapa no mês: uma loja com milhares
  // de produtos estouraria o limite de um documento (revisão da L38).
  if (r.produto) {
    escritas.push({
      caminho: `${caminhoDoMes}/produtos/${r.movimentos[0].productId}`,
      juntar: true,
      dados: {
        nome: r.produto.nome,
        entrou: new Somar(r.produto.entrou),
        vendeu: new Somar(r.produto.vendeu),
        perdeu: new Somar(r.produto.perdeu),
      },
    });
  }
  return escritas;
}

export type Registro =
  | { registrado: false; motivo: 'sem_mudanca' | 'ja_contado' }
  | { registrado: true; resultado: Resultado };

/** Chamado a cada gravação em `stores/{storeId}/products/{productId}`. */
export async function registrarMudanca(
  banco: BancoDoEstoque,
  storeId: string,
  evento: Evento,
): Promise<Registro> {
  const resultado = calcular(evento);
  if (!resultado) return { registrado: false, motivo: 'sem_mudanca' };
  const novo = await banco.gravarUmaVez(
    caminhoDaMarca(storeId, evento.eventoId),
    escritasDoEvento(storeId, resultado),
    evento.em,
  );
  return novo ? { registrado: true, resultado } : { registrado: false, motivo: 'ja_contado' };
}
