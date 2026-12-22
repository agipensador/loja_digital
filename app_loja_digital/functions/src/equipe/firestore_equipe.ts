// Banco real (Admin SDK) da equipe pela plataforma (L44). Sem regra: só lê e
// grava, tudo numa transação.
import type { DocumentSnapshot, Firestore } from 'firebase-admin/firestore';
import type { Alvo, Cadastro, Mudanca, RepositorioEquipe, Retrato } from './equipe';

/** `masters` só com textos; `ownerUid` ausente ou torto vira ''. */
export function lerLoja(d: Record<string, unknown> | undefined): Retrato['loja'] {
  if (!d) return undefined;
  const m = d.masters;
  return {
    masters: Array.isArray(m) ? m.filter((x): x is string => typeof x === 'string' && x !== '') : [],
    ownerUid: typeof d.ownerUid === 'string' ? d.ownerUid : '',
  };
}

export class FirestoreEquipe implements RepositorioEquipe {
  constructor(private readonly db: Firestore) {}

  async ehSuperadmin(uid: string): Promise<boolean> {
    const snap = await this.db.doc(`platform/superadmins/items/${uid}`).get();
    return snap.exists;
  }

  mudar(storeId: string, alvo: Alvo, decidir: (r: Retrato) => Mudanca): Promise<Mudanca> {
    const loja = this.db.collection('stores').doc(storeId);
    return this.db.runTransaction(async (tx) => {
      const snapLoja = await tx.get(loja);
      let cadastro: Cadastro | undefined;
      if (alvo.tipo === 'email' && snapLoja.exists) {
        const achados = await tx.get(loja.collection('customers').where('email', '==', alvo.email).limit(1));
        const doc = achados.docs[0];
        if (doc) {
          const uid = doc.id;
          const staff: DocumentSnapshot = await tx.get(loja.collection('staff').doc(uid));
          const user: DocumentSnapshot = await tx.get(this.db.collection('users').doc(uid));
          cadastro = {
            uid,
            emailVerificado: doc.get('emailVerificado') === true,
            ehStaff: staff.exists,
            bloqueado: user.exists && user.get('blocked') === true,
          };
        }
      }
      const mudanca = decidir({ loja: lerLoja(snapLoja.exists ? snapLoja.data() : undefined), cadastro });
      tx.update(loja, { masters: mudanca.masters });
      tx.set(loja.collection('equipeHistorico').doc(), mudanca.registro);
      return mudanca;
    });
  }
}
