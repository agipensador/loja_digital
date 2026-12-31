// Cloud Functions da plataforma InfoRizz Lojas.
// Deploy só pelo dono (ver docs/ARQUITETURA_SAAS.md, "Servidor").
import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { defineString } from 'firebase-functions/params';
import { onDocumentWritten, onDocumentWrittenWithAuthContext } from 'firebase-functions/v2/firestore';
import { onCall } from 'firebase-functions/v2/https';
import { setGlobalOptions } from 'firebase-functions/v2';
import { desconectar, ErroConexao, guardarChave, pedirConexao } from './a2/conexao';
import { aoGravarOferta } from './a2/enviar_oferta';
import { FirestoreConexao } from './a2/firestore_conexao';
import { PortasFirebase } from './a2/firestore_envio';
import { ErroEquipe, mudarAdministrador as mudarAdministradorCaso } from './equipe/equipe';
import { FirestoreEquipe } from './equipe/firestore_equipe';
import { paraHttpsError } from './erros_http';
import { FirestoreEstoque } from './estoque/firestore_estoque';
import { registrarMudanca } from './estoque/registrar';
import { criarLoja as criarLojaCaso } from './loja/criar_loja';
import { FirestoreLojas } from './loja/firestore_lojas';
import { ErroLoja } from './loja/regras';
import { criarPedido as criarPedidoCaso, ErroPedido } from './pedido/criar_pedido';
import { FirestorePedidos } from './pedido/firestore_pedidos';
import { FirestoreRecebimento } from './recebimento/firestore_recebimento';
import { ErroRecebimento } from './recebimento/pix';
import {
  guardarPixDaLoja as guardarPix,
  liberarRecebimento as liberarRecebimentoCaso,
} from './recebimento/recebimento';

initializeApp();

// Teto de gasto: no máximo 3 cópias de cada função ao mesmo tempo (o padrão
// do Firebase é 100). Sobra para uma loja pequena; um robô ou um laço não
// multiplica a conta. Subir o teto é decisão do dono.
setGlobalOptions({ maxInstances: 3 });

const REGIAO = 'southamerica-east1';

/** `criarLoja({nome, slug})` → `{storeId, slug, nome, trialEndsAt}`. */
export const criarLoja = onCall({ region: REGIAO }, async (req) => {
  try {
    return await criarLojaCaso(new FirestoreLojas(getFirestore()), req.auth, req.data);
  } catch (e) {
    if (!(e instanceof ErroLoja)) console.error('criarLoja: erro inesperado', e);
    // ErroLoja já é a resposta certa; o resto vira "tente de novo".
    throw paraHttpsError(e);
  }
});

// Conectar ao A2 (L11): o lojista pede, o painel-mestre guarda a chave e
// qualquer um dos dois desconecta. A chave nunca volta ao aparelho nem ao log.
function conexao<T>(nome: string, caso: (repo: FirestoreConexao, auth: { uid?: unknown } | undefined, dados: unknown) => Promise<T>) {
  return onCall({ region: REGIAO }, async (req) => {
    try {
      return await caso(new FirestoreConexao(getFirestore()), req.auth, req.data);
    } catch (e) {
      if (!(e instanceof ErroConexao)) console.error(`${nome}: erro inesperado`, e instanceof Error ? e.message : e);
      throw paraHttpsError(e);
    }
  });
}

/** `pedirConexaoA2({storeId})` → `{estado}` (dono ou sócio). */
export const pedirConexaoA2 = conexao('pedirConexaoA2', pedirConexao);
/** `guardarChaveA2({storeId, chave, storeKey?})` → `{estado, storeKey}` (só superadmin). */
export const guardarChaveA2 = conexao('guardarChaveA2', guardarChave);
/** `desconectarA2({storeId})` → `{estado, retiradas}` (dono, sócio ou superadmin). */
export const desconectarA2 = conexao('desconectarA2', desconectar);

// Receber por Pix (L20): o dono ou sócio guarda o Pix da loja; o painel-mestre
// libera. A chave fica em `stores/{id}/recebimento/pix`, nunca no log.
function recebimento<T>(
  nome: string,
  caso: (repo: FirestoreRecebimento, auth: { uid?: unknown } | undefined, dados: unknown) => Promise<T>,
) {
  return onCall({ region: REGIAO }, async (req) => {
    try {
      return await caso(new FirestoreRecebimento(getFirestore()), req.auth, req.data);
    } catch (e) {
      if (!(e instanceof ErroRecebimento)) console.error(`${nome}: erro inesperado`, e instanceof Error ? e.message : e);
      throw paraHttpsError(e);
    }
  });
}

/** `guardarPixDaLoja({storeId, tipo, chave, recebedor, cidade, whatsapp})` → `{liberado}` (dono ou sócio). */
export const guardarPixDaLoja = recebimento('guardarPixDaLoja', guardarPix);
/** `liberarRecebimento({storeId, liberar, conferido})` → `{liberado}` (só superadmin). */
export const liberarRecebimento = recebimento('liberarRecebimento', liberarRecebimentoCaso);

/**
 * `criarPedido({storeId, itens, endereco, entrega, totalEsperado,
 * chaveDaTentativa})` → `{orderId, total}` (L22). O pedido nasce aguardando
 * pagamento, com preço, estoque e frete do banco; a chave Pix vai só no pedido.
 */
