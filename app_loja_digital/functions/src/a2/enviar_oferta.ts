// Caso de uso do envio ao A2 (L3), sem Firebase: as portas entram por
// parâmetro para ser testado com banco e rede falsos.
import {
  corpoDoEnvio,
  donoDaOferta,
  FRASES,
  lerResposta,
  mudouAOferta,
  precisaEnviar,
  type EstadoDoEnvio,
  type Oferta,
} from './contrato';

/** Situação gravada em `a2_offers/{id}.a2Sync` (a hora, `em`, quem põe é o banco). */
export interface SituacaoDoEnvio {
  estado: EstadoDoEnvio;
  erro: string;
  tentativas: number;
}

export interface ChaveDaLoja {
  /** A chave em claro. Nunca vai para log nem para o documento da oferta. */
  chave: string;
  /** Como o A2 conhece a loja (campo `storeId` do contrato). */
  storeKey: string;
}

export interface RespostaHttp {
  status: number;
  corpo: unknown;
}

export interface PortasDoEnvio {
  lerOferta(id: string): Promise<Oferta | undefined>;
  /** `stores/{id}.active == true`. */
  lojaAtiva(storeId: string): Promise<boolean>;
  /** `platform_secrets/a2/stores/{storeId}`; `undefined` se a loja não tem chave. */
  lerChave(storeId: string): Promise<ChaveDaLoja | undefined>;
  /** Id de outro documento de `a2_offers` do mesmo produto da mesma loja, se houver. */
  outraOfertaDoProduto(storeId: string, productId: string, excetoId: string): Promise<string | undefined>;
  /** Grava a situação; oferta apagada no meio do caminho não é erro. */
  gravarSituacao(id: string, situacao: SituacaoDoEnvio): Promise<void>;
  /** `POST` JSON com a chave no cabeçalho. Falha de rede lança. */
  enviar(url: string, chave: string, corpo: Oferta): Promise<RespostaHttp>;
  esperar(ms: number): Promise<void>;
}

export interface ConfiguracaoDoEnvio {
  /** `offerIngestUrl` do A2 (impressa pelo `npm run key:issue`). Vazia = desligado. */
  urlDoA2: string;
  /** Site único, para o endereço do produto (`https://lojas.inforizz.com`). */
  site: string;
}

export const MAXIMO_DE_TENTATIVAS = 5;
/** Espera antes da 2ª, 3ª, 4ª e 5ª tentativa: crescente. */
export const ESPERAS_MS = [2_000, 4_000, 8_000, 16_000];
/**
 * Quantas vezes reenviar se a oferta mudar enquanto o envio anterior estava
 * no ar. Cada mudança também dispara a sua própria execução; isto só evita
 * que a execução mais lenta deixe o A2 com o conteúdo velho.
 */
const RODADAS = 3;

export type ResultadoDoEnvio =
  | { acao: 'ignorada'; motivo: string }
  | { acao: 'enviada' | 'retirada'; situacao: SituacaoDoEnvio };

/**
 * Chamado a cada gravação em `a2_offers/{id}` ([antes]/[depois] são os
 * dados do documento; `undefined` = não existia / foi apagado).
 */
export async function aoGravarOferta(
  portas: PortasDoEnvio,
  config: ConfiguracaoDoEnvio,
  id: string,
  antes: Oferta | undefined,
  depois: Oferta | undefined,
): Promise<ResultadoDoEnvio> {
  if (!depois) return retirar(portas, config, id, antes, 0);
  // A gravação foi só da situação (esta função) ou do resultado do A2.
  if (!precisaEnviar(antes, depois)) return { acao: 'ignorada', motivo: 'sem_mudanca' };
  return publicar(portas, config, id, depois, 0);
}

/**
 * Voltas de publicar ↔ retirar numa execução (o lojista tirando e pondo o
 * mesmo produto enquanto o A2 falha). Cada volta pode levar ~80 s; com o
 * limite, a execução cabe nos 300 s e a mudança seguinte tem o seu próprio
 * gatilho.
 */
const MAXIMO_DE_VOLTAS = 1;

