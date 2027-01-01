// Regras do Storage da Loja (L51): só entra foto (`image/*`), de até 5 MB, e
// só por quem tem a permissão da pasta. Rodar com `npm test` nesta pasta (sobe
// os emuladores do Firestore e do Storage: as regras do Storage leem a loja e o
// funcionário no Firestore).
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import { doc, setDoc } from 'firebase/firestore';
import { deleteObject, getBytes, ref, uploadBytes } from 'firebase/storage';

let env;

before(async () => {
  // Host e porta vêm de FIRESTORE_EMULATOR_HOST e FIREBASE_STORAGE_EMULATOR_HOST,
  // que o emulators:exec põe.
  env = await initializeTestEnvironment({
    projectId: 'demo-loja',
    firestore: {
      rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
    },
    storage: {
      rules: readFileSync(new URL('../storage.rules', import.meta.url), 'utf8'),
    },
  });
});

after(async () => env?.cleanup());

const MB = 1024 * 1024;
const JPEG = { contentType: 'image/jpeg' };
const foto = (bytes = 300 * 1024) => new Uint8Array(bytes);

beforeEach(async () => {
  await env.clearFirestore();
  await env.clearStorage();
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    const pôr = (caminho, dados) => setDoc(doc(db, caminho), dados);
    await pôr('stores/lojaA', { name: 'Loja A', active: true, ownerUid: 'donaA', masters: ['donaA', 'socioA'] });
    await pôr('stores/lojaB', { name: 'Loja B', active: true, ownerUid: 'donaB', masters: ['donaB'] });
    const staff = (uid, dados) => pôr(`stores/lojaA/staff/${uid}`, dados);
    await staff('fCria', { perms: { productsCreate: true }, locationIds: [] });
    await staff('fEdita', { perms: { productsEdit: true }, locationIds: [] });
    await staff('fHome', { perms: { home: true }, locationIds: [] });
    await staff('fCentro', { perms: { locations: true }, locationIds: ['centro'] });
    await staff('fTodas', { perms: { locations: true }, locationIds: [] });
    await staff('fPedidos', { perms: { orders: true }, locationIds: [] });
    await staff('fDesligado', { perms: { productsEdit: false, home: false, locations: false } });
    // Funcionário antigo, sem `perms` nem `locationIds`.
    await staff('fVazio', {});

    // Arquivos que já existem, para apagar e ler.
    const st = c.storage();
    const subir = (caminho, meta = JPEG) => uploadBytes(ref(st, caminho), foto(10), meta);
    await subir('stores/lojaA/products/p1/1.jpg');
    await subir('stores/lojaA/products/p1/thumbs/1.jpg');
    await subir('stores/lojaA/home/s1/1.jpg');
    await subir('stores/lojaA/locations/centro/1.jpg');
    await subir('stores/lojaA/locations/norte/1.jpg');
    // Arquivo que não é foto (de antes da regra): quem pode, apaga.
    await subir('stores/lojaA/products/p1/velho.txt', { contentType: 'text/plain' });
    await subir('stores/lojaA/outra/1.jpg');
    // Caminho antigo, de antes do multi-tenant.
    await subir('products/antigo.jpg');
  });
});

const storage = (uid) =>
  uid ? env.authenticatedContext(uid).storage() : env.unauthenticatedContext().storage();

const gravar = (uid, caminho, bytes = foto(), meta = JPEG) =>
  uploadBytes(ref(storage(uid), caminho), bytes, meta);

const apagar = (uid, caminho) => deleteObject(ref(storage(uid), caminho));

const ler = (uid, caminho) => getBytes(ref(storage(uid), caminho));

