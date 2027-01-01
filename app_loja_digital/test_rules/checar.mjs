// Antes de subir o emulador (npm test → pretest): confere o Java e as portas
// do Firestore e do Storage e, se faltar algo, diz o que é e sai com erro — em
// vez de o firebase-tools falhar com mensagem em inglês no meio do caminho.
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { createServer } from 'node:net';
import { pathToFileURL } from 'node:url';

function portaDoEmulador(textoFirebaseJson, emulador, padrao) {
  try {
    const porta = JSON.parse(textoFirebaseJson)?.emulators?.[emulador]?.port;
    return Number.isInteger(porta) && porta > 0 ? porta : padrao;
  } catch {
    return padrao;
  }
}

/** Porta do Firestore no `firebase.json` (8080 se não estiver lá). */
export function portaDoFirestore(textoFirebaseJson) {
  return portaDoEmulador(textoFirebaseJson, 'firestore', 8080);
}

/** Porta do Storage no `firebase.json` (9199 se não estiver lá). */
export function portaDoStorage(textoFirebaseJson) {
  return portaDoEmulador(textoFirebaseJson, 'storage', 9199);
}

/**
 * Lê a versão principal da saída de `java -version` (vai para o stderr).
 * "1.8.0_202" → 8; "17.0.9" → 17. Sem número → null.
 */
export function versaoDoJava(saida) {
  const m = /version "(\d+)(?:\.(\d+))?/.exec(saida ?? '');
  if (!m) return null;
  const principal = Number(m[1]);
  return principal === 1 && m[2] ? Number(m[2]) : principal;
}

/** Problema com o Java, ou null se está bom. `rodar` = spawnSync. */
export function problemaDoJava(rodar = spawnSync) {
  const r = rodar('java', ['-version'], { encoding: 'utf8' });
  if (r.error || r.status !== 0) {
    return 'Java não encontrado. Os emuladores do Firestore e do Storage precisam do Java 11 ou mais novo (o PC usa o 17): instale e ponha o `java` no PATH.';
  }
  const versao = versaoDoJava(`${r.stderr ?? ''}${r.stdout ?? ''}`);
  if (versao !== null && versao < 11) {
    return `Java ${versao} é antigo demais. Os emuladores do Firestore e do Storage precisam do 11 ou mais novo.`;
  }
  return null;
}

/** Problema com a porta, ou null se está livre. `nome` diz de qual emulador. */
export function problemaDaPorta(porta, nome = 'Firestore') {
  return new Promise((resolve) => {
    const servidor = createServer();
    servidor.once('error', (e) =>
      resolve(
        e.code === 'EADDRINUSE'
          ? `A porta ${porta} (${nome} do emulador) está ocupada. Feche o outro emulador ou programa que está nela e rode de novo.`
          : `Não consegui testar a porta ${porta}: ${e.message}`,
      ),
    );
    servidor.once('listening', () => servidor.close(() => resolve(null)));
    servidor.listen(porta, '127.0.0.1');
  });
}

export async function checar({ rodar = spawnSync, textoFirebaseJson } = {}) {
  const texto =
    textoFirebaseJson ?? readFileSync(new URL('../firebase.json', import.meta.url), 'utf8');
  const problemas = [];
  const java = problemaDoJava(rodar);
  if (java) problemas.push(java);
  const firestore = await problemaDaPorta(portaDoFirestore(texto), 'Firestore');
  if (firestore) problemas.push(firestore);
  const storage = await problemaDaPorta(portaDoStorage(texto), 'Storage');
  if (storage) problemas.push(storage);
  return problemas;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const problemas = await checar();
  if (problemas.length) {
    for (const p of problemas) console.error(`✗ ${p}`);
    process.exit(1);
  }
  console.log('✓ Java e portas do Firestore e do Storage ok — subindo os emuladores.');
}
