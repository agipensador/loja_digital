# Integração Loja Digital ↔ A2 Platform

Status deste documento: **v1 — 2026-07-15**
Referência: `A2_Platform_Documento_Mestre_v1.pdf`

---

## 1. A ideia em uma frase

A **Loja Digital** (este app, Firebase) é **uma loja**. O **A2** (app de
relacionamento, backend AWS Amplify) é o **agregador** que mostra ofertas de
**várias lojas** para os casais. Os dois se conectam **só por um contrato
padronizado** (a "Offer"). Nenhum acessa o banco/código do outro.

> Princípio do documento mestre do A2: *"O A2 não depende da implementação de
> nenhuma loja; consome apenas contratos padronizados."*

---

## 2. Como funciona hoje (o que já existe)

```
LOJA DIGITAL (Firebase)                         A2 (AWS Amplify)
────────────────────────                        ─────────────────
Produtos internos (coleção products)
        │
        │  admin abre: Perfil → Publicar no A2
        │  escolhe até 10 produtos
        ▼
coleção  a2_offers   ...................►   [ Adapter "Loja Base" ]  (a construir)
(contrato Offer,                                     │
 status = pending)                                   ▼
        ▲                                     Commerce Hub / Offers
        │                                            │
        │                                     Moderação (você aprova/reprova)
        │                                            │
        └──── status: approved / rejected ◄──────────┘   (a construir)
                                                     │
                                              App A2 só mostra APROVADAS
```

### Já implementado (lado da Loja) — commits até `d11d793`
- **`A2Offer`** (`lib/models/a2_offer.dart`): o contrato. Converte um `Product`
  da loja em oferta padronizada (`A2Offer.fromProduct`) e serializa
  (`toContract`).
- **`A2PublishManager`** (`lib/models/a2_publish_manager.dart`): grava/remove
  ofertas na coleção **`a2_offers`**, com **limite de 10** por loja. Lê de volta
  o `status` de moderação.
- **Tela "Publicar no A2"** (`lib/screens/a2_publish/`): admin liga/desliga um
  switch por produto (para no 10º) e vê o status: **Em análise / Aprovado /
  Rejeitado**. Acesso: **Perfil → (admin) Publicar no A2**.
- Identidade da loja: `--dart-define=A2_STORE_ID=...` (default `loja_digital`).

---

## 3. O contrato "Offer" (a única coisa que os dois precisam concordar)

Cada documento em `a2_offers` tem este formato:

| Campo             | Tipo     | Descrição                                        |
|-------------------|----------|--------------------------------------------------|
| `storeId`         | string   | Identifica a loja de origem (ex: `loja_digital`) |
| `productId`       | string   | Id do produto na loja (referência de origem)     |
| `title`           | string   | Nome exibido                                     |
| `description`     | string   | Descrição                                        |
| `price`           | number   | Preço-base                                       |
| `images`          | string[] | URLs das imagens                                 |
| `category`        | string   | Categoria                                        |
| `metadata`        | object   | Variantes/estoque (configurável, nada hardcoded) |
| `status`          | string   | `pending` \| `approved` \| `rejected` (A2 define)|
| `reviewNote`      | string   | Observação da moderação (A2 preenche)            |
| `source`          | string   | `loja_digital` (origem)                          |
| `contractVersion` | number   | Versão do contrato (hoje `1`)                    |
| `updatedAt`       | ts       | Última atualização                               |

**Regra de ouro:** o A2 lê SÓ estes campos. Se a loja mudar seu modelo interno
`Product`, o contrato continua igual → o A2 não quebra.

---

## 4. O que você precisa criar NO A2 (o que falta)

O A2 usa **AWS Amplify** (`a2_backend/amplify/data` = GraphQL/DynamoDB). São
3 peças:

### 4.1. Modelo de dados no A2 (Amplify Data / GraphQL)
Criar dois modelos no `amplify/data/resource.ts`:

- **`Store`** — cadastro de cada loja parceira:
  `id, name, storeId (chave da loja, ex "loja_digital"), type (fisica/dropshipping),
  active (bool), sourceConfig (como buscar as ofertas dela)`.
- **`Offer`** — a oferta já dentro do A2 (espelho do contrato + moderação):
  `id, storeId, productId, title, description, price, images, category, metadata,
  moderationStatus (PENDING/APPROVED/REJECTED), reviewNote, publishedAt`.