// ---------------------------------------------------------------------------
describe('tipo e tamanho da foto', () => {
  const caminho = 'stores/lojaA/products/p1/2.jpg';

  test('JPEG de 0,3 MB entra (controle: a regra não nega tudo)', async () => {
    await assertSucceeds(gravar('donaA', caminho));
  });

  test('PNG e WebP também entram', async () => {
    await assertSucceeds(gravar('donaA', caminho, foto(), { contentType: 'image/png' }));
    await assertSucceeds(gravar('donaA', 'stores/lojaA/home/s1/2.webp', foto(), { contentType: 'image/webp' }));
  });

  test('exatamente 5 MB entra', async () => {
    await assertSucceeds(gravar('donaA', caminho, foto(5 * MB)));
  });

  test('5 MB e 1 byte não entra', async () => {
    await assertFails(gravar('donaA', caminho, foto(5 * MB + 1)));
  });

  test('arquivo que não é imagem não entra, nem para a dona', async () => {
    await assertFails(gravar('donaA', 'stores/lojaA/products/p1/x.pdf', foto(), { contentType: 'application/pdf' }));
    await assertFails(gravar('donaA', 'stores/lojaA/products/p1/x.html', foto(), { contentType: 'text/html' }));
  });

  test('sem tipo declarado não entra', async () => {
    await assertFails(gravar('donaA', 'stores/lojaA/products/p1/x', foto(), {}));
  });

  test('"imagem" no meio do tipo não engana a regra', async () => {
    await assertFails(gravar('donaA', caminho, foto(), { contentType: 'text/image/jpeg' }));
  });

  test('trocar a mesma foto (gravar por cima) segue as mesmas regras', async () => {
    await assertSucceeds(gravar('fEdita', 'stores/lojaA/products/p1/1.jpg'));
    await assertFails(gravar('fEdita', 'stores/lojaA/products/p1/1.jpg', foto(6 * MB)));
    await assertFails(gravar('fHome', 'stores/lojaA/products/p1/1.jpg'));
  });
});

// ---------------------------------------------------------------------------
describe('products/', () => {
  const foto1 = 'stores/lojaA/products/p1/3.jpg';
  const mini = 'stores/lojaA/products/p1/thumbs/3.jpg';

  test('quem cria produto grava a foto e a miniatura', async () => {
    await assertSucceeds(gravar('fCria', foto1));
    await assertSucceeds(gravar('fCria', mini));
  });

  test('quem edita produto grava', async () => {
    await assertSucceeds(gravar('fEdita', foto1));
  });

  test('dona e sócia gravam', async () => {
    await assertSucceeds(gravar('donaA', foto1));
    await assertSucceeds(gravar('socioA', mini));
  });

  test('funcionário de outra área não grava', async () => {
    await assertFails(gravar('fHome', foto1));
    await assertFails(gravar('fPedidos', foto1));
  });

  test('permissão desligada (false) não grava', async () => {
    await assertFails(gravar('fDesligado', foto1));
  });

  test('funcionário sem perms não grava', async () => {
    await assertFails(gravar('fVazio', foto1));
  });

  test('apagar: quem cria ou edita apaga; outra área não', async () => {
    await assertSucceeds(apagar('fEdita', 'stores/lojaA/products/p1/1.jpg'));
    await assertSucceeds(apagar('fCria', 'stores/lojaA/products/p1/thumbs/1.jpg'));
    await assertFails(apagar('fHome', 'stores/lojaA/products/p1/velho.txt'));
  });

  test('apagar não olha tipo nem tamanho', async () => {
    await assertSucceeds(apagar('fEdita', 'stores/lojaA/products/p1/velho.txt'));
  });
});

// ---------------------------------------------------------------------------
describe('home/', () => {
  const caminho = 'stores/lojaA/home/s1/3.jpg';

  test('quem tem "home" grava e apaga', async () => {
    await assertSucceeds(gravar('fHome', caminho));
    await assertSucceeds(apagar('fHome', 'stores/lojaA/home/s1/1.jpg'));
  });

  test('dona grava', async () => {
    await assertSucceeds(gravar('donaA', caminho));
  });

  test('quem edita produto não grava nem apaga na vitrine', async () => {
    await assertFails(gravar('fEdita', caminho));
    await assertFails(apagar('fEdita', 'stores/lojaA/home/s1/1.jpg'));
  });

  test('permissão desligada e funcionário sem perms não gravam', async () => {
    await assertFails(gravar('fDesligado', caminho));
    await assertFails(gravar('fVazio', caminho));
  });
});

