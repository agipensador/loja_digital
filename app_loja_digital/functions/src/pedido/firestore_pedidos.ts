// Banco real (Admin SDK) do `criarPedido` (L22). Sem regra: lê, chama a
// decisão pura e grava, tudo na mesma transação.
import { FieldValue, type Firestore } from 'firebase-admin/firestore';
import type { Decisao, Leitura, PixGuardado, RepositorioPedidos } from './criar_pedido';
import { AGUARDANDO_MAX, STATUS_AGUARDANDO } from './criar_pedido';

/** Documento do Pix sem chave (ou estragado) conta como "sem Pix". */
export function lerPix(d: Record<string, unknown> | undefined): PixGuardado | undefined {
  if (!d || typeof d.chave !== 'string' || !d.chave) return undefined;
  const s = (v: unknown) => (typeof v === 'string' ? v : '');
  return {
    chave: d.chave,
    recebedor: s(d.recebedor),
    cidade: s(d.cidade),
    whatsapp: s(d.whatsapp),
    liberado: d.liberado === true,
  };
}

export class FirestorePedidos implements RepositorioPedidos {
  constructor(private readonly db: Firestore) {}

  executar(
    storeId: string,
    uid: string,
    alvo: { pids: string[]; locationId: string; tentativaId: string },
    decidir: (l: Leitura) => Decisao,
  ): Promise<Decisao> {
    const loja = this.db.collection('stores').doc(storeId);
    // Transação do Admin SDK é serializável: dois clientes no último item —
    // o segundo relê o estoque já baixado e recebe `sem_estoque`.
    return this.db.runTransaction(async (tx) => {
      // ---- LEITURAS (todas antes de qualquer gravação) ----
      const tentativa = await tx.get(loja.collection('pedidoTentativas').doc(alvo.tentativaId));
      if (tentativa.exists && tentativa.get('uid') === uid) {
        const orderId = tentativa.get('orderId');
        const total = tentativa.get('total');
        if (typeof orderId === 'string' && typeof total === 'number') {
          return decidir({ ...VAZIA, jaCriado: { orderId, total } });
        }
      }
      const [lojaSnap, pixSnap, clienteSnap, contadorSnap, unidadeSnap, areasSnap, aguardandoSnap, ...produtosSnap] =
        await Promise.all([
          tx.get(loja),
          tx.get(loja.collection('recebimento').doc('pix')),
          tx.get(loja.collection('customers').doc(uid)),
          tx.get(loja.collection('counters').doc('ordercounter')),
          tx.get(loja.collection('locations').doc(alvo.locationId)),
          tx.get(loja.collection('deliveryZones')),
          tx.get(
            loja
              .collection('orders')
              .where('user', '==', uid)
              .where('status', '==', STATUS_AGUARDANDO)
              .limit(AGUARDANDO_MAX + 1),
          ),
          ...alvo.pids.map((pid) => tx.get(loja.collection('products').doc(pid))),
        ]);
      const produtos: Leitura['produtos'] = {};
      alvo.pids.forEach((pid, i) => {
        const s = produtosSnap[i];
        produtos[pid] = s.exists ? s.data() : undefined;
      });
      const decisao = decidir({
        jaCriado: undefined,
        loja: lojaSnap.exists ? lojaSnap.data() : undefined,
        pix: lerPix(pixSnap.exists ? pixSnap.data() : undefined),
        cliente: clienteSnap.exists ? (clienteSnap.data() ?? {}) : undefined,
        aguardando: aguardandoSnap.size,
        contador: contadorSnap.exists ? contadorSnap.get('current') : 0,
        produtos,
        unidade: unidadeSnap.exists ? unidadeSnap.data() : undefined,
        areas: areasSnap.docs.map((d) => ({ ...d.data(), id: d.id })),
      });

      // ---- GRAVAÇÕES (na ordem da decisão) ----
      if (decisao.tipo === 'criar') {
        for (const g of decisao.gravacoes) {
          const dados = g.campoDaHora ? { ...g.dados, [g.campoDaHora]: FieldValue.serverTimestamp() } : g.dados;
          const [colecao, id] = g.caminho.split('/');
          const ref = loja.collection(colecao).doc(id);
          if (g.modo === 'criar') tx.create(ref, dados);
          else tx.set(ref, dados, { merge: g.modo === 'mesclar' });
        }
      }
      return decisao;
    });
  }
}

const VAZIA: Leitura = {
  jaCriado: undefined,
  loja: undefined,
  pix: undefined,
  cliente: undefined,
  aguardando: 0,
  contador: 0,
  produtos: {},
  unidade: undefined,
  areas: [],
};