export const criarPedido = onCall({ region: REGIAO }, async (req) => {
  try {
    return await criarPedidoCaso(new FirestorePedidos(getFirestore()), req.auth, req.data);
  } catch (e) {
    if (!(e instanceof ErroPedido)) console.error('criarPedido: erro inesperado', e instanceof Error ? e.message : e);
    throw paraHttpsError(e);
  }
});

// Envio ao A2 (L3). A URL vem do `npm run key:issue` do A2 (ela não é
// segredo: quem protege a porta é a chave de cada loja). Vazia = desligado,
// e a oferta fica com a situação "sem_configuracao". Ver docs/A2_INTEGRACAO.md.
const URL_DO_A2 = defineString('A2_OFFER_INGEST_URL', {
  default: '',
  description: 'offerIngestUrl do A2 (Function URL da offer-ingest)',
});
const SITE_DAS_LOJAS = defineString('LOJAS_SITE_URL', {
  default: 'https://lojas.inforizz.com',
  description: 'Site único, para o endereço do produto que vai ao A2',
});

/**
 * Cada gravação em `a2_offers/{id}` → envia (ou retira) a oferta no A2 e grava
 * `a2Sync`. A gravação do próprio `a2Sync` dispara de novo e é ignorada
 * (`precisaEnviar`). Até 5 tentativas com espera de 2 s a 16 s; sem
 * repetição automática do Firebase (`retry: false`) para não passar de 5.
 *
 * A região tem de ser a do banco: se o Firestore do projeto não estiver em
 * `southamerica-east1`, o deploy recusa e diz qual usar.
 */
export const enviarOfertaAoA2 = onDocumentWritten(
  { document: 'a2_offers/{offerId}', region: REGIAO, timeoutSeconds: 300, retry: false },
  async (evento) => {
    const antes = evento.data?.before.exists ? evento.data.before.data() : undefined;
    const depois = evento.data?.after.exists ? evento.data.after.data() : undefined;
    const id = evento.params.offerId;
    try {
      const r = await aoGravarOferta(
        new PortasFirebase(getFirestore()),
        { urlDoA2: URL_DO_A2.value(), site: SITE_DAS_LOJAS.value() },
        id,
        antes,
        depois,
      );
      // Nunca a chave nem o corpo: só o que aconteceu.
      if (r.acao === 'ignorada') {
        if (r.motivo !== 'sem_mudanca') console.log(`a2: ${id} ignorada (${r.motivo})`);
      } else {
        const linha = `a2: ${id} ${r.acao} → ${r.situacao.estado} (${r.situacao.tentativas} tentativa(s))`;
        // Retirada que não chegou: o produto fica na vitrine do A2 e o
        // documento já não existe para mostrar a situação. Vira erro no log
        // (alerta do Cloud Logging) para alguém reenviar.
        if (r.acao === 'retirada' && r.situacao.estado !== 'enviada') console.error(linha);
        else console.log(linha);
      }
    } catch (e) {
      console.error(`a2: ${id} erro inesperado`, e instanceof Error ? e.message : e);
    }
  },
);

/**
 * História do estoque (L38). Cada gravação em um produto vira um documento
 * por variante e unidade que mudou (`stockMoves`) e a soma do mês de São
 * Paulo (`stockMonths`). Mudança só de preço muda o valor, sem movimento.
 *
 * `retry: true`: se o banco falhar, o Firebase entrega o mesmo evento de
 * novo, e a marca `stockEventos/{id do evento}` (na mesma transação) faz
 * ele contar uma vez só. Nunca grava no produto, então não dispara a si mesma.
 */
export const registrarEstoque = onDocumentWrittenWithAuthContext(
  { document: 'stores/{storeId}/products/{productId}', region: REGIAO, retry: true },
  async (evento) => {
    const { storeId, productId } = evento.params;
    const r = await registrarMudanca(new FirestoreEstoque(getFirestore()), storeId, {
      productId,
      eventoId: evento.id,
      em: new Date(evento.time),
      por: evento.authId || evento.authType || 'desconhecido',
      antes: evento.data?.before.exists ? evento.data.before.data() : undefined,
      depois: evento.data?.after.exists ? evento.data.after.data() : undefined,
    });
    if (r.registrado) {
      const { motivo, movimentos, mes } = r.resultado;
      console.log(`estoque: ${storeId}/${productId} ${motivo}, ${movimentos.length} movimento(s) em ${mes}`);
    } else if (r.motivo === 'ja_contado') {
      console.log(`estoque: ${storeId}/${productId} evento ${evento.id} já contado`);
    }
  },
);

// Equipe pela plataforma (L44): o superadmin põe e tira Administrador (sócio)
// de qualquer loja, com registro em `stores/{id}/equipeHistorico`. O e-mail
// nunca vai ao log.
/** `mudarAdministrador({storeId, acao: 'adicionar', email} | {storeId, acao: 'remover', uid})` → `{masters}` (só superadmin). */
export const mudarAdministrador = onCall({ region: REGIAO }, async (req) => {
  try {
    return await mudarAdministradorCaso(new FirestoreEquipe(getFirestore()), req.auth, req.data);
  } catch (e) {
    if (!(e instanceof ErroEquipe)) {
      console.error('mudarAdministrador: erro inesperado', e instanceof Error ? e.name : typeof e);
    }
    throw paraHttpsError(e);
  }
});