Autorização: casais leem **só** `Offer` com `moderationStatus = APPROVED`; o
admin (você) tem acesso total para moderar.

### 4.2. O Adapter de ingestão (conectar cada loja)
É o que "puxa" as ofertas de cada loja e cria/atualiza `Offer` no A2. Duas
formas — **recomendo a B**:

- **A) A2 puxa (pull):** uma Lambda agendada lê as `a2_offers` de cada loja.
  Problema: acopla o A2 ao Firebase da loja. Evitar.
- **B) Loja empurra (push) — recomendado:** a loja chama um **endpoint do A2**
  (AppSync mutation `ingestOffer` ou uma API HTTP) enviando o contrato. Assim:
  - O A2 **não conhece** o Firebase da loja (zero acoplamento de transporte).
  - Cada loja usa uma **API key própria** → o A2 sabe de qual loja veio.
  - Adicionar uma **nova loja** = cadastrar um `Store` + emitir uma key. Nenhum
    código novo por loja (todas falam o mesmo contrato).

  No lado da Loja Digital isso é uma **Cloud Function** que dispara quando um doc
  entra em `a2_offers` e faz o POST para o A2 (essa function eu adiciono quando
  você quiser — hoje a loja só grava em `a2_offers`, o "outbox").

### 4.3. A moderação (aprovar/reprovar)
- Uma tela no A2 (admin) listando `Offer` com `moderationStatus = PENDING`.
- Botões **Aprovar / Reprovar** → uma mutation `moderateOffer(id, status, note)`
  que atualiza o `Offer` no A2.
- **Devolver o status para a loja:** a mesma mutation chama de volta o endpoint
  da loja (ou a loja consulta) para gravar `status`/`reviewNote` na `a2_offers`.
  É isso que faz a tela "Publicar no A2" mostrar "Aprovado/Rejeitado".

---

## 5. Como conectar VÁRIAS lojas diferentes

O modelo já é multi-loja por design:

1. Cada loja tem um **`storeId`** único (Loja Digital = `loja_digital`; a loja da
   Ju poderia ser `loja_ju`, etc.).
2. No A2 você cadastra um **`Store`** por loja (nome, tipo, ativa) e emite uma
   **API key**.
3. Toda oferta que chega traz o `storeId` → o A2 sabe a origem, agrupa,
   filtra e modera por loja.
