// O pretest (checar.mjs): Java ausente ou porta ocupada viram uma frase
// clara e erro, antes de o emulador tentar subir. Não usa o emulador.
import assert from 'node:assert/strict';
import { createServer } from 'node:net';
import { test } from 'node:test';
import {
  checar,
  portaDoFirestore,
  portaDoStorage,
  problemaDaPorta,
  problemaDoJava,
  versaoDoJava,
} from './checar.mjs';

const javaOk = () => ({ status: 0, stderr: 'openjdk version "17.0.9" 2023-10-17' });
const semJava = () => ({ error: Object.assign(new Error('spawn java ENOENT'), { code: 'ENOENT' }) });

function ocuparPorta() {
  return new Promise((resolve) => {
    const s = createServer();
    s.listen(0, '127.0.0.1', () => resolve(s));
  });
}

test('porta do Firestore sai do firebase.json; sem ela ou inválido, 8080', () => {
  assert.equal(portaDoFirestore('{"emulators":{"firestore":{"port":8181}}}'), 8181);
  assert.equal(portaDoFirestore('{"emulators":{}}'), 8080);
  assert.equal(portaDoFirestore('não é json'), 8080);
});

test('versão do Java: formato novo e antigo', () => {
  assert.equal(versaoDoJava('openjdk version "17.0.9" 2023-10-17'), 17);
  assert.equal(versaoDoJava('java version "1.8.0_202"'), 8);
  assert.equal(versaoDoJava('java version "21" 2023-09-19'), 21);
  assert.equal(versaoDoJava(''), null);
});

test('Java ausente: frase clara', () => {
  assert.match(problemaDoJava(semJava), /Java não encontrado/);
  assert.match(problemaDoJava(() => ({ status: 1, stderr: '' })), /Java não encontrado/);
});

test('Java antigo: frase clara; Java 17: sem problema', () => {
  assert.match(problemaDoJava(() => ({ status: 0, stderr: 'java version "1.8.0_202"' })), /Java 8/);
  assert.equal(problemaDoJava(javaOk), null);
});

test('porta ocupada: frase clara; livre: sem problema', async () => {
  const s = await ocuparPorta();
  const porta = s.address().port;
  try {
    assert.match(await problemaDaPorta(porta), new RegExp(`porta ${porta}.*ocupada`));
  } finally {
    await new Promise((r) => s.close(r));
  }
  assert.equal(await problemaDaPorta(porta), null);
});

test('porta do Storage sai do firebase.json; sem ela ou inválido, 9199', () => {
  assert.equal(portaDoStorage('{"emulators":{"storage":{"port":9299}}}'), 9299);
  assert.equal(portaDoStorage('{"emulators":{"firestore":{"port":8181}}}'), 9199);
  assert.equal(portaDoStorage('não é json'), 9199);
});

test('porta do Storage ocupada: a frase diz que é a do Storage', async () => {
  const s = await ocuparPorta();
  const porta = s.address().port;
  try {
    assert.match(await problemaDaPorta(porta, 'Storage'), new RegExp(`porta ${porta} \\(Storage`));
  } finally {
    await new Promise((r) => s.close(r));
  }
});

test('checar junta os três problemas: Java, porta do Firestore e do Storage', async () => {
  const f = await ocuparPorta();
  const s = await ocuparPorta();
  try {
    const problemas = await checar({
      rodar: semJava,
      textoFirebaseJson: JSON.stringify({
        emulators: { firestore: { port: f.address().port }, storage: { port: s.address().port } },
      }),
    });
    assert.equal(problemas.length, 3);
    assert.match(problemas[1], /Firestore/);
    assert.match(problemas[2], /Storage/);
  } finally {
    await new Promise((r) => f.close(r));
    await new Promise((r) => s.close(r));
  }
});
