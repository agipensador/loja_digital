# Pagamentos — estratégia e configuração

Status: v1 — 2026-07-16

## Resumo das suas perguntas

### 1. Dá para usar In-App Purchase do Google (Play Billing)?
**Não para os produtos da loja.** A política do Google Play **proíbe** usar o
Play Billing para vender **bens físicos** (roupas, tênis, anéis...) e serviços
do mundo real. O Play Billing é **só** para conteúdo/serviços **digitais**
consumidos dentro do app (ex.: assinatura premium, moedas de jogo).

➡️ Para vender produtos físicos, o Google **exige** um gateway externo — que é
exatamente o **Mercado Pago (Pix/cartão)**. Ou seja, o caminho certo já é o que
estamos montando. (IAP poderia entrar no futuro só se você vender algo digital,
tipo um "plano premium da loja".)

### 2. Como o cliente paga a loja, com transação direta e eu recebendo minha taxa?
Isso é um **marketplace / split de pagamentos**, e o Mercado Pago suporta
nativamente:

- Cada loja (Ju, Val...) **conecta a própria conta Mercado Pago** ao seu app
  via **OAuth** (uma vez). Você guarda o `access_token`/`user_id` da loja.
- Quando o cliente paga, o dinheiro cai **direto na conta da loja**, e o app
  **retém automaticamente uma taxa** (`application_fee`) — essa é a sua receita
  pelo serviço/transação.
- Você **não** fica com o dinheiro do produto (evita responsabilidade fiscal e
  de repasse); só recebe a taxa. É o modelo "Mercado Pago Marketplace".

```
Cliente paga R$ 100
   │
   ▼ (split automático do Mercado Pago)
Loja recebe R$ 95  ───────────►  conta MP da loja
App (você) recebe R$ 5 (taxa) ─►  sua conta MP
```

A taxa é configurável em `MercadoPagoConfig.marketplaceFeePercent`
(`--dart-define=MP_MARKETPLACE_FEE=5` = 5%).

### 3. Pix via Mercado Pago
Já deixei pré-configurado: `PaymentService.payWithPix(...)` retorna QR +
copia-e-cola. Falta só implementar o `MercadoPagoService` (backend) e ligar.

## Por que precisa de um backend (Cloud Functions)
O **Access Token** do Mercado Pago **nunca** pode ficar no app (qualquer um
descompila e rouba, podendo movimentar sua conta). Então:

- **App**: tokeniza cartão (dado sensível não passa pelo nosso banco), mostra
  Pix/checkout, e chama o backend.
- **Backend (Cloud Functions)**: guarda os tokens das lojas, cria a cobrança no
  MP com o split (`application_fee`), e recebe o **webhook** de confirmação.

## O que já está pronto no app
- `PaymentService` (abstração) com `FakePaymentService` (funciona ponta a ponta
  hoje) e `MercadoPagoService` (esqueleto).
- Métodos `payWithCard` / `payWithPix` já recebem `sellerId` (loja) e
  `feeAmount` (taxa) para o split.
- Config por `--dart-define`: `MP_PUBLIC_KEY`, `MP_BACKEND_URL`,
  `MP_MARKETPLACE_FEE`.
- Cartão salvo guarda só bandeira + últimos 4 (número real é tokenizado).

## Passos para entrar no ar (quando você quiser)
1. Criar conta Mercado Pago e um **aplicativo Marketplace** (pega client_id/
   client_secret + Public Key + Access Token).
2. **Cloud Functions** (Firebase Blaze): `oauthConnectStore` (conecta a conta MP
   de cada loja), `payWithPix`, `payWithCard` (com `application_fee`) e
   `webhook` (confirma pagamento → efetiva o pedido).
3. **App**: tela "Conectar Mercado Pago" no admin da loja (abre o OAuth); trocar
   `FakePaymentService` por `MercadoPagoService` no `main.dart`.
4. Testar com credenciais **sandbox** do MP antes de produção.

> Observação: enquanto o backend não existe, o app segue com pagamento
> **simulado** (o pedido é criado e o estoque baixa), sem cobrança real.

## Pix direto (pagamento combinado com a loja)

Ficha: `_hub/fichas/LOJA-pix-direto.md` (Head, 13/12/2026). O cliente paga
por Pix direto para a loja e o lojista confirma à mão. Vem antes do Mercado
Pago e não tem taxa por pedido.

### A conta do pedido e o código Pix (L21 — funções puras, 14/12/2026)

Código em `functions/src/pedido/`. Não leem nem gravam o banco: a
`criarPedido` (L22) lê os documentos e chama as duas.

