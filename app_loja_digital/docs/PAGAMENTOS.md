# Pagamentos — estratégia e configuração

Status: v1 — 2026-07-16 · atualizado em 2026-12-22 (L22: `criarPedido` no servidor, sem tela)

> **Hoje (L34, 16/12/2026):** a loja não cobra pelo site. A compra termina
> no WhatsApp da unidade (seção "Sem pagamento no site", abaixo). Cartão,
> Mercado Pago e Asaas ficam desligados; o primeiro pagamento dentro da loja
> será o Pix direto (L22 a L28).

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

> Observação (L34, 16/12/2026): o pagamento simulado do checkout saiu. O
> app não cria pedido nem baixa estoque; a compra vai pelo WhatsApp da loja.
> `PaymentService`, `PaymentManager` e as telas de cartão continuam no código,
> sem entrada no Perfil (`kPagamentoNoSite = false`).

## Sem pagamento no site: a compra termina no WhatsApp (L34 — 16/12/2026)

Ficha: `_hub/fichas/LOJA-armarinhos-da-ju.md` (textos decididos lá).

- **Tela "Entrega"** (`lib/screens/checkout/`): endereço, forma de receber
  (e dia preferido na entrega da loja), resumo com itens, entrega e total.
  Não há "Forma de pagamento" nem taxa da plataforma: sem pagamento no site
  não há taxa, mesmo que a loja a repasse ao cliente. Itens + entrega =
  total, na tela e na mensagem (conta em centavos).
- **Fim:** "O pagamento pelo site ainda não está ligado nesta loja." ·
  "Seu carrinho fica guardado." · botão "Enviar pedido pelo WhatsApp", só se
  a unidade dos itens tem número (telefone da unidade com 10 dígitos ou mais;
  sem o 55, ganha o 55). Sem número: só o aviso. Nunca o WhatsApp da
  InfoRizz. Loja suspensa: "Esta loja está temporariamente indisponível.",
  sem botão. O carrinho fica depois de enviar.
- **Mensagem** (`lib/models/pedido_whatsapp.dart`, funções puras):
  "Olá! Quero este pedido da <loja>:" (com "(<unidade>)" quando a loja tem
  mais de uma), uma linha por item ("2x Nome (variante) — R$ 25,00 (R$ 12,50
  cada)"), a entrega (forma e valor; em casa, o endereço e o dia preferido;
  retirada, sem o endereço do cliente), o total e "Valores a confirmar pela
  loja." Nada de CPF, e-mail ou outro dado.
- **Duas unidades:** uma mensagem e um botão por unidade, com o nome dela. A
  entrega escolhida vale para a unidade do primeiro item (a que deu as
  opções); nas outras, "Entrega: a combinar com a loja", e o total é só o dos
  itens dela.
- **Estoque:** ao abrir a tela (e quando o carrinho muda), os produtos são
  relidos no servidor (até 10 s). Item sem estoque na unidade, opção ou
  produto que sumiu: aviso de qual, e o envio fica seguro. Preço novo: aviso,
  e a mensagem sai com o preço atual. Sem rede: aviso e "Tentar de novo". O
  link fica pronto antes do toque, que abre o WhatsApp sem espera (o
  navegador bloquearia a janela aberta depois de um `await`).
- **Banco:** nada é gravado em `orders`, `counters` nem `products`. Regras:
  `orders` create `false` para todos (o pedido pago nascerá pelo servidor,
  na `criarPedido` da L22); `counters` só equipe; `products` sem o ramo do
  cliente. O cliente segue lendo os próprios pedidos e respondendo
  `deliveryChange`; cancelar e devolver estoque pela equipe continua.
- **Limite:** esse pedido não aparece no painel nem baixa o estoque sozinho;
  a loja lança "Venda no balcão" (decisão do Head, 15/12).
- **Revisão (16/12):** o estoque confere a soma das linhas iguais (produto,
  opção, unidade), com um aviso só. Duas unidades e uma sem número: "<loja>
  (<unidade>): esta unidade ainda não tem WhatsApp. Estes itens não vão no
  pedido.", e o resumo traz o total de cada pedido que sai ("Total que vai
  pelo WhatsApp"). Número: zeros da frente saem antes de contar; começando
  com "+", vai como está (de fora não ganha 55). Motoboy com valor 0 (sem
  estimativa ou com ela falhando) é "a calcular", na tela e na mensagem, e
  não soma no total; "Grátis" só para valor zero de outra forma de entrega.
  As rotas `/payment_methods` e `/add_card` levam ao início enquanto
  `kPagamentoNoSite` é `false`.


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
  `recebePix: false`; mudar só WhatsApp ou cidade mantém a liberação (ou a
  suspensão, com quem decidiu).
- **`liberarRecebimento({storeId, liberar, conferido})` → `{liberado}`** —
  só superadmin. Para liberar, `conferido: {tipo, chave, recebedor}` é o Pix
  que a pessoa olhou; se a loja trocou no meio → `chave_mudou`; sem ele →
  `pedido_invalido`. Suspender não precisa. Liberar sem chave → `sem_chave`. Grava `liberado`,
  `liberadoPor`, `liberadoEm` no Pix e `recebePix` na loja, na mesma
  transação. Desligar loja sem chave só garante `recebePix: false`.
- **Motivos de recusa** (em `details.motivo`): `sem_login`, `loja_invalida`,
  `loja_nao_existe`, `so_dono`, `so_plataforma`, `tipo_invalido`,
  `chave_invalida`, `recebedor_invalido`, `cidade_invalida`,
  `whatsapp_invalido`, `pedido_invalido`, `sem_chave`, `chave_mudou`,
  `falha_temporaria`.