async function publicar(
  portas: PortasDoEnvio,
  config: ConfiguracaoDoEnvio,
  id: string,
  doc: Oferta | undefined,
  volta: number,
): Promise<ResultadoDoEnvio> {
  const dono = donoDaOferta(doc ?? (await portas.lerOferta(id)) ?? {});
  if (!dono) return { acao: 'ignorada', motivo: 'sem_dono' };

  const parar = async (estado: Exclude<EstadoDoEnvio, 'enviada' | 'recusada'>) => {
    const situacao = { estado, erro: FRASES[estado], tentativas: 0 };
    await portas.gravarSituacao(id, situacao);
    return { acao: 'enviada' as const, situacao };
  };
  if (!config.urlDoA2.trim()) return parar('sem_configuracao');
  if (!(await portas.lojaAtiva(dono.storeId))) return parar('loja_inativa');
  const chave = await portas.lerChave(dono.storeId);
  if (!chave) return parar('sem_chave');

  let situacao: SituacaoDoEnvio | undefined;
  for (let rodada = 0; rodada < RODADAS; rodada++) {
    // Sempre o documento de agora, não o do evento: se outra gravação veio
    // depois, é ela que tem de chegar ao A2.
    const atual = await portas.lerOferta(id);
    if (!atual) return { acao: 'ignorada', motivo: 'apagada' };
    const corpo = corpoDoEnvio(atual, { storeKey: chave.storeKey, site: config.site, retirada: false });
    situacao = await enviarComTentativas(portas, config.urlDoA2, chave.chave, corpo);
    if (!situacao) break;
    const agora = await portas.lerOferta(id);
    // Apagada enquanto o envio estava no ar: a retirada da outra execução
    // pode ter chegado antes deste envio (até um 5xx pode ter sido gravado
    // do lado do A2). Retira de novo, por último.
    if (!agora) {
      if (volta >= MAXIMO_DE_VOLTAS) return { acao: 'ignorada', motivo: 'apagada' };
      return retirar(portas, config, id, atual, volta + 1);
    }
    if (situacao.estado !== 'enviada' || !mudouAOferta(atual, agora)) break;
  }
  if (!situacao) return { acao: 'ignorada', motivo: 'sem_envio' };
  await portas.gravarSituacao(id, situacao);
  return { acao: 'enviada', situacao };
}

/**
 * Oferta apagada: o A2 tira o produto da vitrine. Vai mesmo com a loja
 * desativada (é o que a tira do A2 — ficha, regra 3) e não grava situação,
 * porque o documento não existe mais.
 */
async function retirar(
  portas: PortasDoEnvio,
  config: ConfiguracaoDoEnvio,
  id: string,
  antes: Oferta | undefined,
  volta: number,
): Promise<ResultadoDoEnvio> {
  const dono = antes ? donoDaOferta(antes) : undefined;
  if (!antes || !dono) return { acao: 'ignorada', motivo: 'sem_dono' };
  if (!config.urlDoA2.trim()) return { acao: 'ignorada', motivo: 'sem_configuracao' };
  // Tirou e pôs de novo: o documento novo é outro, mas o produto no A2 é o
  // mesmo (`offer#<loja>#<produto>`). A retirada atrasada não pode vencer.
  const outra = () => portas.outraOfertaDoProduto(dono.storeId, dono.productId, id);
  if (await outra()) return { acao: 'ignorada', motivo: 'publicada_de_novo' };
  const chave = await portas.lerChave(dono.storeId);
  if (!chave) return { acao: 'ignorada', motivo: 'sem_chave' };
  const corpo = corpoDoEnvio(antes, { storeKey: chave.storeKey, site: config.site, retirada: true });
  // Confere de novo antes de cada tentativa: entre uma espera e outra o
  // lojista pode ter publicado o produto outra vez.
  let enviadas = 0;
  const situacao = await enviarComTentativas(portas, config.urlDoA2, chave.chave, corpo, async (n) => {
    if (await outra()) return false;
    enviadas = n;
    return true;
  });
  // Publicou de novo enquanto a retirada estava no ar. Se alguma tentativa
  // já saiu (até um 5xx ou um tempo esgotado pode ter sido gravado no A2),
  // a publicação pode ter chegado antes dela: manda a oferta nova por último.
  const nova = enviadas > 0 ? await outra() : undefined;
  if (nova && volta < MAXIMO_DE_VOLTAS) return publicar(portas, config, nova, undefined, volta + 1);
  if (!situacao) return { acao: 'ignorada', motivo: 'publicada_de_novo' };
  return { acao: 'retirada', situacao };
}

async function enviarComTentativas(
  portas: PortasDoEnvio,
  url: string,
  chave: string,
  corpo: Oferta,
  /** Antes da tentativa [n]; `false` = desistir (devolve `undefined`). */
  aindaVale: (n: number) => Promise<boolean> = async () => true,
): Promise<SituacaoDoEnvio | undefined> {
  let ultima: SituacaoDoEnvio = { estado: 'falhou', erro: FRASES.falhou, tentativas: 0 };
  for (let tentativa = 1; tentativa <= MAXIMO_DE_TENTATIVAS; tentativa++) {
    if (!(await aindaVale(tentativa))) return undefined;
    try {
      const resposta = await portas.enviar(url, chave, corpo);
      const leitura = lerResposta(resposta.status, resposta.corpo);
      // A frase vai para o documento que a equipe lê: nunca com a chave,
      // mesmo que o A2 a repita na resposta.
      const erro = leitura.erro.split(chave).join('***');
      ultima = { estado: leitura.estado, erro, tentativas: tentativa };
      if (leitura.final) return ultima;
    } catch {
      // Rede: sem resposta nenhuma. Tenta de novo.
      ultima = { estado: 'falhou', erro: FRASES.falhou, tentativas: tentativa };
    }
    if (tentativa < MAXIMO_DE_TENTATIVAS) await portas.esperar(ESPERAS_MS[tentativa - 1]);
  }
  return ultima;
}