4. **Nova loja no ar** = novo `Store` + nova key. Como todas falam o **mesmo
   contrato Offer**, **não há código específico por loja** (é o "Adapter
   Manual" do documento mestre).

O carrinho no A2 é **por loja** (o próprio documento define: não há checkout
multi-loja) — então cada oferta aprovada sabe a qual loja pertence para o
checkout acontecer na loja certa.

---

## 6. Fluxo completo (ponta a ponta)

1. Admin da Loja Digital: **Publicar no A2** → escolhe até 10 produtos.
2. Loja grava em `a2_offers` (`status: pending`).
3. (a construir) Cloud Function da loja faz **push** para o A2 (`ingestOffer`).
4. A2 cria/atualiza `Offer` com `moderationStatus: PENDING`.
5. Você modera no A2 (**Aprovar/Reprovar**).
6. A2 atualiza o `Offer` e **devolve o status** para a `a2_offers` da loja.
7. App A2 mostra aos casais **só as ofertas aprovadas**; a Loja Digital mostra
   ao admin o status de cada uma.

---

## 7. Status atual — o que está pronto e o que falta

| Item                                                   | Onde        | Status         |
|--------------------------------------------------------|-------------|----------------|
| Contrato `A2Offer`                                     | Loja        | ✅ Pronto       |
| Publicar até 10 produtos (outbox `a2_offers`)          | Loja        | ✅ Pronto       |
| Tela admin "Publicar no A2" + status                   | Loja        | ✅ Pronto       |
| Cloud Function de push loja → A2 (`enviarOfertaAoA2`)  | Loja        | ✅ L3 (§9)      |
| Modelos `Store` e `Offer` (Amplify Data)               | A2 backend  | ⏳ A fazer      |
| Endpoint de ingestão (`ingestOffer` + API key p/ loja) | A2 backend  | ⏳ A fazer      |
| Tela de moderação (aprovar/reprovar)                   | A2 app      | ⏳ A fazer      |
| Devolução do status para a loja                        | A2 → Loja   | ⏳ A fazer      |
| App A2 exibindo só ofertas aprovadas                   | A2 app      | ⏳ A fazer      |

---

## 8. Próximos passos sugeridos (sem acoplar os apps)

1. **A2 backend:** criar `Store` + `Offer` no Amplify Data e a mutation
   `ingestOffer` (com autorização por API key de loja).
2. **A2 app:** tela de moderação (lista PENDING → aprovar/reprovar).
3. **Loja:** Cloud Function que faz push de `a2_offers` para o `ingestOffer`.
4. **Volta do status:** `moderateOffer` chama o endpoint da loja para gravar
   `status`/`reviewNote`.

> Tudo isso mantém a regra do documento mestre: **o A2 nunca acessa a loja
> diretamente**; a conversa é sempre pelo contrato Offer, via um endpoint, com
> a loja identificada por `storeId` + API key.

---

## 9. O servidor da Loja envia a oferta (L3, 11/12/2026)

`functions/src/a2/`, função `enviarOfertaAoA2` (gatilho em `a2_offers/{id}`,
`southamerica-east1`).

**Quando envia**
- Oferta criada ou alterada → `POST <A2_OFFER_INGEST_URL>` com
  `x-store-key` e o contrato: o conteúdo do documento, `currency: "BRL"`,
  `withdrawn: false` e `url` = página do produto no site único
  (`https://lojas.inforizz.com/<loja>#/produto/<id>`). `status` e
  `reviewNote` nunca vão: são do A2. Mais de 10 imagens: vão as 10
  primeiras (o A2 recusa a oferta inteira acima disso).
- Oferta apagada → o mesmo contrato com `withdrawn: true` (o A2 tira o
  produto da vitrine). Tirou e pôs de novo: a retirada para assim que a
  oferta nova aparece e, se ela chegou ao A2 antes da retirada, a oferta
  nova é mandada de novo por último. Apagada enquanto a publicação ainda
  tentava: a função manda a retirada por último.
- Gravação que mexe em `a2Sync` **nunca** envia: é a própria função (o laço).
- Gravação do resultado do A2 (`status`, `reviewNote` — L10) **nunca** envia.
- Gravação sem conteúdo novo (só `updatedAt`)
  envia **só** se a oferta nunca passou pelo envio ou parou em `falhou`,
  `conflito`, `nao_autorizada`, `sem_chave`, `sem_configuracao` ou
  `loja_inativa`. É o "Tentar de novo": regravar a oferta (o botão da tela
  vem na L10). Até lá, despublicar e publicar de novo faz o mesmo.
- Uma execução faz no máximo uma volta publicar ↔ retirar (o lojista
  tirando e pondo o mesmo produto enquanto o A2 falha); a mudança seguinte
  tem o seu próprio gatilho.
- Envia sempre o documento como está na hora; se ele mudar durante o envio,
  manda de novo (a execução mais lenta não deixa o A2 com o conteúdo velho).

**Situação do envio** — `a2_offers/{id}.a2Sync = {estado, erro, em, tentativas}`
(só o servidor grava; regra do app recusa). `erro` é a frase para o
lojista (a tela passa a mostrar na L10).

| `estado` | Quando | Repete? |
|---|---|---|
| `enviada` | o A2 respondeu 2xx | — |
| `recusada` | 400: `erro` traz os erros do A2 | não |
| `nao_autorizada` | 401/403: chave trocada ou loja desligada no A2 (ou teto) | não |
| `conflito` | 409: a oferta mudou no A2 no meio | não |
| `falhou` | rede, 429, 5xx: 5 tentativas (esperas de 2, 4, 8 e 16 s) | já repetiu |
| `loja_inativa` | `stores/{id}.active != true` | não envia |
| `sem_chave` | a loja não tem chave do A2 | não envia |
| `sem_configuracao` | `A2_OFFER_INGEST_URL` vazia | não envia |

A retirada vai mesmo com a loja desativada: é ela que tira a loja da
vitrine do A2 (ficha, regra 3). Como o documento já não existe, a retirada
não grava situação: retirada que não chegou vira **erro** no log da função
(`a2: <id> retirada → falhou`), para alguém reenviar.

`loja_inativa` vale quando `stores/{id}.active` não é `true` (igual à regra
`storeActive`); loja antiga sem o campo conta como desativada.

**Ainda não:** reativar a loja, colar a chave ou configurar a URL não
reenvia sozinho as ofertas paradas, nem as que já existiam antes do
deploy: cada uma vai quando for regravada. O teto de ofertas por loja ainda
é só da tela (L10 troca o "10" pelo teto do A2); o `productId` de uma
oferta não muda (regra, testada).

**O que o dono configura (uma vez)**
1. No A2, emitir a chave da loja: `npm run key:issue -- --store-key <loja> …`
   (A2j). O comando imprime a chave (uma vez) e a `offerIngestUrl`.
2. No painel-mestre da Loja, aba Lojas, menu da loja → **Chave do A2…**:
   colar a chave e, se ela foi emitida com outro `--store-key`, o nome da
   loja no A2. A função `guardarChaveA2` grava em
   `platform_secrets/a2/stores/<loja>` (campos `chave` e `storeKey`) e marca
   a loja como conectada (§10). Nenhum aparelho lê esse caminho (regra
   `false`, testada em `test_rules/`); a chave não aparece de novo.
3. Criar `functions/.env.loja-digital-ju0714` (fica fora do git) com as
   duas linhas:
   ```
   A2_OFFER_INGEST_URL=<offerIngestUrl>
   LOJAS_SITE_URL=https://lojas.inforizz.com
   ```
   A URL não é segredo: quem protege a porta é a chave. **Sem o arquivo, o
   deploy pergunta os dois valores** (e falha se não houver terminal); dar
   Enter na URL deixa o envio desligado (`sem_configuracao`).
4. `firebase deploy --only functions --project loja-digital-ju0714`. A região
   da função tem de ser a do Firestore: se o banco não estiver em
   `southamerica-east1`, o deploy recusa e diz qual usar.

**Testes:** `functions/test/a2_*.test.ts` (contrato, envio com banco e
rede falsos, portas reais com Firestore falso) e `test_rules/` (a chave).

## 10. Conectar ao A2 (L11, 12/12/2026)

A situação fica em `stores/{id}.a2Connection` = `{estado, em, por}`, com
`estado` em `pedido`, `conectada` ou `desconectada`; `por` é o uid do dono
ou sócio, ou `plataforma` quando foi o painel (o documento da loja é
público; o uid do superadmin fica só no segredo). **Só as funções gravam**
(regra: o dono não mexe no campo; o painel-mestre pode, pela regra de
superadmin, mas usa as funções).

| Função | Quem chama | O que faz |
|---|---|---|
| `pedirConexaoA2 {storeId}` | dono ou sócio (`masters`), loja ativa | grava `pedido`; se já está pedida ou conectada, só responde |
| `guardarChaveA2 {storeId, chave, storeKey?}` | só superadmin | grava a chave (16 a 512 caracteres, sem espaço) e `conectada` no mesmo lote; responde `{estado, storeKey}`, nunca a chave. `storeKey` vazio = o já guardado (ou o id). **Conectada, o `storeKey` não muda** (`store_key_em_uso`): as ofertas que estão no A2 saem pelo nome com que entraram; para mudar, desconectar antes |
| `desconectarA2 {storeId}` | dono, sócio ou superadmin | grava `desconectada` e apaga as ofertas da loja; cada uma sai do A2 pela retirada da §9 (a chave fica, porque a retirada precisa dela) |

Regra das ofertas: criar ou alterar `a2_offers` só com a loja `conectada`;
apagar continua livre (é a retirada).

Na tela "Publicar no A2" o lojista vê "Conectar ao A2" (sem conexão ou
desconectada), "Pedido enviado em …" (pedido) ou a lista de produtos com
"Desconectar do A2" no menu (conectada). No painel-mestre, a coluna **A2**
mostra a situação e a data; o menu tem "Chave do A2…" e "Desconectar do
A2" (este em qualquer situação: rodar de novo tira o que sobrou se um lote
falhou, ou as ofertas de loja com chave colada à mão antes da L11). A tela
do lojista relê as ofertas ao abrir conectada e quando a loja volta a
conectada.

**Fora (ainda):** o pedido chegar sozinho ao painel do A2 (o ADMIN do A2
cadastra a loja pelo slug e emite a chave, A2j/A32k-2); trocar a chave não
reenvia as ofertas paradas. **Testes:** `functions/test/a2_conexao.test.ts`,
`test_rules/regras.test.mjs` ("conectar ao A2"), `test/conexao_a2_test.dart`.