- **`calcularPedido({itens, produtos, unidade, areas, endereco, metodo})`**
  (`conta.ts`). `itens` é o que o cliente escolheu (`pid`, `size`,
  `quantity`); `produtos` são os `products/{pid}` lidos do banco; `unidade`
  é a `locations/{id}` que atende (com o `id`); `areas` são as
  `deliveryZones` da loja; `endereco` traz `bairro`, `cidade` e `estado`
  (UF). Devolve
  `itens` (nome, preço e imagem do banco, `locationId` da unidade),
  `productsPrice`, `deliveryPrice`, `serviceFee: 0`, `platformFee: 0` e
  `price`, ou `{ok: false, motivo, item?}`.
  - Conta em centavos inteiros (10 × 0,10 = 1,00). Item repetido (mesmo
    produto e tamanho) vira uma linha, somado; o estoque confere o total.
  - Estoque é o da unidade que atende (`stockByLocation`); o formato antigo
    (`stock`) vale só para a unidade `principal`, como no app.
  - Frete: `retirada` 0; `correios` = `shippingFee`; `uber` = `uberFee` (a
    estimativa por distância não entra); `entrega_propria` = `fee` da
    primeira área **ativa**, **da mesma unidade**, que tenha o bairro ou a
    cidade (sem acento e sem maiúsculas); se a unidade tem `state`, a UF do
    endereço tem de ser a mesma (como o `zoneFor` do app). Padrões do app: sem o campo,
    retirada e Correios valem, motoboy e entrega própria não.
  - Motivos: `pedido_vazio`; `quantidade_invalida` (0, negativa, quebrada,
    acima de 99, ou passando de 99 depois de somar); `produto_sumiu` (não
    existe ou `deleted`); `tamanho_sumiu`, `preco_invalido` (0, negativo ou
    não número) e `sem_estoque` — os três com `item` = nome do produto;
    `entrega_indisponivel` (método que a unidade não oferece, área que não
    cobre, taxa torta no banco); `valor_alto` (1 milhão ou mais).
- **`montarPix({chave, recebedor, cidade, valor, identificador})`**
  (`brcode.ts`) → `{ok: true, codigo}` ou `{ok: false, motivo}`. QR estático
  do Banco Central, campo a campo como na seção "Formatos" da ficha (00, 26
  com `br.gov.bcb.pix` e a chave, 52, 53 `986`, 54, 58 `BR`, 59, 60, 62/05,
  63 CRC16-CCITT). O mesmo pedido dá sempre o mesmo código.
  - Valor com ponto e 2 casas (1234.5 → `1234.50`), de 0,01 a 999.999,99.
  - Recebedor (até 25) e cidade (até 15): sem acento, só letras, números,
    espaço, ponto e hífen (emoji e símbolo saem), espaços repetidos viram um.
  - Identificador: maiúsculas, só A-Z e 0-9, até 25; vazio vira `***`.
  - A chave vai como a L20 gravou; vazia, com espaço ou acento, ou com mais
    de 77 caracteres é recusada.
  - Motivos: `chave_invalida`, `recebedor_invalido`, `cidade_invalida`,
    `valor_invalido`.
  - O CRC é conferido no teste contra o exemplo de QR estático do Manual de
    Padrões para Iniciação do Pix (1D3D) e o valor de checagem do catálogo
    de CRC (29B1).

### Onde a loja recebe (L20 — servidor pronto em 14/12/2026, sem tela)

- **`stores/{id}/recebimento/pix`** — `tipo` (`cpf`, `cnpj`, `email`,
  `celular`, `aleatoria`), `chave`, `recebedor`, `cidade`, `whatsapp` (só
  dígitos, com 55), `liberado`, `liberadoPor` (uid do superadmin, ou `null`
  depois de uma troca), `liberadoEm`, `atualizadoEm`. Lido só pelo dono/sócio
  e pelo superadmin; gravado só pelas funções (regra).
- **`stores/{id}.recebePix`** (público) — `true` só com o recebimento
  liberado. O dono não altera (regra). A chave nunca vai para o documento
  público nem para o log.
- **`guardarPixDaLoja({storeId, tipo, chave, recebedor, cidade, whatsapp})`
  → `{liberado}`** — só dono ou sócio (nem o superadmin informa pela loja).
  Formato: CPF e CNPJ com dígito verificador (máscara sai); e-mail até 77;
  celular vira `+55DD9XXXXXXXX` (com ou sem DDI); aleatória é UUID (em
  minúsculas); WhatsApp sem DDI ganha o 55 (fixo vale); recebedor até 25 e
  cidade até 15 letras, espaços repetidos viram um. Trocar o tipo, a chave
  ou o recebedor de loja liberada grava `liberado: false` e
  `recebePix: false`; mudar só WhatsApp ou cidade mantém a liberação.
- **`liberarRecebimento({storeId, liberar})` → `{liberado}`** — só
  superadmin. Liberar sem chave → `sem_chave`. Grava `liberado`,
  `liberadoPor`, `liberadoEm` no Pix e `recebePix` na loja, na mesma
  transação. Desligar loja sem chave só garante `recebePix: false`.
- **Motivos de recusa** (em `details.motivo`): `sem_login`, `loja_invalida`,
  `loja_nao_existe`, `so_dono`, `so_plataforma`, `tipo_invalido`,
  `chave_invalida`, `recebedor_invalido`, `cidade_invalida`,
  `whatsapp_invalido`, `pedido_invalido`, `sem_chave`, `falha_temporaria`.
- Código: `functions/src/recebimento/` (regra pura em `pix.ts`, casos em
  `recebimento.ts`, banco em `firestore_recebimento.ts`).
- **Falta:** `criarPedido` (L22, junta a L20 com a conta e o código Pix da
  L21, acima), as telas "Receber por Pix" e "Liberar" (L23). Nada publicado:
  para valer no ar, `firebase deploy --only functions,firestore:rules` (só o
  dono).