// ---------------------------------------------------------------------------
describe('locations/', () => {
  test('funcionário da unidade grava e apaga nela', async () => {
    await assertSucceeds(gravar('fCentro', 'stores/lojaA/locations/centro/2.jpg'));
    await assertSucceeds(apagar('fCentro', 'stores/lojaA/locations/centro/1.jpg'));
  });

  test('funcionário de outra unidade não grava nem apaga', async () => {
    await assertFails(gravar('fCentro', 'stores/lojaA/locations/norte/2.jpg'));
    await assertFails(apagar('fCentro', 'stores/lojaA/locations/norte/1.jpg'));
  });

  test('sem unidades vinculadas, trabalha em todas', async () => {
    await assertSucceeds(gravar('fTodas', 'stores/lojaA/locations/norte/2.jpg'));
  });

  test('dona grava em qualquer unidade', async () => {
    await assertSucceeds(gravar('donaA', 'stores/lojaA/locations/norte/2.jpg'));
  });

  test('sem a permissão "locations" não grava, mesmo trabalhando em todas', async () => {
    await assertFails(gravar('fHome', 'stores/lojaA/locations/centro/2.jpg'));
    await assertFails(gravar('fVazio', 'stores/lojaA/locations/centro/2.jpg'));
  });
});

// ---------------------------------------------------------------------------
describe('outra pasta, outra loja, visitante', () => {
  test('pasta que não é das três: ninguém grava nem apaga, nem a dona', async () => {
    await assertFails(gravar('donaA', 'stores/lojaA/outra/2.jpg'));
    await assertFails(apagar('donaA', 'stores/lojaA/outra/1.jpg'));
    await assertFails(gravar('donaA', 'stores/lojaA/solta.jpg'));
  });

  test('dona da outra loja não grava nem apaga na loja A', async () => {
    await assertFails(gravar('donaB', 'stores/lojaA/products/p1/2.jpg'));
    await assertFails(gravar('donaB', 'stores/lojaA/home/s1/2.jpg'));
    await assertFails(gravar('donaB', 'stores/lojaA/locations/centro/2.jpg'));
    await assertFails(apagar('donaB', 'stores/lojaA/products/p1/1.jpg'));
  });

  test('funcionário da loja A não grava na loja B', async () => {
    await assertFails(gravar('fEdita', 'stores/lojaB/products/p1/2.jpg'));
    await assertSucceeds(gravar('donaB', 'stores/lojaB/products/p1/2.jpg'));
  });

  test('loja que não existe: ninguém grava', async () => {
    await assertFails(gravar('donaA', 'stores/naoExiste/products/p1/2.jpg'));
  });

  test('logado sem vínculo com a loja não grava', async () => {
    await assertFails(gravar('joao', 'stores/lojaA/products/p1/2.jpg'));
    await assertFails(apagar('joao', 'stores/lojaA/products/p1/1.jpg'));
  });

  test('visitante sem login não grava nem apaga', async () => {
    await assertFails(gravar(null, 'stores/lojaA/products/p1/2.jpg'));
    await assertFails(gravar(null, 'stores/lojaA/home/s1/2.jpg'));
    await assertFails(apagar(null, 'stores/lojaA/products/p1/1.jpg'));
  });

  test('caminho antigo: ninguém grava, nem a dona', async () => {
    await assertFails(gravar('donaA', 'products/novo.jpg'));
    await assertFails(apagar('donaA', 'products/antigo.jpg'));
  });
});

// ---------------------------------------------------------------------------
describe('leitura pública (não pode mudar)', () => {
  test('visitante lê foto de produto, vitrine e unidade', async () => {
    await assertSucceeds(ler(null, 'stores/lojaA/products/p1/1.jpg'));
    await assertSucceeds(ler(null, 'stores/lojaA/products/p1/thumbs/1.jpg'));
    await assertSucceeds(ler(null, 'stores/lojaA/home/s1/1.jpg'));
    await assertSucceeds(ler(null, 'stores/lojaA/locations/centro/1.jpg'));
  });

  test('caminho antigo segue legível', async () => {
    await assertSucceeds(ler(null, 'products/antigo.jpg'));
  });
});
