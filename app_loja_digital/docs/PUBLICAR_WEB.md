# Publicar o site de uma loja (PWA no Firebase Hosting)

> **Estado em 30/10/2026:** o build da PWA está pronto e testado, os alvos de
> hosting estão configurados e a esteira do GitHub está escrita. **Nada foi
> para o ar** — o site da `loja_ju` ainda não existe. O que falta é só o que
> depende de conta/cartão/senha, e está marcado com **(você)** abaixo.

O site é o canal padrão de toda loja (`ARQUITETURA_SAAS.md` §1): o cliente
abre o link e compra, sem instalar nada. O app nativo é benefício dos planos
com App.

---

## 1. Como funciona

Um código, N lojas. O que muda em cada site:

| O que | Onde é decidido |
|---|---|
| Dados da loja (produtos, pedidos, equipe) | `--dart-define=STORE_ID=<loja>` → `lib/core/tenant.dart` |
| Nome e cores **dentro** do app | Firestore: `stores/<loja>/config/appearance` (o admin edita) |
| Título da aba, nome do atalho, descrição, ícone | `tool/web/lojas_web.dart` (o navegador precisa disso **antes** de o app carregar) |
| Endereço do site | alvo de hosting no `firebase.json` + `.firebaserc` |

A pasta `web/` é **a mesma para todas as lojas** — nunca escreva o nome de uma
loja ali (há teste cobrando isso). Quem põe a marca de cada loja é o
`tool/build_web.dart`, e só dentro de `build/web_<loja>/`.

Além do site de cada loja (um build por loja), existe o **site único**
(`lojas.inforizz.com/<slug>`, tarefas L7 e L9): um build só, que descobre a
loja pelo endereço. A raiz é a página da InfoRizz Lojas, com "Criar minha
loja". Ver o §7.

---

## 2. Compilar o site de uma loja (na sua máquina)

```bash
cd app_loja_digital
dart run tool/build_web.dart loja_ju
```

Sai em `build/web_loja_ju`. Para ver antes de mandar para o ar:

```bash
cd build/web_loja_ju && python -m http.server 8000
# abre http://localhost:8000
```

Opções:

```bash
# Testar outro nome sem commitar nada
dart run tool/build_web.dart loja_ju --nome "Loja da Ju"

# Site servido numa subpasta (inforizz.com/loja-ju/)
dart run tool/build_web.dart loja_ju --base-href /loja-ju/

# Só trocar a marca de um build que já existe (não recompila)
dart run tool/build_web.dart loja_ju --sem-build

# Pela tag de release, igual à esteira faz
dart run tool/build_web.dart --tag web-loja_ju-v1.0.0
```

### Ícone da loja **(você)**

Sem logotipo o site vai para o ar com o **ícone padrão do Flutter** — na tela
inicial do celular do cliente. Coloque um PNG **quadrado**, de preferência
≥ 512 px, em:

- `flavors/lojaju/icon.png` → loja_ju
- `flavors/lojagi/icon.png` → loja_gi

É o mesmo arquivo que o `tool/new_flavor.sh` usa para o ícone do app nativo:
um logotipo por loja, nada duplicado. O build gera sozinho os 5 PNGs da PWA
(192, 512, os dois *maskable* e o favicon).

⚠️ **Commite o PNG** (`git add flavors/lojaju/icon.png`). A pasta `flavors/`
não está no `.gitignore`, mas hoje também **não existe no repositório** — e a
esteira compila a partir do `git clone`. Logotipo que só existe na sua máquina
serve para o build local; o site que a tag `web-loja_ju-v1.0.0` manda para o ar
sai com o ícone do Flutter.

> O ícone *maskable* ocupa 56% do quadrado de propósito: o Android recorta o
> ícone em círculo e só garante os 80% centrais. Logotipo maior que isso sai
> com as pontas cortadas.

---

## 3. Criar o site no Firebase **(você — uma vez por loja)**

Os alvos já estão escritos no `.firebaserc`:

| Loja | Alvo | Site | Endereço grátis |
|---|---|---|---|
| site único | `plataforma` | `loja-digital-ju0714-lojas` | https://loja-digital-ju0714-lojas.web.app |
| loja_ju | `loja_ju` | `loja-digital-ju0714-lojaju` | https://loja-digital-ju0714-lojaju.web.app |
| loja_gi | `loja_gi` | `loja-digital-ju0714-lojagi` | https://loja-digital-ju0714-lojagi.web.app |

Falta criar o site (o agente não cria nada no Firebase):

