import type { RepositorioLojas, ResultadoGravacao } from '../src/loja/criar_loja';
import type { Oferta } from '../src/a2/contrato';
import type { DocumentoLoja } from '../src/loja/regras';

/**
 * Banco falso em memória. As gravações passam por uma fila (uma por vez),
 * como a transação serializável do Firestore: duas chamadas simultâneas não
 * veem o mesmo estado.
 */
export class LojasFalsas implements RepositorioLojas {
  readonly lojas = new Map<string, DocumentoLoja>();
  readonly bloqueados = new Set<string>();
  falharLeitura: Error | null = null;
  falharGravacao: Error | null = null;
  chamadas = 0;
  private fila: Promise<unknown> = Promise.resolve();

  async contaBloqueada(uid: string): Promise<boolean> {
    this.chamadas++;
    await Promise.resolve();
    if (this.falharLeitura) throw this.falharLeitura;
    return this.bloqueados.has(uid);
  }

  gravarSeLivre(uid: string, slug: string, doc: DocumentoLoja): Promise<ResultadoGravacao> {
    this.chamadas++;
    const passo = this.fila.then(async (): Promise<ResultadoGravacao> => {
      await new Promise((r) => setTimeout(r, 1));
      if (this.falharGravacao) throw this.falharGravacao;
      if (this.lojas.has(slug)) return 'slug_ocupado';
      for (const loja of this.lojas.values()) {
        if (loja.createdBy === uid) return 'ja_tem_loja';
      }
      this.lojas.set(slug, doc);
      return 'criada';
    });
    this.fila = passo.catch(() => undefined);
    return passo;
  }
}

export const DONO = { uid: 'u1', token: { email_verified: true } };
export const OUTRO = { uid: 'u2', token: { email_verified: true } };

/** Como o app grava (`A2Offer.toContract`). */
export function ofertaDoApp(extra: Oferta = {}): Oferta {
  return {
    storeId: 'aal',
    productId: 'p1',
    title: 'Caneca do casal',
    description: 'Caneca de 300 ml',
    price: 49.9,
    images: ['https://firebasestorage.googleapis.com/x.jpg'],
    category: 'presentes',
    metadata: { variants: [], totalStock: 3 },
    status: 'pending',
    reviewNote: '',
    source: 'loja_digital',
    contractVersion: 1,
    updatedAt: { toDate: () => new Date('2026-12-11T10:00:00Z') },
    ...extra,
  };
}
