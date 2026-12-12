#!/usr/bin/env node
// Renomeia uma loja: copia `stores/<origem>` (e tudo dentro) para
// `stores/<destino>` e deixa a antiga desativada com `movedTo`. O id da loja é
// o endereço no site único (`lojas.inforizz.com/<slug>`, L7), então renomear
// é copiar. Tarefa L13 (loja_gi → aal, "Always About Love").
//
// Sem `--gravar` só mostra o que faria (nada é gravado).
//
//   node tool/renomear_loja.js loja_gi aal --nome "Always About Love"
//   node tool/renomear_loja.js loja_gi aal --nome "Always About Love" --gravar
//
// Como grava (para nunca estragar a loja nova):
//   1. fecha a antiga (`active: false`, `renomeando: <destino>`) e refaz as
//      checagens: ninguém compra nela enquanto copia;
//   2. cria a nova ainda fechada e copia só o que ainda não existe lá;
//   3. abre a nova e marca a antiga com `movedTo`.
// Se cair no meio, rodar de novo continua de onde parou sem tocar no que já
// foi copiado. Depois de terminado, rodar de novo não grava nada ("já
// renomeada"): a loja nova já vende e pode ter mudado.
//
// Banco real: chave da conta de serviço (NUNCA commitar), como no
// provision_store.js:
//   export GOOGLE_APPLICATION_CREDENTIALS=~/chaves/loja-digital-admin.json
// Emulador: FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 (não pede chave).
//
// O que fica de fora de propósito (o relatório diz):
// - Fotos no Storage: o endereço gravado nos produtos continua valendo; nada
//   é movido nem apagado.
// - Conexão com o A2: não vai junto (o nome da loja no A2 é outro). Com
//   oferta no A2 o script para: desconecte antes, e peça de novo pela nova.
// - Os alvos web da loja antiga no firebase.json (saem com a L9).
'use strict';

const fs = require('fs');
const path = require('path');

/** Mesmo formato do slug da `criarLoja` (`functions/src/loja/regras.ts`). */
const SLUG_FORMATO = /^[a-z][a-z0-9_]{2,30}$/;

/** Pedido que ainda não acabou (`lib/models/order.dart`, enum Status). */
const PEDIDO_FECHADO = new Set([0 /* canceled */, 3 /* delivered */]);

const POR_LOTE = 400;

/** Lê a lista de reservados do servidor, para não haver duas listas. */
function slugsReservados() {
  const arquivo = path.join(__dirname, '..', 'functions', 'src', 'loja', 'reservados.ts');
  const texto = fs.readFileSync(arquivo, 'utf8');
  const corpo = texto.slice(texto.indexOf('new Set(['), texto.indexOf(']);'));
  return new Set([...corpo.matchAll(/'([a-z0-9_]+)'/g)].map((m) => m[1]));
}

class ErroRenomear extends Error {}

function lerArgs(argv) {
  const livres = [];
  const opcoes = { gravar: false, nome: '' };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--gravar') opcoes.gravar = true;
    else if (a === '--nome') opcoes.nome = (argv[++i] ?? '').trim();
    else livres.push(a);
  }
  const [origem, destino] = livres;
  if (!origem || !destino) {
    throw new ErroRenomear('Uso: renomear_loja.js <origem> <destino> [--nome "Nome"] [--gravar]');
  }
  return { origem, destino, ...opcoes };
}

/** Todos os documentos dentro de um documento, em qualquer profundidade. */
async function documentosDentro(ref) {
  const porColecao = new Map();
  const visitar = async (docRef, prefixo) => {
    for (const col of await docRef.listCollections()) {
      const nome = prefixo ? `${prefixo}/${col.id}` : col.id;
      const docs = await col.listDocuments();
      const lista = porColecao.get(nome) ?? [];
      for (const d of docs) {
        lista.push(d);
        await visitar(d, `${nome}/*`);
      }
      porColecao.set(nome, lista);
    }
  };
  await visitar(ref, '');
  return porColecao;
}

async function pedidosAbertos(db, origem) {
  const snap = await db.collection('stores').doc(origem).collection('orders').get();
  return snap.docs.filter((d) => {
    const s = d.get('status');
    return !PEDIDO_FECHADO.has(typeof s === 'number' ? s : 1);
  }).length;
}

/** O que impede de seguir, lido do banco agora. */
async function travasDe(db, origem, destino) {
  const travas = [];
  const abertos = await pedidosAbertos(db, origem);
  if (abertos > 0) travas.push(`${abertos} pedido(s) em aberto na ${origem}: termine ou cancele antes.`);
  const ofertas = await db.collection('a2_offers').where('storeId', '==', origem).get();
  if (!ofertas.empty) {
    travas.push(`${ofertas.size} oferta(s) no A2 com o nome ${origem}: desconecte do A2 antes (elas saem de lá) e peça a conexão de novo pela ${destino}.`);
  }
  const encerramento = await db.doc(`platform/closureRequests/requests/${origem}`).get();
  if (encerramento.exists && encerramento.get('status') === 'pending') {
    travas.push(`Há um pedido de encerramento aberto para ${origem} (resolva no painel-mestre).`);
  }
  return travas;
}