```bash
firebase login                     # conta contato@inforizz.com
firebase hosting:sites:create loja-digital-ju0714-lojaju \
  --project loja-digital-ju0714
```

Quer um endereço mais bonito? O nome do site é livre (minúsculas, números e
hífen, até 30 caracteres) — crie com o nome que preferir e troque a linha
correspondente no `.firebaserc`. O teste `test/web_pwa_test.dart` confere que
catálogo, `firebase.json` e `.firebaserc` continuem combinando.

O endereço definitivo previsto é `<loja>.inforizz.com` (CNAME no DNS da
inforizz.com + domínio personalizado no Hosting, HTTPS automático) — item
aberto em `ARQUITETURA_SAAS.md` → "Domínios".

### Mandar para o ar da sua máquina

```bash
cd app_loja_digital
dart run tool/build_web.dart loja_ju
firebase deploy --only hosting:loja_ju --project loja-digital-ju0714
```

⚠️ **Sempre com `hosting:<loja>`.** `--only hosting` sem o alvo manda **todas**
as lojas do `firebase.json` — e a loja que não tiver sido compilada vai para o
ar com a pasta vazia, ou seja, sai do ar.

---

## 4. Esteira: mandar para o ar por tag

`.github/workflows/web.yml`:

| Quando | O que faz |
|---|---|
| PR e push na `main` | `flutter analyze`, `flutter test` e compila a PWA da `loja_ju`. Nada vai para o ar. |
| tag `web-<loja>-v<versão>` | o mesmo + envia **aquela** loja para o Hosting |

Exemplo: `web-loja_ju-v1.0.0` → alvo `hosting:loja_ju`. Tag de loja que não
está em `tool/web/lojas_web.dart` **falha** antes de compilar.

**Enquanto não existir o secret, o envio fica desligado**: o job roda, escreve
um aviso dizendo o que falta e termina verde. O site compilado fica guardado
como artefato por 7 dias, então dá para baixar e conferir.

### Criar o secret **(você — uma vez)**

1. Conta de serviço no Google Cloud (projeto `loja-digital-ju0714`):
   console do Firebase → ⚙️ Configurações do projeto → **Contas de serviço**
   → *Gerar nova chave privada*. Baixa um `.json`.
   - Se preferir uma conta só para isso (recomendado), crie uma nova no
     Google Cloud → IAM → Contas de serviço e dê **só** o papel
     **Administrador do Firebase Hosting** (`roles/firebasehosting.admin`)
     + **Leitor do Firebase** (`roles/firebase.viewer`).
2. GitHub → repositório `loja_digital` → **Settings** → *Environments* →
   **producao** → *Add secret*:
   - Nome: `FIREBASE_SERVICE_ACCOUNT`
   - Valor: o conteúdo **inteiro** do `.json` (abre, copia tudo, cola)
3. (Opcional, recomendado) no mesmo *environment*, ligue
   *Required reviewers* com o seu usuário: aí nenhuma tag vai para o ar sem
   você apertar um botão.

> O arquivo `.json` é uma chave: não commite, não mande por WhatsApp e apague
> do Downloads depois de colar. Se vazar, revogue no console.

### Mandar uma versão para o ar

```bash
git tag web-loja_ju-v1.0.0
git push origin web-loja_ju-v1.0.0
```

Acompanhe na aba **Actions**. A versão da tag é só um rótulo do site (o
`version` do `pubspec.yaml` continua sendo a do app nativo).

---

## 5. Quando der problema

| Sintoma | Causa provável |
|---|---|
| `Site loja-digital-ju0714-lojaju not found` | o site não foi criado (passo 3) |
| `Deploy target loja_ju not configured` | rodou de fora de `app_loja_digital/` (é onde estão o `firebase.json` e o `.firebaserc`) |
| Cliente continua vendo a loja antiga | o `firebase.json` já manda `no-cache` no `index.html` e nos carregadores do Flutter; o resto é o cache de 1 h do próprio Hosting. Em dúvida, abra em aba anônima |
| Site abre em branco | quase sempre `--base-href` errado: servido em subpasta precisa de `--base-href /subpasta/` |
| Ícone do Flutter na tela inicial | falta o logotipo em `flavors/<flavor>/icon.png` (passo 2) |
| Tudo dá `permission-denied` dentro do site | regras do Firestore/Storage — ver `STATUS.md` |

---

## 6. O que ainda não existe

- ~~Build único multi-loja~~: existe desde a L9 — ver o §7.
- **Domínio próprio** por loja: Fase 4 (`ARQUITETURA_SAAS.md` → "Domínios").
- **Loja suspensa sai do ar sozinha**: hoje o site de uma loja inadimplente
  continua no ar; depende do job diário do backend (Fase 3).