- Código: `functions/src/recebimento/` (regra pura em `pix.ts`, casos em
  `recebimento.ts`, banco em `firestore_recebimento.ts`).
- **Telas:** "Receber por Pix" e "Liberar recebimento…" (L23, 31/12). O
  servidor vai ao ar **antes** do site e do painel. Nada publicado:
  para valer no ar, `firebase deploy --only functions,firestore:rules` (só o
  dono).

### O pedido nasce no servidor (L22 — `criarPedido`, 22/12/2026, sem tela)

Código em `functions/src/pedido/criar_pedido.ts` (conferência e decisão
puras) e `firestore_pedidos.ts` (banco). Junta a L20 (Pix da loja) com a
conta e o código Pix da L21. Nada publicado; o site passa a chamar na L24.

- **`criarPedido({storeId, itens[{pid, size, quantity, locationId}],
  endereco, entrega{method, zoneId, preferredDate}, totalEsperado,
  chaveDaTentativa})` → `{orderId, total}`.** `endereco` no formato de
  `Address.toMap` (`street`, `number`, `complement`, `district`, `zipCode`,
  `city`, `state`), obrigatório fora da retirada (rua, bairro, cidade e UF).
  `preferredDate` em texto ISO ou milissegundos. `chaveDaTentativa`: 8 a 100
  letras, números, `_` ou `-`, uma por tentativa de compra. Até 50 linhas;
  todas da mesma unidade (sem `locationId` = `principal`).
- **Numa transação** (lê tudo antes de gravar): a marca da tentativa, a loja,
  `recebimento/pix`, `customers/{uid}` (L30), `counters/ordercounter`
  (ausente = 0), `locations/{id}` (ausente só vale para `principal`, a
  unidade virtual), as `deliveryZones`, os produtos e os pedidos do cliente
  com `status: 4` (até 4). Grava, nesta ordem: o `sizes` de cada produto
  (estoque da unidade baixado; formato antigo vira `stockByLocation`, como o
  app), `mudanca {id, motivo: 'venda_site'}` (id novo por tentativa: a
  história do estoque da L38 conta como venda do site, não correção) e
  `updatedAt`; o contador +1; `orders/{n}` com **create**; a marca
  `pedidoTentativas/{sha256(uid + chave)}` (`uid`, `orderId`, `total`, `em`)
  com **create**. Contador atrasado com `orders/{n}` já existente não
  sobrescreve: a transação falha (`falha_temporaria`).
- **O pedido:** os campos que `Order.fromDocument` já lê (`items` da conta,
  `price`, `productsPrice`, `deliveryPrice`, `serviceFee` 0, `platformFee` 0,
  `user`, `address` — `{}` na retirada sem endereço —, `status: 4`,
  `payment: 'Pix direto para a loja'`, `locationId`, `shipping` com `method`,
  `zoneId` da área usada e `preferredDate`, `date` do servidor), mais
  `cliente {nome}` (o `name` do cadastro na loja) e o mapa `pagamento`:
  `forma: 'pix_loja'`, `situacao: 'aguardando'`, `valor`, `venceEm`
  (criação + 24 h), `identificador` (`LOJAJU41`: o endereço da loja em
  maiúsculas sem `_`/`-` e o número, até 25 — endereço longo é cortado,
  nunca o número; é o mesmo do código Pix), `copiaECola`, `recebedor`,
  `whatsappDaLoja`, `chaveDaTentativa`.
- **Loja suspensa:** além de `active`, a assinatura é conferida pelas datas,
  como `Subscription.statusAt` do app: cobertura (`trialEndsAt`, ou
  `startedAt` + 90 dias, ou `paidUntil` se maior) + 5 dias de carência
  passou → `loja_nao_recebe`, mesmo com `active: true`.
- **Estoque:** baixa só no primeiro tamanho com o nome escolhido (o que a
  conta cobrou); nome repetido no cadastro não perde estoque.
  `preferredDate` fora de 2000–2100 é `pedido_invalido`.
- **Entrega própria com `zoneId`:** só aquela área vale (o cliente viu a
  taxa dela); a conta confere se está ativa, é da unidade e cobre o bairro
  ou a cidade. Sem `zoneId`, vale a primeira que cobre, e o id dela é gravado.
- **A mesma tentativa:** a mesma chave do mesmo uid devolve o pedido já
  criado, sem ler mais nada (vale mesmo se a loja deixou de receber depois).
  A mesma chave de outra conta é outra tentativa. A coleção
  `pedidoTentativas` não tem regra: só o servidor lê e grava.
- **Recusas** (em `details.motivo`; `details.item` no nome do produto,
  `details.total` no total novo): `sem_login`; `loja_invalida`;
  `pedido_invalido` (forma torta); `pedido_vazio`; `endereco_invalido`;
  `sem_cadastro` (não entrou na loja); `loja_nao_recebe` (loja inexistente,
  inativa, sem `recebePix`, Pix não liberado, sem chave ou sem WhatsApp, ou
  Pix guardado que não monta o código — só o motivo vai ao log, nunca a
  chave); `unidade_invalida`; `muitos_aguardando` (3 aguardando do cliente
  na loja, `resource-exhausted`); `total_mudou` (`aborted`, diferença de
  centavo); os da conta (`quantidade_invalida`, `produto_sumiu`,
  `tamanho_sumiu`, `preco_invalido`, `sem_estoque`, `entrega_indisponivel`,
  `valor_alto`); `falha_temporaria`. Recusa não grava nada.
- **Não muda:** as regras (`orders` create continua `false`; o servidor
  grava pelo Admin SDK). A gravação do estoque dispara a história do
  estoque (L38), com o motivo `venda_site`.