/**
 * Lê tudo e decide. Não grava. Devolve o plano e as travas (motivos para
 * não seguir).
 */
async function planejar(db, { origem, destino, nome }) {
  if (!SLUG_FORMATO.test(destino)) {
    throw new ErroRenomear(`"${destino}": endereço fora do formato (a-z, 0-9 e _, de 3 a 31, começando por letra).`);
  }
  if (slugsReservados().has(destino)) {
    throw new ErroRenomear(`"${destino}" é um endereço reservado da plataforma.`);
  }
  if (origem === destino) throw new ErroRenomear('Origem e destino iguais.');

  const refOrigem = db.collection('stores').doc(origem);
  const refDestino = db.collection('stores').doc(destino);
  const [snapOrigem, snapDestino] = await Promise.all([refOrigem.get(), refDestino.get()]);
  if (!snapOrigem.exists) throw new ErroRenomear(`stores/${origem} não existe.`);
  const loja = snapOrigem.data();

  if (loja.movedTo && loja.movedTo !== destino) {
    throw new ErroRenomear(`${origem} já foi renomeada para ${loja.movedTo}.`);
  }
  // Terminada: a nova já vende. Nada a fazer, nunca copiar por cima.
  const concluida = loja.movedTo === destino;
  // Destino que já existe só vale se veio desta origem.
  if (snapDestino.exists && snapDestino.get('movedFrom') !== origem) {
    throw new ErroRenomear(`stores/${destino} já existe e não veio de ${origem}.`);
  }
  // Começada e não terminada (caiu no meio): continua sem regravar o que existe.
  const retomada = !concluida && loja.renomeando === destino;
  if (!concluida && !retomada && loja.renomeando) {
    throw new ErroRenomear(`${origem} está no meio de outra renomeação (para ${loja.renomeando}).`);
  }

  const dentro = concluida ? new Map() : await documentosDentro(refOrigem);
  const travas = concluida ? [] : await travasDe(db, origem, destino);
  const avisos = [];
  const usuarios = concluida ? [] : (await db.collection('users').where('storeId', '==', origem).get()).docs;
  if (!concluida && (await db.doc(`platform_secrets/a2/stores/${origem}`).get()).exists) {
    avisos.push('A chave do A2 da loja antiga não vai junto: conectar a nova pelo "Chave do A2…".');
  }
  let fotosAntigas = 0;
  for (const d of dentro.get('products') ?? []) {
    const imgs = (await d.get()).get('images');
    if (Array.isArray(imgs) && imgs.some((u) => String(u).includes(`stores%2F${origem}%2F`) || String(u).includes(`stores/${origem}/`))) {
      fotosAntigas++;
    }
  }
  if (fotosAntigas > 0) {
    avisos.push(`${fotosAntigas} produto(s) com foto no caminho da ${origem} no Storage: o endereço continua valendo, nada é movido.`);
  }

  return {
    origem,
    destino,
    nome: nome || loja.name || destino,
    loja,
    concluida,
    retomada,
    dentro,
    usuarios: usuarios.length,
    travas,
    avisos,
  };
}

function relatorio(plano) {
  const linhas = [];
  const { origem, destino } = plano;
  if (plano.concluida) {
    return `stores/${origem} já foi renomeada para stores/${destino}. Nada a fazer (a ${destino} já vende; copiar de novo estragaria o que mudou lá).`;
  }
  linhas.push(`stores/${origem} → stores/${destino} ("${plano.nome}")${plano.retomada ? ' — continuando a cópia que parou no meio (o que já está na nova não é regravado)' : ''}`);
  linhas.push(`  dono (ownerUid): ${plano.loja.ownerUid || '—'} · sócios (masters): ${(plano.loja.masters ?? []).length} · plano: ${plano.loja.plan ?? '—'}`);
  const fim = plano.loja.subscription?.trialEndsAt;
  if (fim && typeof fim.toDate === 'function') linhas.push(`  fim do grátis: ${fim.toDate().toISOString().slice(0, 10)} (mantido)`);
  const nomes = [...plano.dentro.keys()].sort();
  if (nomes.length === 0) linhas.push('  subcoleções: nenhuma');
  for (const n of nomes) linhas.push(`  ${n}: ${plano.dentro.get(n).length}`);
  linhas.push(`  users com storeId=${origem}: ${plano.usuarios} (passam para ${destino})`);
  for (const a of plano.avisos) linhas.push(`  aviso: ${a}`);
  for (const t of plano.travas) linhas.push(`  PARA: ${t}`);
  return linhas.join('\n');
}

/** Troca o campo `storeId` de cima do documento, se for o da origem. */
function trocarId(dados, origem, destino) {
  if (dados && dados.storeId === origem) return { ...dados, storeId: destino };
  return dados;
}

/** Lotes de até POR_LOTE gravações. */
function lotes(db) {
  let lote = db.batch();
  let n = 0;
  return {
    async pôr(fn) {
      fn(lote);
      if (++n >= POR_LOTE) {
        await lote.commit();
        lote = db.batch();
        n = 0;
      }
    },
    async fim() {
      if (n > 0) await lote.commit();
      lote = db.batch();
      n = 0;
    },
  };
}