- **iOS/Android por loja**: `tool/new_flavor.sh` (nativo) e a tarefa E3 da
  fila dos agentes (esteira de iOS).

Loja nova na web, hoje, são 3 arquivos: entrada em `tool/web/lojas_web.dart`,
alvo no `firebase.json` e site no `.firebaserc`. Esquecer um dos três quebra o
teste, não o site.

---

## 7. O site único: `lojas.inforizz.com` (L9)

Um build para todas as lojas. O primeiro pedaço do endereço é a loja:

| Endereço | O que abre |
|---|---|
| `lojas.inforizz.com/` | página da InfoRizz Lojas: "Criar minha loja" e "Ver a loja modelo" (`/aal`) |
| `lojas.inforizz.com/loja_ju` | a loja `loja_ju` |
| `lojas.inforizz.com/loja_ju#/produto/<id>` | um produto direto |
| `lojas.inforizz.com/nao_existe` | "Loja não encontrada", com "Criar minha loja" |

Loja nova criada pelo site (L8) **não precisa de build nem de deploy**: ela
abre no endereço dela na hora.

### Compilar e ver na sua máquina

```bash
cd app_loja_digital
dart run tool/build_web.dart plataforma
firebase serve --only hosting:plataforma --project loja-digital-ju0714
# abra http://localhost:5000/ e http://localhost:5000/loja_ju
```

O `python -m http.server` do §2 **não serve** para o site único: ele devolve
404 em `/loja_ju`. Quem faz `/<loja>` cair no `index.html` é o rewrite do
Hosting, e o `firebase serve` usa o mesmo `firebase.json`.

Por dentro: o alvo `plataforma` de `tool/web/lojas_web.dart` compila com
`--dart-define=MULTI_LOJA=true` e **sem** `STORE_ID`, e sai em
`build/web_plataforma`.

### O que só você faz (uma vez)

**Antes de tudo: o servidor e as regras.** Sem isso "Criar minha loja" não
funciona e a conta bloqueada se desbloqueia:

```bash
firebase deploy --only functions,firestore:rules --project loja-digital-ju0714
```

ou, sem depender do login no PC, pela tag `servidor-v<x.y.z>` (§8).

1. **Logotipo da plataforma:** um PNG quadrado (≥ 512 px) em
   `flavors/plataforma/icon.png`, commitado. Sem ele, o ícone do site e do
   atalho é o do Flutter.
2. **Criar o site no Hosting:**
   ```bash
   firebase hosting:sites:create loja-digital-ju0714-lojas --project loja-digital-ju0714
   ```
   Outro nome? Crie com o nome que quiser e troque a linha `plataforma` no
   `.firebaserc` (o teste confere que os arquivos combinam).
3. **Primeiro envio**, da sua máquina ou pela tag (§4):
   ```bash
   dart run tool/build_web.dart plataforma
   firebase deploy --only hosting:plataforma --project loja-digital-ju0714
   ```
   ou `git tag web-plataforma-v1.0.0 && git push origin web-plataforma-v1.0.0`.
   Confira em https://loja-digital-ju0714-lojas.web.app antes do domínio.
4. **Domínio `lojas.inforizz.com`:** console do Firebase → Hosting → site
   `loja-digital-ju0714-lojas` → **Adicionar domínio personalizado** →
   `lojas.inforizz.com`. O console mostra os registros para criar no DNS da
   `inforizz.com`, onde o domínio está registrado: primeiro um **TXT** (prova que o
   domínio é seu) e depois o registro que aponta para o Hosting (**A** ou
   **CNAME**, o que o console pedir). O HTTPS sai sozinho, e pode levar de
   minutos a 24 h.
5. **Login no domínio novo:** console do Firebase → Authentication →
   Configurações → **Domínios autorizados** → adicionar `lojas.inforizz.com`.
   O login com e-mail e senha funciona sem isso, mas qualquer login por
   Google ou link de e-mail que volte para o site precisa.
6. **Chave de API com restrição de site?** Se a chave web do projeto
   (Google Cloud → APIs e serviços → Credenciais) estiver limitada por
   domínio, inclua `lojas.inforizz.com/*`. Sem restrição, nada a fazer.

### Limites conhecidos

- **Instalar como app (PWA):** o atalho criado em `/loja_ju` abre a raiz
  (`start_url` é do site, não da loja). Atalho por loja é o app por loja
  (ficha `LOJA-app-por-loja.md`).
- **Nome e ícone da aba:** são os da InfoRizz Lojas em todas as lojas até o
  app carregar. Ícone e nome por loja ficaram fora da L7.

