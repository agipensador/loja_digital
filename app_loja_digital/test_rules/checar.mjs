// Antes de subir o emulador (npm test → pretest): confere o Java e a porta
// do Firestore e, se faltar algo, diz o que é e sai com erro — em vez de o
// firebase-tools falhar com mensagem em inglês no meio do caminho.
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { createServer } from 'node:net';
import { pathToFileURL } from 'node:url';

/** Porta do Firestore no `firebase.json` (8080 se não estiver lá). */
export function portaDoFirestore(textoFirebaseJson) {
  try {
    const porta = JSON.parse(textoFirebaseJson)?.emulators?.firestore?.port;
    return Number.isInteger(porta) && porta > 0 ? porta : 8080;
  } catch {
    return 8080;
  }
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
  const r = rodar('java', ['-version'], { encoding: 'utf8', shell: process.platform === 'win32' });
  if (r.error || r.status !== 0) {
    return 'Java não encontrado. O emulador do Firestore precisa do Java 11 ou mais novo (o PC usa o 17): instale e ponha o `java` no PATH.';
  }
  const versao = versaoDoJava(`${r.stderr ?? ''}${r.stdout ?? ''}`);
  if (versao !== null && versao < 11) {
    return `Java ${versao} é antigo demais. O emulador do Firestore precisa do 11 ou mais novo.`;
  }
  return null;
}

/** Problema com a porta, ou null se está livre. */
export function problemaDaPorta(porta) {
  return new Promise((resolve) => {
    const servidor = createServer();
    servidor.once('error', (e) =>
      resolve(
        e.code === 'EADDRINUSE'
          ? `A porta ${porta} (Firestore do emulador) está ocupada. Feche o outro emulador ou programa que está nela e rode de novo.`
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
  const porta = await problemaDaPorta(portaDoFirestore(texto));
  if (porta) problemas.push(porta);
  return problemas;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const problemas = await checar();
  if (problemas.length) {
    for (const p of problemas) console.error(`✗ ${p}`);
    process.exit(1);
  }
  console.log('✓ Java e porta do Firestore ok — subindo o emulador.');
}