async function gravar(db, plano, agora) {
  if (plano.concluida) return { copiados: 0, pulados: 0, usuarios: 0 };
  if (plano.travas.length > 0) throw new ErroRenomear('Há travas: nada foi gravado.');
  const { origem, destino } = plano;
  const refOrigem = db.collection('stores').doc(origem);
  const refDestino = db.collection('stores').doc(destino);

  // 1) Fecha a antiga antes de copiar e confere de novo: o que entrou entre a
  // leitura e o fechamento aparece aqui. Se travar, a antiga volta como estava.
  const ativaAntes = plano.retomada ? plano.loja.ativaAntesDeRenomear !== false : plano.loja.active !== false;
  if (!plano.retomada) {
    await refOrigem.update({ active: false, renomeando: destino, ativaAntesDeRenomear: ativaAntes });
    const travas = await travasDe(db, origem, destino);
    if (travas.length > 0) {
      await refOrigem.update({ active: ativaAntes, renomeando: null, ativaAntesDeRenomear: null });
      throw new ErroRenomear(`Apareceu durante o fechamento, nada foi copiado: ${travas.join(' ')}`);
    }
  }

  // Lê de novo depois de fechar: o que a equipe mudou enquanto o plano lia
  // (a regra só fecha para o cliente) entra na cópia.
  const loja = (await refOrigem.get()).data();
  const dentro = await documentosDentro(refOrigem);

  // 2) A nova nasce fechada; só abre no fim, com tudo copiado.
  const snapDestino = await refDestino.get();
  if (!snapDestino.exists) {
    const { movedTo, closedAt, a2Connection, renomeando, ativaAntesDeRenomear, ...resto } = loja;
    void movedTo, void closedAt, void a2Connection, void renomeando, void ativaAntesDeRenomear;
    await refDestino.create({
      ...resto,
      active: false,
      name: plano.nome,
      slug: destino,
      movedFrom: origem,
      movedAt: agora,
    });
  }

  // Copia só o que ainda não existe na nova (retomada não regrava nada).
  const l = lotes(db);
  let copiados = 0;
  let pulados = 0;
  const prefixo = refOrigem.path + '/';
  for (const docs of dentro.values()) {
    for (const d of docs) {
      const snap = await d.get();
      if (!snap.exists) continue; // só "pasta" de subcoleção
      const alvo = db.doc(refDestino.path + '/' + d.path.slice(prefixo.length));
      if ((await alvo.get()).exists) {
        pulados++;
        continue;
      }
      await l.pôr((b) => b.set(alvo, trocarId(snap.data(), origem, destino)));
      copiados++;
    }
  }
  await l.fim();

  // 3) Quem é cliente ou equipe passa para a nova (lido agora, não no plano).
  const usuarios = await db.collection('users').where('storeId', '==', origem).get();
  for (const u of usuarios.docs) await l.pôr((b) => b.update(u.ref, { storeId: destino }));
  await l.fim();

  // 4) Abre a nova e marca a antiga como movida (juntos).
  const fim = db.batch();
  fim.update(refDestino, { active: ativaAntes });
  fim.update(refOrigem, {
    active: false,
    movedTo: destino,
    closedAt: agora,
    renomeando: null,
    ativaAntesDeRenomear: null,
  });
  await fim.commit();
  return { copiados, pulados, usuarios: usuarios.size };
}

async function main() {
  const args = lerArgs(process.argv.slice(2));
  const emulador = Boolean(process.env.FIRESTORE_EMULATOR_HOST);
  if (!emulador && !process.env.GOOGLE_APPLICATION_CREDENTIALS) {
    throw new ErroRenomear('Defina GOOGLE_APPLICATION_CREDENTIALS com a chave da conta de serviço (ou FIRESTORE_EMULATOR_HOST para o emulador).');
  }
  const admin = require('firebase-admin');
  const projectId = process.env.FIREBASE_PROJECT || 'loja-digital-ju0714';
  admin.initializeApp({ projectId });
  const db = admin.firestore();
  console.log(`Projeto: ${projectId}${emulador ? ' (EMULADOR)' : ' (BANCO REAL)'}`);

  const plano = await planejar(db, args);
  console.log(relatorio(plano));
  if (plano.concluida) return;
  if (!args.gravar) {
    console.log('\nNada gravado. Para copiar: repita com --gravar.');
    return;
  }
  const r = await gravar(db, plano, admin.firestore.Timestamp.now());
  console.log(`\nPronto: stores/${args.destino} aberta (${r.copiados} copiado(s)${r.pulados ? `, ${r.pulados} já estavam lá` : ''}, ${r.usuarios} usuário(s) passados); stores/${args.origem} desativada com movedTo.`);
}

if (require.main === module) {
  main().catch((e) => {
    console.error(e instanceof ErroRenomear ? e.message : e);
    process.exit(1);
  });
}

module.exports = { planejar, gravar, relatorio, lerArgs, slugsReservados, ErroRenomear };