---

## 8. Servidor e regras por tag (L35, 15/12/2026)

A sessão do `firebase login` no PC vence (medido em 15/12: "credentials are
no longer valid"). Desde a L35 o servidor sobe pelo GitHub, sem o PC.

`.github/workflows/servidor.yml`:

| Quando | O que faz |
|---|---|
| PR que toca `functions/`, `test_rules/`, `firestore.rules`, `storage.rules` ou `firebase.json` | testes das funções (`npm run lint`, `npm test`) e das regras (emulador). Nada vai para o ar. |
| tag `servidor-v<x.y.z>` | os mesmos testes; verdes, publica `functions`, `firestore:rules` e `storage` no `loja-digital-ju0714` |

- Teste vermelho: não publica.
- Tag fora do formato (`servidor-v1`, `servidor-vteste`): fica vermelha e não
  publica nada.
- Sem o secret: avisa e termina verde, sem publicar.
- Sem `--force`: se o servidor no ar tiver uma função que saiu do código, o
  deploy **para** em vez de apagá-la. Apagar função se faz na sua máquina,
  de propósito.

### Ordem: servidor, depois site

Sempre a tag `servidor-v…` primeiro e, verde, a `web-plataforma-v…` (§4). O
site novo pode chamar uma função que só existe no servidor novo.

### Papéis da conta de serviço **(você — uma vez)**

É o mesmo secret `FIREBASE_SERVICE_ACCOUNT` do environment `producao` do §4.
Se a conta foi criada só com os papéis do Hosting, acrescente estes no
Google Cloud → IAM (projeto `loja-digital-ju0714`):

| Papel | Por quê |
|---|---|
| Administrador do Cloud Functions (`roles/cloudfunctions.admin`) | criar e atualizar as funções (`criarLoja`, envio ao A2, Pix) |
| Usuário da conta de serviço (`roles/iam.serviceAccountUser`) | as funções rodam como a conta padrão do Compute; publicar exige poder "agir como" ela |
| Administrador das regras do Firebase (`roles/firebaserules.admin`) | publicar `firestore.rules` e `storage.rules` |
| Editor do Cloud Build (`roles/cloudbuild.builds.editor`) | as funções de 2ª geração são compiladas no Cloud Build |
| Escritor do Artifact Registry (`roles/artifactregistry.writer`) | a imagem compilada da função fica guardada lá |
| Leitor do Firebase (`roles/firebase.viewer`) | o firebase-tools lê o projeto antes de publicar (já está no §4) |
| Leitor de extensões do Firebase (`roles/firebaseextensions.viewer`) | o deploy de funções confere as extensões do projeto e para sem este papel |
| Consumidor do Service Usage (`roles/serviceusage.serviceUsageConsumer`) | o firebase-tools confere se as APIs estão ligadas |

Se o deploy parar com `403`/`Permission denied`, a mensagem diz qual
permissão faltou: acrescente o papel e rode a tag de novo (tag nova:
`servidor-v1.0.1`).

### Parâmetros das funções **(você — uma vez)**

As funções leem `A2_OFFER_INGEST_URL` e `LOJAS_SITE_URL` do
`functions/.env`, que não vai para o git. No GitHub eles vêm das
**variáveis** (não secrets) do environment `producao`: Settings →
Environments → `producao` → *Add variable*.

- `A2_OFFER_INGEST_URL`: a mesma do seu `functions/.env`. **Vazia ou não
  criada, a tag publica assim mesmo, com o envio ao A2 desligado:** a
  esteira grava a linha vazia e deixa um aviso amarelo na execução. As
  ofertas ficam com a situação `sem_configuracao` até uma tag nova com a
  variável preenchida.
- `LOJAS_SITE_URL`: só se não for `https://lojas.inforizz.com`. Vazia ou não
  criada, a esteira grava esse padrão (o mesmo do `functions/src/index.ts`).

Por que a esteira grava as duas linhas sempre (L50, 01/01/2027): no deploy
sem perguntas, o `firebase-tools` recusa parâmetro que falta no arquivo,
mesmo com padrão no código; presente e vazio, aceita. Parâmetro novo
(`defineString`) no `index.ts` precisa da sua linha no passo "Parâmetros das
funções" do `servidor.yml` — o `test/esteira/workflows_test.dart` falha se
faltar ou se o padrão da esteira for diferente do código.

### Mandar o servidor para o ar

```bash
git tag servidor-v1.0.0
git push origin servidor-v1.0.0
```

Acompanhe na aba **Actions** → "Servidor (funções e regras)".
