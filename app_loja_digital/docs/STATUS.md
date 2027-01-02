# 📍 STATUS DO PROJETO — Plataforma Inforizz de Lojas

> **Leia este arquivo primeiro ao retomar o projeto.** Ele diz onde paramos,
> o que já funciona, o que falta e o que só você (Giovanni) precisa fazer.
> Detalhe técnico completo e checklist por fase: [ARQUITETURA_SAAS.md](ARQUITETURA_SAAS.md).

**Última atualização:** 2027-01-01
**Fase atual:** ✅ Fase A (fundação, multi-lojas, equipe, entrega) · ✅ painel-mestre v0, avisos, atendimento v1 · ⏭️ próxima: Blaze + Mercado Pago (Fase B) e a loja-exemplo Inforizz
**Checklist da 1ª versão publicável:** ARQUITETURA_SAAS.md → "CHECKLIST DA 1ª VERSÃO PUBLICÁVEL (v1)".
**Rumo (03/12):** `_hub/fichas/LOJA-plataforma-e-A2.md` — o lojista cria a loja sozinho (M1, 31/01/2027) e a loja aparece no A2 depois de aprovada (M2, 15/03/2027).

### Rodada 2027-01-01 — "Giro do estoque": três gráficos (tarefa L40, Opus)

- Perfil → **Giro do estoque** (dono e quem tem a permissão de estoque), com
  os últimos 6 meses. Três abas:
  - **Entrou e saiu:** colunas por mês; a perda escrita embaixo.
  - **O que gira:** os 10 mais vendidos do mês escolhido e os **Parados**
    (já tinham estoque há 60 dias e não venderam desde então; primeiro o que
    tem mais dinheiro parado).
  - **Quanto vale:** o valor de hoje, pelo preço de venda, e o do fim de
    cada mês (o de hoje menos o que mudou nos meses seguintes).
- Tocar na coluna ou no ponto mostra o número, e a mesma informação está em
  lista embaixo (leitor de tela).
- **Sem história:** "Os gráficos começam a contar em <data>". Mês de antes do
  começo não aparece; mês sem movimento aparece com zero. Com menos de 60
  dias de história, "Parados" diz a partir de quando vale.
- **Limites conhecidos:** soma a loja inteira, não por unidade (o servidor
  guarda o mês sem a unidade). Venda cancelada ainda conta como
  venda em "Parados". Logo após uma venda, os meses passados
  podem sair errados por alguns segundos, até o servidor somar: "Atualizar"
  acerta.
- Contas em `lib/models/giro_do_estoque.dart` (sem Firebase); leitura em
  `lib/services/giro_firestore.dart`, sempre do servidor (também os produtos: o
  catálogo do aparelho pode estar velho) e sem índice composto;
  telas em `lib/screens/giro/`. Pacote novo: `fl_chart` 1.3.2.
- **Só tem número depois de publicar o servidor** (funções e regras da L38).
  Regras não mudaram nesta tarefa.
- Conferido na web em 360 px contra o emulador (01/01), com dados de teste:
  as três abas e o número ao tocar. Com a loja de verdade, falta ver.
- Portão (01/01): app 625/625, regras 180/180, analyze sem aviso novo.

### Rodada 2027-01-01 — Storage: só foto, até 5 MB, por quem tem permissão (tarefa L51, agente)

- **`storage.rules` por pasta.** Antes, qualquer pessoa da equipe gravava
  qualquer arquivo, de qualquer tamanho, em qualquer pasta da loja. Agora
  gravar (criar ou trocar) exige `image/*` e até 5 MB, e a permissão da
  pasta — a mesma do Firestore: `products/` → `productsCreate` ou
  `productsEdit`; `home/` → `home`; `locations/{unidade}/` → `locations`, na
  unidade em que trabalha (`locationIds` vazio = todas). Dono/sócio
  (`masters`) pode nas três. Outra pasta da loja: ninguém.
- **Apagar** segue a mesma permissão, sem olhar tipo e tamanho (a foto velha
  de outro formato ainda sai).
- **Não mudou:** leitura pública; caminhos antigos só de leitura; o app
  (já manda `image/jpeg` de ~0,3 MB). Superadmin continua sem gravar foto.
- As regras leem 2 documentos do Firestore por pedido (loja e funcionário),
  o limite do Storage.
- **`npm test` em `test_rules/`** sobe Firestore e Storage e roda um arquivo
  por vez (`--test-concurrency=1`: os dois limpam o mesmo emulador). O
  `checar.mjs` confere também a porta 9199. Teste novo:
  `test_rules/armazenamento.test.mjs` (34 casos; 14 falham com a regra antiga).
- **Publicar:** a esteira `servidor.yml` já publica `storage` junto com
  funções e `firestore:rules` na tag — só com o "pode subir" do dono. Nada
  publicado nesta rodada.
- Portão (01/01): regras 179/179.

### Rodada 2026-12-31 — salvar produto sem perder venda nem digitação (tarefas L48 e L49, Opus)

- **Editar não regrava o estoque:** `Product.save` junta a edição com o que
  está no banco, numa transação (`lib/models/juntar_tamanhos.dart`). Mudou o
  estoque na tela? Soma a diferença; se o resultado ficou diferente do
  digitado, a tela diz quanto ficou. Número de planilha é contagem: vale ele.
- **Só grava o campo que mudou:** não desfaz o que outra pessoa gravou nem
  traz de volta produto excluído.
- **Falhou, avisa:** a frase aparece acima do "Salvar", o botão volta e o que
  foi digitado fica. Salvar de novo não repete o produto, não soma em dobro
  e não sobe a mesma foto outra vez. As fotos sobem antes; o produto é
  gravado de uma vez.
- **Campo novo `edicoes`** no produto: ids das últimas 10 edições do
  cadastro, para reconhecer uma tentativa que gravou sem responder.
- **Salvar produto agora exige internet** (transação não entra em fila).
- **Regras mudaram** (`edicoes` para quem só mexe no estoque): publicar as
  regras antes do site.
- Banco trocável em teste: `lib/services/banco_do_produto.dart`. Testes:
  `test/salvar_produto_test.dart`.
- Portão (31/12): app 587/587, regras 143/143, analyze sem aviso novo.

### Rodada 2026-12-31 — telas "Receber por Pix" e "Liberar recebimento" (tarefa L23, Opus)

- **Perfil do dono e do sócio → "Receber por Pix"**
  (`lib/screens/recebimento/`): tipo, chave, recebedor, cidade e WhatsApp;
  salva pela função; mostra aguardando, liberado em DD/MM ou suspenso.
  Funcionário não vê o item. Trocar tipo, chave ou recebedor avisa que as
  vendas param até nova liberação.
- **Painel-mestre:** coluna "Pix" e, no menu, "Liberar recebimento…" (mostra
  o Pix para conferir) e "Suspender recebimento"
  (`lib/admin/liberar_recebimento.dart`).
- **Só libera o que foi conferido:** o painel manda o Pix que estava na tela
  e o servidor recusa se a loja trocou no meio (`chave_mudou`). Com o diálogo
  aberto, a troca aparece e pede nova conferência.
- **Só vale o que o servidor confirmou:** o cache do aparelho é ignorado
  nestas telas; sem rede por 12 s, avisa, e se acerta quando a rede volta.
- Campo não editado acompanha a troca feita por um sócio em outro aparelho.
- Loja suspensa que regrava o mesmo Pix continua suspensa (antes virava
  "aguardando").
- **Antes do site e do painel:** publicar as funções (`liberarRecebimento`
  mudou). Contrato em `docs/PAGAMENTOS.md`.
- Testes: `test/receber_por_pix_test.dart`, `functions/test/recebimento.test.ts`.
- Portão (31/12): app 563/563, funções 289/289, analyze sem aviso novo.

### Rodada 2026-12-29 — painel: Pix primeiro, confirmar pagamento e cancelar com estoque (tarefa L25, Opus)

- **Filtro e ordem:** "Aguardando pagamento" entra no filtro padrão e é o
  primeiro chip; a lista põe o status 4 no topo, e dentro dele quem avisou
  "Já paguei" primeiro (`compararNoPainel`, `lib/models/acoes_do_pedido.dart`).
- **Cartão do Pix** (`lib/screens/admin_orders/pagamento_no_painel.dart`):
  valor, cliente, identificador, "vence em 3 h" / "prazo vencido" e a hora
  do aviso do cliente.
- **"Confirmar pagamento"** (só no Pix aguardando): "Confira no seu banco:
  R$ X · identificador · cliente" com a caixa "Conferi que o valor caiu";
  transação confere status 4 e situação "aguardando" e grava `status: 1`,
  `pagamento.situacao: 'confirmado'`, `confirmadoPor`, `confirmadoEm`
  (servidor). O segundo funcionário vê "Este pagamento já foi confirmado."
  "Avançar" some no Pix aguardando; pedido 4 antigo sem `pagamento` segue
  com "Avançar" como antes.
- **"Cancelar"** pede confirmação e, numa transação só, grava o status e
  devolve o estoque de todos os itens (um produto, uma gravação, com
  `mudanca` motivo `cancelamento` para a história do estoque); produto ou
  tamanho apagado é pulado. O `Order.cancel` antigo (status primeiro, estoque
  item a item depois) saiu.
- **Soma do mês** (relatórios) não conta o status 4.
- Erro numa ação do painel mostra a frase e não deixa o cartão girando.
- **Atenção:** devolver estoque exige, como antes, a permissão de estoque
  ou de editar produto (regra de `products`). Funcionário só com "pedidos"
  vê "Para cancelar, é preciso a permissão de estoque. Peça ao dono da
  loja." e nada muda (antes cancelava sem devolver o estoque). Os perfis de
  fábrica (funcionário e gerente) já têm estoque.
- **Regra nova** (`firestore.rules`, `pagamentoHonesto`): no `pagamento` a
  equipe só confirma, saindo de "aguardando" (4 para 1), com o próprio uid e a
  hora do servidor; o mapa não é apagado, desfeito nem refeito. Pix
  aguardando só sai do 4 confirmado ou cancelado. Cancelado não volta.
- **Segunda revisão (31/12):** "Avançar" e "Recuar" também viraram transação
  (`AcoesDoPedido.mudarStatus`): se o pedido mudou em outra tela, avisam e não
  gravam; antes um cancelado podia voltar e devolver o estoque duas vezes. Sem
  internet, avançar agora avisa em vez de guardar para depois. A frase da
  recusa sai certa também na web. "Pedidos do cliente" recarrega depois de
  cada ação. O cartão segue o pedido quando a lista muda de ordem.
- O prazo no cartão se refaz a cada minuto com o painel aberto.
- **Antes do site novo:** publicar a regra nova junto com a da L28.
- O cabeçalho do cartão e as listas de envio cabem em 360 px.
- Portão (31/12): app 539/539, regras 143/143, analyze sem aviso novo.
- Testes: `test/painel_pix_test.dart`. Falta ver na web: duas abas confirmando
  o mesmo Pix.

### Rodada 2026-12-29 — "Meus pedidos" mostra o pagamento e "Já paguei" (tarefa L28, Opus)

- **Meus pedidos:** pedido com `pagamento` no status 4 mostra "Aguardando
  pagamento", "Pague até DD/MM às HH:MM" (ou "Prazo vencido") e "Ver como
  pagar", que abre a tela da L24; confirmado mostra "Pagamento confirmado";
  cancelado e pedido antigo sem `pagamento` ficam como antes
  (`lib/screens/pagamento_pix/pagamento_no_pedido.dart`).
- **"Já paguei"** na tela de pagamento grava `pagamento.clienteAvisouEm`
  (hora do servidor) e vira "Você avisou a loja em DD/MM HH:MM"; sem rede,
  avisa e deixa tentar de novo. Some com o pedido confirmado, cancelado ou
  fora do status 4.
- **Regra nova** (`firestore.rules`, pedidos): o dono do pedido grava só
  `pagamento.clienteAvisouEm`, uma vez, igual a `request.time`, com o
  pedido no status 4 e o pagamento aguardando. Testes de regra 135/135.
- **Antes do app novo ir ao ar:** publicar esta regra (senão o "Já paguei"
  dá "não deu para avisar"). Testes: `test/pagamento_meus_pedidos_test.dart`.

### Rodada 2026-12-29 — checkout pelo servidor e "Falta o pagamento" (tarefa L24, Opus)

- **Loja com Pix liberado** (`stores/{id}.recebePix`, lido em
  `StoreAccount.recebePix`): a tela Entrega mostra "Pix direto para a loja"
  e o botão "Fazer o pedido · R$ X"; o pedido nasce na `criarPedido` (L22),
  sem transação no app (`lib/services/pedido_pelo_servidor.dart`). Depois
  abre "Falta o pagamento" (`lib/screens/pagamento_pix/`): valor, prazo, QR
  (`qr_flutter`), "Copiar código Pix", recebedor, identificador e "Enviar
  comprovante pelo WhatsApp" (`wa.me`, "Pedido nº N — segue o comprovante").
- **Loja sem Pix liberado:** continua o pedido pelo WhatsApp da L34, como
  hoje. A tarefa pedia "botão desligado e 'Esta loja ainda não vende pelo
  site.'", mas foi escrita antes da L34: desligar tiraria a venda pelo
  WhatsApp das lojas no ar (AAL, Armarinhos da Ju). A frase fica pronta em
  `textoLojaNaoVendePeloSite`, sem uso. Decisão para o Head.
- Uma chave por tentativa (`TentativaDeCompra`, guardada no carrinho:
  sobrevive a sair da tela Entrega; recarregar a página perde): repetir a
  mesma compra (rede caiu, toque duplo, só trocou o dia) devolve o mesmo
  pedido; mudou carrinho, endereço, entrega ou total, chave nova. A
  entrega guardada é conferida com a lista de agora: a loja mudou a taxa,
  o carrinho passa a usar a nova e avisa, sem chamar o servidor. Conta
  trocada enquanto o pedido ia: não abre a tela nem mexe no carrinho de
  quem entrou (`fazerPedidoPix`). `total_mudou` relê os produtos e avisa "O
  valor mudou, confira."; as outras recusas mostram a frase do servidor; sem
  resposta, "Tente de novo: o mesmo pedido não é feito duas vezes".
- Várias unidades no carrinho: um pedido por vez (o da primeira unidade);
  os itens das outras ficam no carrinho. Com Pix, o motoboy entra pela taxa
  da unidade (`uberFee`), sem a estimativa por distância (o servidor cobra
  assim), com "Valor da loja para o motoboy."; unidade sem `uberFee` não
  oferece motoboy no Pix (o Pix sairia sem o frete).
- Pedido criado: os itens daquela unidade saem do carrinho; se apagar
  falhar, não é erro do pedido. Trocar de conta com "Falta o pagamento"
  aberta volta ao início. `Order` lê `pagamento` e `cliente.nome`.
- **Antes do app novo ir ao ar:** a `criarPedido` (L22) publicada. Testes:
  `test/checkout_pix_test.dart`.

### Rodada 2026-12-22 — a plataforma põe e tira Administrador de qualquer loja (tarefa L44, agente)

- **Painel-mestre (servidor):** chamável `mudarAdministrador({storeId, acao:
  'adicionar', email} | {storeId, acao: 'remover', uid})` → `{masters}`, só
  superadmin (`functions/src/equipe/`). Ficha
  `_hub/fichas/LOJA-equipe-pelo-painel.md`.
- Adicionar acha `stores/{id}/customers` pelo e-mail (minúsculas, sem
  espaços), exige `emailVerificado`, recusa conta bloqueada, quem já é sócio
  ou `staff`, loja sem dono (`masters` vazio) e a 4ª vaga. Remover tira o uid
  de `masters`; o `ownerUid` nunca sai, nem o último sócio de loja antiga
  sem `ownerUid` (`dono_nao_sai`). Quem chama não entra em `masters`.
- Tudo numa transação: loja, cadastro, `staff/{uid}`, `users/{uid}.blocked`,
  `masters` e um documento em `stores/{id}/equipeHistorico` com só `acao`,
  `alvoUid`, `porUid`, `origem: 'plataforma'` e `em` (sem e-mail e sem nome).
  Falha do banco vira `falha_temporaria`; o log leva só o código do erro.
- Ainda não publicada (só com o "pode subir" do dono). A tela é a L46; a
  regra que fecha a gravação direta do superadmin é a L45.

### Rodada 2026-12-21 — Pix direto nos textos; cartão e Mercado Pago saem (tarefa L27, Opus)

- Termos §3 e Termos do lojista (§2 "Recebimento das vendas") com o texto
  aprovado pelo dono em 14/12, em constantes que o teste confere palavra por
  palavra (`termosPedidosEPagamentos`, `termosDoLojistaPixDireto`); a §
  "Taxa de serviço por pedido" saiu e as seguintes foram renumeradas.
  Privacidade: "O pagamento é direto à loja; não guardamos dados de
  pagamento." Versão dos Termos `2026-12-21` (quem aceitou a anterior não
  aceita de novo: `temAceite` vale para qualquer versão).
- Chatbot: lojista ("Como recebo?"), interessado (como é a loja, o que
  mandar: chave Pix em vez de conta Mercado Pago), planos (sem taxa por
  pedido) e pedido esperando pagamento (a loja confirma; mande o
  comprovante). "como eu pago?" agora acha a resposta.
- Saíram: telas de cartão e de Mercado Pago, as rotas `/payment_methods`,
  `/add_card` e `/mp_connect` (endereço antigo cai na vitrine), o
  `PaymentManager`/`FakePaymentService` e os itens do Perfil. Ao entrar, o
  app apaga `users/{uid}/cards` (`cartoes_antigos.dart`; sem rede, na
  próxima). "Começar minha loja" pergunta pela chave Pix.
- Assinatura: a opção "repassar a taxa" só aparece com taxa por pedido
  (`PlatformBilling.taxaNoPixDireto`, hoje 0).
- Ficaram (fora do escopo): `payment_service.dart`, `MercadoPagoService`,
  `PlatformBilling.serviceFee` e os docs do Mercado Pago (voltam na L2). Os
  Termos do lojista §1 dizem que a mensalidade é paga por "Pix (inclusive
  Pix Automático)." (opção A, constante `formasDaMensalidade` em
  `legal_screen.dart`); **falta o sim do dono** — se ele escrever outra
  frase, troca só a constante. Cobrar a mensalidade é outra frente.
- Testes: `test/pix_direto_textos_test.dart`.

### Rodada 2026-12-21 — painel de estoque com motivo (tarefa L39, Opus)

- Perfil → Estoque: em cada variante, **Entrada** e **Venda no balcão** pedem
  a quantidade; **Mais** traz **Perda** e **Correção** (digita o número
  certo). O cartão (`CartaoDeEstoque`) substitui os botões −1/+1/+10.
- Cada mudança é uma transação (`EstoqueFirestore.mudar`) que lê o estoque
  **do banco**, soma a diferença e grava `sizes` e `mudanca {id, motivo}`
  juntos: duas pessoas mexendo juntas somam, não vale a última tela. Venda
  ou perda maior que o estoque: "Só há N em estoque.". Variante ou produto
  apagado no meio: diz e não grava. Sem rede (20 s): "Sem conexão. A
  mudança não foi gravada".
- **Desfazer** por 5 segundos grava o contrário com o mesmo motivo (o
  servidor soma com sinal, então o mês volta ao que era). Revisão: o
  desfazer guarda produto, variante e unidade da mudança e não depende do
  cartão (a lista reordena por estoque e o cartão era refeito, e o toque não
  fazia nada); a lista acha o cartão pela chave e ele não fecha ao mudar de
  lugar. Servidor sem resposta em 20 s: "Confira no Histórico se a mudança
  entrou antes de lançar de novo" (o tempo esgotado não cancela a
  transação); outros erros: "Nada mudou; tente de novo".
- **Histórico** no cartão: os últimos 30 movimentos (`stockMoves` da L38,
  pelo campo `ordem`), com motivo, quanto, variante, quem ("Você", o nome na
  equipe ou "Equipe") e quando.
- Salvar o produto grava `mudanca` (novo: `entrada`; editar: `correcao`);
  a importação grava `importacao`.
- Não mudou: o alerta de estoque baixo e "Pedir reposição".
- Fora: cancelar pedido ainda devolve o estoque sem `mudanca` (vira
  correção); entra com o painel de pedidos (L25).
- **Ainda aberto (revisão, de antes da L39):** a tela de editar produto
  grava `sizes` inteiro a partir do que carregou. Se alguém vende pelo
  painel enquanto outra pessoa edita a descrição, salvar a edição volta o
  número antigo (e o histórico mostra uma correção). Precisa de tarefa
  própria: editar produto sem regravar o estoque.
- Testes: `test/painel_de_estoque_test.dart` (20, cartão em 360 px). O
  teste de "duas ao mesmo tempo" usa um banco falso; a atomicidade é a da
  transação do Firestore.

### Rodada 2026-12-21 — história do estoque no servidor (tarefa L38, Opus)

- Função nova `registrarEstoque` (gatilho em
  `stores/{id}/products/{pid}`, `functions/src/estoque/`): compara o produto
  antes e depois, por variante e unidade, e grava um documento por número
  que mudou em `stockMoves/{evento}-{n}` (`productId`, `nome`, `variante`,
  `locationId`, `antes`, `depois`, `delta`, `motivo`, `por`, `em` e `ordem` =
  "<produto>|<hora ISO>|<id>", para o histórico de um produto sem índice
  composto) e soma o mês de São Paulo em `stockMonths/{aaaa-mm}` (`entrou`,
  `vendeu`, `perdeu`, `variacaoDoValorEmCentavos`) e em
  `stockMonths/{aaaa-mm}/produtos/{pid}` (`nome`, `entrou`, `vendeu`,
  `perdeu`). Revisão: valor em centavos inteiros (a soma em reais virava
  dízima) e um documento por produto (um mapa no mês estouraria com milhares
  de produtos).
- Motivo: o app grava `mudanca {id, motivo}` junto com `sizes` (a partir da
  L39). Sem `mudanca`, com motivo desconhecido ou o mesmo `id` de antes:
  `correcao`. Produto novo sem `mudanca`: `entrada`. Excluir (`deleted` ou
  apagar): `produto_excluido`, fora das somas, só baixa o valor; voltar da
  lixeira: `produto_restaurado`.
- Somas: `entrada` em `entrou`; só `venda_balcao` e `venda_site` em
  `vendeu`, e `cancelamento` desconta; `perda` em `perdeu`. As três têm
  sinal: o "Desfazer" do painel grava o mesmo motivo ao contrário e a soma
  volta. `importacao` só soma o que entrou.
  Correção não soma. Mudança só de preço muda o valor, sem movimento.
  Variante renomeada na mesma posição não vira saída e entrada (só quando o
  número de variantes é o mesmo).
- Conferido no emulador de funções (21/12): criar, vender, dar entrada,
  mudar preço, corrigir e excluir deram 5 movimentos, o mês com 15 entradas
  e 3 vendas, e o valor de volta a zero.
- Ainda aberto (revisão, leve): numa importação grande todas as gravações
  disputam o documento do mês; o Firebase repete e nada se perde, mas
  demora e gasta mais execuções.
- Uma vez por evento: a marca `stockEventos/{id do evento}` entra na mesma
  transação; `retry: true` refaz o que falhou sem contar duas vezes.
- `por` = uid de quem gravou, vindo do evento (ou o tipo, sem uid).
- Regras: `stockMoves` e `stockMonths` lidos pelo dono e por quem tem
  `stock`; ninguém grava. `stockEventos`: ninguém. Quem tem `stock` passa a
  poder gravar `mudanca`.
- Só conta do dia em que a função for ao ar; o passado não é refeito.
- **Publicar (dono):** funções e regras. Sem as regras novas, o painel de
  estoque da L39 não consegue gravar `mudanca` pela permissão de estoque.
- Testes: `functions/test/estoque.test.ts`; regras em
  `test_rules/regras.test.mjs` ("história do estoque (L38)").

### Rodada 2026-12-20 — dados da loja no rodapé (tarefa L41, Opus)

- Perfil → **Dados da loja** (só o dono; também é o 4º item dos Primeiros
  passos): CPF ou CNPJ, nome ou razão social, endereço pelo CEP e e-mail ou
  telefone. Aviso fixo: "Estes dados aparecem no site para quem compra."
- Grava `stores/{id}.vendedor` = `{tipo, documento, nome, endereco, contato}`
  (público; a regra de update do dono já permitia, nada mudou nas regras).
- Confere os dígitos do CPF e do CNPJ, inclusive o CNPJ com letras
  (`Br.isValidCnpj`, `CnpjFormatter`). Trocar de CPF para CNPJ limpa o número.
- Rodapé da página inicial (`RodapeDaLoja`): nome, documento, endereço e
  contato; sem os dados ou com documento inválido, não aparece.
- Fora: consultar a Receita, nota fiscal, exigir os dados para o Pix (L23).
- Testes: `test/dados_da_loja_test.dart`.

### Rodada 2026-12-20 — Equipe explica como pôr alguém (tarefa L43, Opus)

- Perfil → Equipe: no lugar do aviso curto, os três passos (mandar o endereço da loja,
  a pessoa entra e toca em "Entrar", digitar o e-mail dela) e **Copiar endereço**.
  O campo diz "E-mail da pessoa". A regra não mudou: precisa ter entrado na loja com o
  e-mail confirmado.
- O endereço copiado (aqui e no "Clientes" vazio) é o do site aberto
  (`lib/core/endereco_da_loja.dart`): `lojas.inforizz.com` só funciona depois do DNS.
  Fora do site, continua o domínio da plataforma. Testes:
  `test/endereco_e_equipe_test.dart` (4).
### Rodada 2026-12-20 — importar planilha sem duplicar, com fotos (tarefa L37, Opus)

- Depois de ler o arquivo, **Confira as colunas**: cada coluna com o primeiro valor dela
  e o palpite (Nome, Preço, Estoque, Código, Categoria, Descrição, Variante, Link da
  foto, Agrupa variantes ou Ignorar), trocável; a planilha é lida de novo na hora.
  Escolher a aba quando o .xlsx tem mais de uma.
- **Juntar fotos**: várias JPG ou PNG de uma vez, ligadas pelo nome do arquivo ao
  código ou ao nome do produto (sem acento; hífen e sublinhado valem espaço;
  `-2`, `_2`, ` (2)` no fim = mais uma foto do mesmo). As que não acham produto
  ficam numa lista para ligar à mão ou tirar.
- **Prévia** antes de gravar: novos, atualiza e com problema (linha sem nome ou
  preço, passa do limite do plano, sem permissão de criar ou editar, produto repetido
  na planilha). Nada é gravado antes de **Importar**.
- Produto igual = mesmo código; sem código igual, mesmo nome e (se a planilha trouxe)
  a mesma categoria. Produto com outro código não serve. Excluído não volta.
  **Célula vazia não apaga**: descrição, categoria e estoque vazios ficam como estão;
  variante que não está na planilha fica; o estoque vai só para a unidade escolhida.
- Erro num produto não para os outros. No fim: "X novos, Y atualizados, Z com
  problema", a lista dos que faltaram e **Tentar os que faltaram** (planeja de novo:
  o que entrou pela metade vira "atualiza"). Sair no meio avisa; importar de novo
  completa.
- Foto repetida não entra de novo: cada foto importada deixa uma marca no produto
  (`fotosImportadas`, gravada só depois de a foto subir).
- Cadastro: campo **Código** (avisa se outro produto já usa) e **Galeria (várias de
  uma vez)**. Campo novo no produto: `codigo`.
- Lógica sem Firebase em `lib/models/importacao_do_catalogo.dart`; gravação em
  `lib/services/gravador_do_catalogo.dart`; partes da tela em
  `lib/screens/import_catalog/components/`. Testes:
  `test/importacao_do_catalogo_test.dart` (30). Regras: nada mudou.

### Rodada 2026-12-19 — tela "Clientes": a loja vê só os dela (tarefa L33, Opus)

- Perfil → Administração → **Clientes**, para o dono e para quem tem a permissão nova
  **Ver clientes** (`Perm.customers`, chave `customers` que a regra da L30 já lia).
  Desligada de fábrica, inclusive para o gerente; quem já é da equipe não ganha.
- Lista de `stores/{id}/customers` por `lastSeenAt`, da mais recente, de 30 em 30
  (um campo só: sem índice); total no topo por `count()`. Foto, nome (ou o e-mail),
  "cliente desde" e "última visita".
- Busca pelo começo do nome, de uma palavra dele ou do e-mail, sem acento e sem
  maiúscula. Ela traz os clientes que faltam (até 500) e filtra no aparelho.
- Tocar abre os pedidos da pessoa nesta loja (`orders` com `user` igual; ordena no
  aparelho). Sem "Gerenciar pedidos": aviso, não erro.
- Vazia: "Ninguém entrou na loja ainda. Divulgue o endereço:" e **Copiar endereço**
  (`https://lojas.inforizz.com/<loja>`). Sem rede: aviso e "Tentar de novo". Permissão
  tirada com a tela aberta: a lista some e aparece o aviso.
- Lógica sem Firebase em `lib/models/clientes_da_loja.dart`; Firestore em
  `lib/services/clientes_firestore.dart`; telas em `lib/screens/clientes/`.
  Testes: `test/clientes_test.dart` (15). Regras: nada mudou.

### Rodada 2026-12-16 — a compra termina no WhatsApp da loja (tarefa L34, Opus)
- **Tela "Entrega"** (antes "Pagamento"): endereço, como receber (e o dia
  preferido na entrega da loja) e o resumo com itens, entrega e total. Saiu
  "Forma de pagamento" e a taxa da plataforma (sem pagamento no site não há
  taxa): itens + entrega = total, na tela e na mensagem. O botão do endereço
  virou "Escolher a entrega".
- **Fim:** os textos da ficha ("O pagamento pelo site ainda não está ligado
  nesta loja." · "Seu carrinho fica guardado.") e "Enviar pedido pelo
  WhatsApp", para o número da unidade dos itens (telefone da unidade com 10
  dígitos ou mais; sem o 55, ganha o 55). Sem número: só o aviso, sem botão.
  Nunca o WhatsApp da InfoRizz. Loja suspensa: "Esta loja está
  temporariamente indisponível.", sem botão. O carrinho fica.
- **Mensagem** (funções puras em `lib/models/pedido_whatsapp.dart`): "Olá!
  Quero este pedido da <loja>:", uma linha por item ("2x Nome (variante) —
  R$ 25,00 (R$ 12,50 cada)"), entrega (forma e valor; em casa, endereço e dia
  preferido; retirada sem endereço), total e "Valores a confirmar pela loja."
- **Duas unidades:** uma mensagem e um botão por unidade, com o nome dela; a
  entrega escolhida vale para a do primeiro item, nas outras "Entrega: a
  combinar com a loja" e o total só dos itens dela.
- **Estoque:** antes de mostrar o botão, relê os produtos no servidor (até
  10 s). Sem estoque, opção ou produto que sumiu: aviso de qual e o envio fica
  seguro. Preço novo: aviso, e a mensagem sai com o atual. Sem rede: aviso e
  "Tentar de novo". O link fica pronto antes, e o toque abre o WhatsApp sem
  espera (o navegador não bloqueia a janela).
- **Saiu do app:** a transação (`CartManager.checkout`, `CheckoutException`,
  `clear`), `Order.fromCartManager`/`toMap`, `CartProduct.toOrderItemMap` e
  a taxa no `CartManager`/`PriceCard`. Cancelar e devolver estoque pela
  equipe continuam (`Order.cancel`).
- **Regras:** `orders` create `false` para todos; `counters` só equipe;
  `products` sem o ramo do cliente; `isStoreCustomer` saiu. O cliente segue
  lendo os próprios pedidos e respondendo `deliveryChange`.
- **Perfil:** "Formas de pagamento" escondido (`kPagamentoNoSite = false`; a L27 tirou de vez).
  **Atendimento:** 6 respostas ao cliente que prometiam pagar ou finalizar
  pelo site foram corrigidas (como comprar, formas de pagamento,
  parcelamento, pagamento recusado, segurança, cancelar).
- Esse pedido não aparece no painel nem baixa o estoque sozinho: a loja lança
  "Venda no balcão" (Head, 15/12). Testes: 317 do Flutter (eram 281) e 115
  das regras no emulador (eram 105). **Nada publicado**: as regras sobem
  junto com o app.
- **Revisão (16/12):** linhas iguais (produto, opção, unidade) somam antes de
  conferir o estoque, com um aviso só; dois toques seguidos em "Adicionar ao
  carrinho" com rede lenta somam na linha que está nascendo (gravação que
  falha tira a linha da tela; o carrinho grava por `LinhasDoCarrinho`).
  Duas unidades com uma sem número: "<loja> (<unidade>): esta unidade ainda
  não tem WhatsApp. Estes itens não vão no pedido.", e o resumo mostra o
  total de cada pedido que sai. Só a conferência da vez troca os produtos do
  carrinho. WhatsApp: zeros da frente saem antes de contar; com "+" vai como
  está (de fora não ganha 55). Motoboy com valor 0 é "a calcular" (tela e
  mensagem) e não soma no total. `/payment_methods` e `/add_card` vão para o
  início com o pagamento desligado (a L27 tirou as rotas).
- **Revisão 2 (16/12):** loja sem Aparência salva mostra o próprio nome
  (`stores/{id}.name`) no topo, no menu e na aba; "Loja Digital" só sem
  nome nenhum, e vazio enquanto carrega (não pisca). A Aparência continua
  mandando e só grava o nome se alguém o digitou (nunca "Loja Digital"; esse
  valor gravado antes por engano não vale). Item que não entrou no carrinho
  (criar a linha ou mudar a quantidade) volta na tela e mostra "Não deu para
  pôr no carrinho. Confira a internet e tente de novo.", também já no
  carrinho. "Enviar pedido pelo WhatsApp" preenchido com a cor da loja.

### Rodada 2026-12-15/16 — a planilha se entende sozinha (tarefa L36, agente)
- **`CatalogImport`** (`lib/services/catalog_import.dart`), sem tela nova
  (a tela é a L37):
  - acha o cabeçalho nas 10 primeiras linhas (título e linha vazia antes
    não atrapalham), no CSV e no .xlsx;
  - `result.columns`: um palpite por coluna (`certo`, `provavel`,
    `nenhum`), pelo nome e pelo conteúdo (dinheiro, inteiro, texto longo,
    link, número longo = código); `result.mapping` é o mapa em uso, e
    `parseFile(..., mapping:)` / `parseText(..., mapping:)` relê com o mapa
    corrigido;
  - campo novo `codigo` (SKU, código, ref, cód. barras, EAN):
    `product.codigo` e `product.variantCodes`;
  - .xlsx: `xlsxSheets` lista as abas, `parseFile(..., sheet:)` lê a
    escolhida (`result.sheets`, `result.sheet`); fotos coladas sobre as
    células vão para `product.photos` (bytes, `image/jpeg` ou `image/png`,
    linha), pela âncora do desenho;
  - `result.problems`: cada linha que não entrou, com número e motivo (sem
    preço, preço negativo ou que não é valor, sem nome); as outras entram;
  - avisos: foto "dentro da célula" (conta e explica como trocar), foto
    que não é JPG/PNG, foto fora das linhas de produto, arquivo com senha,
    arquivo quebrado, mais de 2.000 linhas (lê as 2.000 primeiras).
- Ainda não muda nada para quem usa: a tela de importar segue igual até a
  L37. Shopify, Nuvemshop, JSON e Google Planilhas leem como antes.
- Testes: `flutter test test/catalog_formats_test.dart
  test/catalog_import_test.dart` (xlsx montados por
  `test/dados/xlsx_teste.dart`).
- 16/12 (reabertura do revisor): o separador do CSV é o que aparece a mesma
  quantidade de vezes no maior número de linhas, contado fora das aspas
  (CSV do Excel em português com descrição "a, b, c" sem aspas segue lido
  com ";"; empate fica com ";"). Preço só vale se a célula inteira for um
  valor: "#DIV/0!", "3x de 29,90", "1,2,3" e "sob consulta" viram problema
  da linha, nunca R$ 0. Foto de produto ignorado entra no aviso.
- 17/12: conflito com a develop (L34) só neste arquivo; as duas rodadas
  ficaram. Nada muda no código da L36.

### Rodada 2026-12-15 — entrar com Google no site (tarefa L32, Opus)
- **"Entrar com Google"** no login, no cadastro e em "Criar minha loja",
  só no site (fora dele o botão não existe). `firebase_auth` 6 com
  `signInWithPopup` e escolha de conta; nenhum pacote novo. Botão claro com
  o "G" oficial desenhado no código (`lib/common/botao_google.dart`), 44 px.
- **Aceite antes do perfil:** o primeiro login com Google cria a conta no
  Auth, mas nada vai ao Firestore sem o aceite dos Termos (pergunta com os
  links). Recusou ou fechou: sai, e a conta que nasceu agora sem perfil é
  apagada do Auth. Página recarregada no meio: a sessão só-Google sem aceite
  sai ao abrir (loja e "Criar minha loja"), sem gravar nada. Sem rede ao ler
  o perfil: não pergunta, não apaga, frase de sem rede. Conta antiga com
  aceite de versão anterior entra como sempre.
- Depois do login vale a política da L31 (o trecho comum saiu de `signIn`
  para `_depoisDoLogin`): equipe e superadmin não viram cliente; bloqueada
  sai. O token é renovado ao entrar: a loja esperando aquele e-mail
  (`pendingOwnerEmail`) é assumida no primeiro login.
- **Excluir a conta** de quem só tem Google pede o Google de novo (a mesma
  conta; outra vira frase); fechar a janela cancela sem apagar nada. Com
  senha, continua a senha. Ordem e travas da exclusão iguais.
- Frases em português para cada recusa (`fraseDoGoogle`). O login por
  e-mail e senha não mudou. Lógica em `lib/models/entrar_com_google.dart`
  (sem Firebase); Firebase em `lib/services/autenticacao_google.dart`.
- **Revisão:** o cadastro na loja vai sem a foto do provedor (`photoUrl`
  nulo). Login que troca de conta esquece a anterior na hora e falha se a
  tela não ficar com a conta do Auth (senha e Google, em `_depoisDoLogin`).
  A restauração da sessão não desfaz um login que começou no meio. Excluir
  confere a conta antes de abrir a janela do Google.
- Testes: `flutter test` 259 verdes (50 novos, com autenticação falsa).
  Regras sem mudança. **Nada visto em navegador de verdade** (a janela do
  Google só abre no site publicado ou no `flutter run -d chrome` com o
  domínio autorizado).
- **O dono liga no console** (Authentication): provedor **Google** ligado
  (e-mail de suporte do projeto) e, em Settings → Authorized domains,
  `lojas.inforizz.com` (e o domínio do Hosting, se for outro). Sem isso o
  botão mostra "Entrar com Google ainda não está ligado" ou "não está
  liberado neste endereço".

### Rodada 2026-12-15 — entrar numa loja como cliente (tarefa L31, Opus)
- **Uma conta, um cadastro por loja:** criar conta ou entrar pela tela da
  loja cria `stores/{id}/customers/{uid}` (a equipe da loja entra sem virar
  cliente). Já logado numa loja nova, pôr no carrinho ou favoritar pergunta
  "Entrar na <loja> como <nome>?" (textos da ficha); no Perfil, o mesmo
  convite em cartão. Abrir a loja nunca cadastra sozinho. Sem rede, a frase
  aparece na pergunta e dá para tocar de novo; conta bloqueada não entra.
- Ordem das gravações: perfil `users/{uid}` → loja em `users/{uid}.lojas`
  → cadastro. Lógica em `lib/models/cadastro_na_loja.dart` (sem Firebase).
- **Carrinho e favoritos** em `customers/{uid}/cart` e `/favorites` da
  loja aberta; trocar de conta recarrega e joga fora resposta atrasada.
- **Equipe** busca por e-mail em `customers` e só aceita `emailVerificado:
  true` (o cadastro é renovado ao confirmar o e-mail e a cada visita).
- **Excluir a conta** apaga o cadastro, o carrinho e os favoritos em todas
  as lojas de `users/{uid}.lojas`. Sai `contaDeOutraLoja` ("Esta conta
  pertence a outra loja").
- **Política:** trecho do login único; versão `2026-12`.
- Testes: `flutter test` 204 verdes; `test_rules` 105 verdes (regras da
  L30, sem mudança). Nada visto em navegador. **Nada publicado** (as regras
  da L30 e este app sobem juntos).

### Rodada 2026-12-15 — cada loja tem os seus clientes (tarefa L30, Opus)
- **Regras:** cliente agora é `stores/{id}/customers/{uid}` (a própria pessoa
  cria, com o e-mail do login em minúsculas e `emailVerificado` igual ao do
  login, em loja ativa, com perfil em `users/` e conta não bloqueada); a mesma
  conta pode ser cliente de várias lojas. Leem o dono, o superadmin e o
  funcionário com a permissão nova `customers`. Carrinho e favoritos dentro
  do cliente, só da pessoa. A equipe deixa de ler `users/{uid}`;
  `users/{uid}.lojas` só a pessoa grava. Detalhe em
  [ARQUITETURA_SAAS.md](ARQUITETURA_SAAS.md) §2.5.
- O app ainda usa o modelo antigo (equipe lendo `users/`, busca por e-mail,
  carrinho em `users/{uid}/cart`): muda na L31. Por isso **nada publicado**.
- Testes: `cd test_rules && npm test`.

### Rodada 2026-12-14 — a conta do pedido e o código Pix no servidor (tarefa L21, agente)
- **Funções puras novas** em `functions/src/pedido/` (sem Firestore, sem
  callable): `calcularPedido` (`conta.ts`) refaz itens, frete e total com os
  dados do banco; `montarPix` (`brcode.ts`) monta o código Pix copia-e-cola.
  Detalhe em [PAGAMENTOS.md](PAGAMENTOS.md), seção "Pix direto".
- Ainda não muda nada para quem usa: a `criarPedido` (L22) é quem vai
  chamá-las. Nada a publicar.
- Testes: `cd functions && npm test` — 154 verdes (33 novos).

### Rodada 2026-12-14 — a loja guarda o Pix e a InfoRizz libera (tarefa L20, agente)
- **Servidor:** funções `guardarPixDaLoja` (dono ou sócio) e
  `liberarRecebimento` (só superadmin). O Pix mora em
  `stores/{id}/recebimento/pix`; a loja pública ganha só `recebePix`.
  Trocar chave ou recebedor de loja liberada desliga a liberação.
- **Regras:** `recebimento/` lido pelo dono/sócio e pelo superadmin,
  ninguém grava pelo app; o dono não altera `recebePix`.
- **Sem tela ainda** (L23). Detalhe: `PAGAMENTOS.md`, "Pix direto".
- **Nada publicado.** As regras novas não mudam nada do que já existe.

### Rodada 2026-12-12 — "Conectar ao A2" (tarefa L11, Opus)
- **Loja:** em "Publicar no A2", sem conexão aparece "Conectar ao A2";
  pedido, mostra a data; conectada, a lista de sempre e "Desconectar do A2".
- **Painel-mestre:** coluna A2 (situação e data); menu "Chave do A2…" (campo
  escondido; a chave não volta) e "Desconectar do A2".
- **Servidor:** funções `pedirConexaoA2`, `guardarChaveA2`, `desconectarA2`;
  regra: o dono não grava `a2Connection` e só loja conectada cria ou altera
  oferta. Detalhe: `A2_INTEGRACAO.md` §10.
- **Conferido em 12/12:** no Moto E com emuladores, "Conectar ao A2" gravou
  `pedido`. Pelas funções no emulador: oferta antes de conectar negada; dona
  não guarda chave; chave curta recusada com frase; superadmin guardou e a
  loja ficou conectada; oferta foi ao A2 falso com a chave; desconectar
  retirou (`withdrawn: true`) e a oferta seguinte foi negada; a chave não
  aparece no log. O diálogo do painel-mestre ficou só no teste de widget (o
  build web não rodou por falta de memória do PC).
- **Nada publicado.** Para valer no ar: `firebase deploy --only
  functions,firestore:rules --project loja-digital-ju0714` (só o dono).
  **Atenção:** com as regras novas, loja sem `a2Connection` não publica
  oferta; quem já tem chave colada à mão precisa passar pelo "Chave do A2…"
  uma vez.

### Rodada 2026-12-11 — textos dos planos: a Loja única é site (tarefa L14, Opus)

- **Textos:** a Loja única passa a ser "Sua loja num site com endereço
  próprio"; a linha "App próprio da loja: em breve, no plano com app."
  (`PlanCatalog.appProprioEmBreve`) aparece embaixo dos planos na
  Assinatura, em "Montar minha loja" e na resposta de preços do atendimento;
  o cartão de uso diz "Visitas à loja" (não mais "ao app e ao site"). As respostas para quem
  quer abrir loja (o que é, o que enviar, prazo, exemplos) e a saudação da
  plataforma não prometem mais app. Preços e limites não mudaram
  (`test/textos_dos_planos_test.dart`).
- **Fica para o dono:** os Termos (§10 "Publicação dos apps", em
  `lib/screens/legal/legal_screen.dart`) ainda dizem que a Inforizz publica
  o app da loja no Google Play e na App Store. Termo é texto jurídico com
  versão; não mudou aqui.
- **Testar no celular com os emuladores** (Moto E, sem tocar no Firebase real):
  1. `firebase emulators:start --only auth,firestore,functions,storage`
     (com Java 17, use o `firebase` 13 de `test_rules/node_modules/.bin/`;
     neste PC as funções levam ~14 s para carregar: antes, defina
     `FUNCTIONS_DISCOVERY_TIMEOUT=90`);
  2. `adb reverse tcp:8080 tcp:8080` e o mesmo para 9099, 9199 e 5001;
  3. `flutter run --dart-define=USE_EMULATORS=true --dart-define=EMULATORS_VIA_ADB=true`.
  O build de debug libera HTTP simples só para `localhost`, `127.0.0.1` e
  `10.0.2.2` (`android/app/src/debug/res/xml/rede_de_teste.xml`); o de
  release não. Com `USE_EMULATORS`, as funções (`criarLoja`) também vão ao
  emulador.
- **Conferido no Moto E (11/12), tudo no emulador:** dona entra; "Publicar
  no A2" liga um produto → a `enviarOfertaAoA2` envia a um A2 falso local
  (chave no cabeçalho, nunca no log; gravar a situação não reenvia);
  desligar envia a retirada. No navegador (site único): "Criar minha loja"
  recusa `loja_ju` (ocupado) e `admin` (reservado), cria `teste_dono` e a
  dona vê os três primeiros passos. Na Assinatura, os textos novos.
- **Limite do teste na web:** com o login no emulador, recarregar a página
  perde a sessão (acontece até na raiz, sem loja). Por isso, depois de
  criar, a loja nova pede para entrar de novo. Com o Firebase de verdade, a
  sessão fica salva no navegador; conferir no primeiro teste publicado (L9 §7).

### Rodada 2026-12-11 — o servidor envia a oferta ao A2 (tarefa L3, Opus)

- **Função nova:** `enviarOfertaAoA2` (`functions/src/a2/`), gatilho em
  `a2_offers/{id}`: criada ou alterada vai ao A2 com a chave da loja e o
  endereço do produto no site único; apagada vai como retirada. Grava
  `a2Sync {estado, erro, em, tentativas}` sem entrar em laço; rede caindo:
  5 tentativas com espera crescente; 400, 403 e 409 não repetem; loja
  desativada não envia.
- **Chave:** `platform_secrets/a2/stores/{storeId}`, regra `false` para todo
  aparelho (testada). URL do A2: `A2_OFFER_INGEST_URL` da função.
- **Nada publicado.** O que o dono configura e publica: `docs/A2_INTEGRACAO.md` §9.
  A tela ainda lê uma vez e mostra o "10" fixo: isso é a L10.

### Rodada 2026-12-10 — build e Hosting do site único (tarefa L9, Opus)

- **Build:** `dart run tool/build_web.dart plataforma` → `build/web_plataforma`,
  com `MULTI_LOJA=true`, sem `STORE_ID` e com a marca "InfoRizz Lojas"
  (`tool/web/lojas_web.dart`, `argumentosDoBuild`).
- **Hosting:** alvo `plataforma` (SPA; sem cache no carregador e no
  `main.dart.js`, então um deploy novo chega mesmo com o HTML em cache) no
  `firebase.json`, site `loja-digital-ju0714-lojas` no `.firebaserc`. A tag
  `web-plataforma-v<x>` publica pela esteira (`web.yml`, a mesma regra das lojas).
- **Nada publicado.** Os passos do dono (servidor e regras, logotipo, criar o
  site, domínio `lojas.inforizz.com` no DNS, domínio autorizado no login):
  `docs/PUBLICAR_WEB.md` §7. Os alvos `loja_ju` e `loja_gi` não mudaram.

### Rodada 2026-12-10 — "Criar minha loja" cria de verdade (tarefa L8, Opus)

- **Tela nova:** `lib/screens/start_store/criar_loja_screen.dart` (rota
  `/start_store` e o botão da página da plataforma). Etapas: conta (criar ou
  entrar, com aceite dos termos) → confirmar o e-mail ("Já confirmei",
  "Reenviar o link", "Usar outra conta") → nome e endereço (o endereço segue
  o nome até a pessoa mexer; `lib/core/sugestao_de_endereco.dart`, mesmo
  formato do servidor) → a `criarLoja` cria → abre `/<slug>#/primeiros_passos`.
- **Serviço:** `lib/services/criacao_de_loja.dart` (Auth, perfil
  `users/{uid}` com `storeId` vazio e o aceite, callable `criarLoja` em
  `southamerica-east1`). Recusa do servidor mostra a frase dele (endereço
  ocupado/reservado debaixo do campo); sem rede, frase de "sem conexão";
  nunca a mensagem técnica. Um pedido por vez (toque duplo não repete).
- **Primeiros passos:** `/primeiros_passos` (abre por link, como os
  documentos legais): produto, aparência e entrega, só para o dono.
- **WhatsApp:** o formulário antigo continua em "Prefiro que a InfoRizz monte".
- **Pacote novo:** `cloud_functions` 6.0.1 (a mesma geração do Firebase do
  app; a última versão puxava 16 pacotes para cima).
- **Para funcionar no ar falta o dono publicar** a função e as regras (L6,
  L12): `firebase deploy --only functions,firestore:rules --project loja-digital-ju0714`,
  e o site único (L9). Testes: `test/criar_loja_screen_test.dart`,
  `test/sugestao_de_endereco_test.dart`.

### Rodada 2026-12-08 (tarde) — o site abre a loja pelo endereço (tarefa L7, Fable)

- **Site único:** build web com `--dart-define=MULTI_LOJA=true`. O primeiro
  pedaço do caminho é a loja: `lojas.inforizz.com/aal` abre `stores/aal`,
  fixada no `main` antes de qualquer leitura (`Tenant.abrirPeloEndereco`).
  Regras puras em `lib/core/endereco_loja.dart`.
- **Telas internas no `#`:** `/aal#/produto/<id>` e os documentos legais
  abrem por link e ao recarregar, com a tela inicial embaixo (`pilhaInicial`);
  qualquer outro `#/...` abre na tela inicial (nunca duas). Os cartões de
  produto abrem `/produto/<id>` (`ProdutoPeloEndereco` lê o produto quando o
  link vem de fora). Andar dentro da loja não muda o endereço (como antes).
- **Sem loja:** raiz mostra a página da plataforma ("Criar minha loja" e "Ver a
  loja modelo" → `/aal`); slug inválido, loja inexistente ou `active: false`
  → "Loja não encontrada"; falha ao ler → "Tentar de novo".
  `lib/screens/plataforma/plataforma_app.dart`.
- **Sessão de outra loja:** o navegador guarda um login só para todas as lojas
  do endereço. Ao abrir, conta de outra loja (`users/{uid}.storeId`) fica de
  fora nesta loja, sem sair da dela (o login já recusava). Exceção, no login e
  ao abrir: quem é dono ou funcionário da loja aberta — é o caso de quem cria
  a própria loja pela `criarLoja` com a conta feita em outra.
- **Sem a flag, nada muda** (sites e apps por loja). Hosting e build do site
  único: L9. Testes: `test/endereco_loja_test.dart`,
  `test/plataforma_app_test.dart`.

### Rodada 2026-12-08 — conta bloqueada não se desbloqueia mais (tarefa L12, agente)
- **Regras (`users/{uid}`):** quem está com `blocked: true` não apaga mais o
  próprio perfil (apagar e recriar sem o campo desbloqueava a conta e deixava
  criar loja pela `criarLoja`). O perfil novo não pode nascer com `blocked`
  (nem `true` nem `false`): o campo é só do painel-mestre. Quem não está
  bloqueado continua apagando o próprio perfil (excluir conta).
- `test_rules`: 62 verdes (8 novos; 2 falhavam antes da regra).
- **Só vale no ar depois de publicar as regras** (pedido do dono):
  `firebase deploy --only firestore:rules --project loja-digital-ju0714`.

### Rodada 2026-12-07 — nasce o servidor: função `criarLoja` (tarefa L6, agente)
- **`functions/`** (novo): a função `criarLoja({nome, slug})` cria a loja do
  lojista — login com e-mail confirmado, endereço livre e fora dos
  reservados, uma loja por conta; nasce ativa, plano Loja única, 90 dias
  grátis, e quem criou já é o dono. Detalhe: ARQUITETURA_SAAS.md §2.6.
- Testes: `cd functions && npm install && npm test` — 38 verdes.
- **Ainda não está no ar** e o app ainda não chama (é a L8). Deploy, quando
  o dono pedir: `firebase deploy --only functions --project loja-digital-ju0714`
  (antes, `firebase login:list`).

### Rodada 2026-12-03 (tarde) — o dono não mexe mais na própria assinatura (tarefa L5, Opus)
- **Regras:** a dona (master) não grava mais `active`, `plan` nem
  `subscription` da própria loja (antes conseguia estender o próprio período
  grátis). O valor da taxa continua travado; quem paga a taxa, o nome e o
  pedido de encerramento continuam com ela. Plano, grátis e situação: só o
  painel-mestre (e, depois, o servidor).
- **Ofertas do A2 (`a2_offers`):** só a equipe da loja e o superadmin leem; a
  lista precisa do filtro `storeId` (é o que a tela já faz). A loja só publica
  como `pending`; não grava `reviewNote` nem `a2Sync`; não troca o `storeId`;
  pode voltar a própria oferta para `pending` (reenviar depois de editar).
- **App:** "Escolher" plano e "Quero o plano" abrem o WhatsApp com o plano e o
  período; saíram `changePlan`, o pagamento simulado (só aparecia em
  desenvolvimento) e o `PaymentService` do `TenantManager`.
- `test_rules`: 53 verdes, nenhum `todo`. `flutter test`: 100 verdes.
- **Só vale no ar depois de publicar as regras** (pedido do dono):
  `firebase deploy --only firestore:rules --project loja-digital-ju0714`.
  Antes, conferir com `firebase login:list` a conta logada.

### Rodada 2026-12-03 — regras do Firestore com teste no emulador (tarefa L4, agente)
- **As regras passam a ter teste.** São elas que impedem uma loja de ler a
  outra; até aqui eram conferidas à mão. Rodar (precisa de Java 11+, o PC
  usa o 17):
  ```bash
  cd test_rules
  npm install   # só da primeira vez
  npm test      # confere Java e porta 8080, sobe o emulador e roda tudo
  ```
- **Verdes (o que a regra de hoje garante):** usuário comum e dona de outra
  loja não criam loja (superadmin cria); e-mail não confirmado não assume a
  loja provisionada; confirmado e igual ao `pendingOwnerEmail` assume (também
  com maiúsculas no login), sem mudar mais nada e só uma vez; dona da loja A
  não lê equipe, fornecedores, pedidos, uso, tokens e contador da B, e não
  grava na B como equipe (nem o documento da loja). Atenção: como **cliente**
  cadastrado na B (`users/{uid}.storeId`), qualquer conta ainda baixa
  estoque e usa o contador — é o `TODO(Fase B)` do checkout no app.
- **Pendentes (`todo`, a L5 fecha):** hoje a regra **deixa** a dona gravar
  `active` e `subscription` da própria loja; qualquer logado ler a oferta A2
  de outra loja; a dona aprovar a própria oferta (`status: approved`); a dona
  passar a própria oferta para o nome de outra loja (trocar `storeId`). Esses
  testes falham de propósito e aparecem como `# TODO` — sem derrubar o
  `npm test`. Quando a regra mudar, tire o `todo`.
- Java ausente ou porta ocupada: o `npm test` para antes, com a frase do
  problema (`test_rules/checar.mjs`).
- Leitura pública continua de propósito: documento da loja, `products`,
  `config`, `home`, `locations`, `deliveryZones` (o site lê sem login).
- Nada publicado; o app não mudou.

### Rodada 2026-10-30 — site da loja pronto para hospedar (tarefa L1, agente)
- **O site de cada loja já compila com a marca dela.**
  `dart run tool/build_web.dart loja_ju` → `build/web_loja_ju` com título,
  descrição, cores e ícones da loja. Antes, qualquer loja subiria chamada
  "app_loja_digital", com "A new Flutter project." e o ícone do Flutter.
- A pasta `web/` deixou de ser reescrita a cada build (era o que o
  `build_web_flavor.sh` fazia): o remendo acontece só na pasta do build, então
  duas lojas podem ser compiladas em sequência sem uma vazar na outra.
- `firebase.json` com **um alvo de hosting por loja** (`loja_ju`, `loja_gi`),
  SPA e `no-cache` no `index.html` e nos carregadores do Flutter; `.firebaserc`
  novo com o projeto padrão e o site de cada alvo.
- Esteira `.github/workflows/web.yml`: analyze + testes + build em PR e na
  main; tag `web-loja_ju-v1.0.0` manda a loja para o Hosting. **O envio está
  desligado** até o secret existir — o job avisa e termina verde.
- **33 testes novos** (99 no total): remendo da marca, consistência
  catálogo × `firebase.json` × `.firebaserc`, formato da tag, margem do ícone
  *maskable* e as regras da esteira.
- **Nada foi para o ar.** Passo a passo do que falta (criar o site no Firebase,
  pôr o logotipo da loja, criar o secret): **[PUBLICAR_WEB.md](PUBLICAR_WEB.md)**.
- **Pendente seu:**
  - [ ] `firebase hosting:sites:create loja-digital-ju0714-lojaju --project loja-digital-ju0714`
  - [ ] logotipo quadrado em `flavors/lojaju/icon.png` (senão: ícone do Flutter)
  - [ ] secret `FIREBASE_SERVICE_ACCOUNT` no environment `producao` do GitHub

### Rodada 2026-10-08 — Blaze, regras publicadas, lojas loja_ju e loja_gi
- **Blaze confirmado** (faturamento ativo no `loja-digital-ju0714`).
  Nenhum projeto da Inforizz usa Firebase Extensions.
- **Causa do permission-denied:** as regras no ar eram as do modo de teste,
  vencidas em 13/08/2026. **Regras novas publicadas** (Firestore e Storage).
- **Segurança:** a loja só passa para o dono com **e-mail confirmado**
  (antes, quem criasse a conta primeiro com o e-mail do dono assumia);
  lojas só nascem pelo painel ou pelo script (ninguém cria loja sozinho
  pela API). Testado no emulador e publicado.
- **Lojas criadas no ar** (3 meses grátis, até 06/01/2027):
  `loja_ju` → dona gbrrizzardo@gmail.com · `loja_gi` (substitui a
  loja_val) → dono contato@inforizz.com. launch.json atualizado.
- E-mails do Firebase (confirmar e-mail, trocar senha) em português.
- Backup dos dados antigos: `backups/firestore_legacy_2026-10-08.json`
  (30 docs, fora do git).
- Mercado Pago: passo a passo em `docs/MERCADO_PAGO_SETUP.md`.
- **Pendente seu:**
  - [ ] Permissão do Storage ler o Firestore (sem ela, upload de foto é
        negado): `firebase deploy --only storage --project loja-digital-ju0714`
        no seu terminal e responder **Y** quando perguntar.
  - [ ] Apagar os dados antigos do ar (comandos no fim desta seção).
  - [ ] Criar as contas nos apps, confirmar o e-mail e tocar em "Já
        confirmei" no Perfil (vira dono).
  - [ ] Criar a aplicação no Mercado Pago (MERCADO_PAGO_SETUP.md).
- Comandos para apagar os dados antigos (backup já feito):
  ```
  for p in a2_offers admins aux config home orders products stores/0KLF6JDd3A8bXT3Og6gw stores/XRMKV9ubObDu4ddoXCrJ users/JiCin4L5oTPl8YhqDUK96Fh1ulC3 users/tghP1HY77ZSrHU9bVdqfll7HDxG3; do firebase firestore:delete "$p" -r --project loja-digital-ju0714; done
  ```
  Contas de teste (admin@, cliente@, seed_probe@lojadigital.com): apagar no
  console, em Authentication → Usuários.

### Rodada 2026-10-07 — chat: consulta de pedido, menu em acordeão, WhatsApp por unidade
- **Consulta de pedido:** "em que pé está o pedido 123?", "cadê o #000124",
  "pedido nº 123" → situação, data, total, entrega, data confirmada,
  rastreio e o que fazer em cada situação. Sem número ("status do meu
  pedido") lista os 3 últimos. Usa a lista que o `OrdersManager` já
  carregou: cliente só acha os próprios pedidos; equipe acha os da loja.
  Sem login, pede para entrar. (`Chatbot.orderAnswer`)
- **Menu das mais tocadas em acordeão:** a resposta abre no próprio item,
  só um aberto por vez, e conta o toque. "Ver todos os assuntos" continua
  mandando a pergunta para a conversa.
- **WhatsApp por unidade (cliente):** vai para a unidade que atende
  (`StoresManager.currentLocationId`); se ela não tem número, para a que
  tem; nenhuma com número → "No momento o WhatsApp da loja não está
  disponível" (antes caía na Inforizz). Equipe e "quero minha loja"
  continuam na Inforizz. Com várias outras com número, escolhe a 1ª.
- **Decidido:** por ora o chat fica só com regras (sem IA). Plano com IA
  (OpenAI, a mesma do Nubank), custos e fluxos com e sem IA no documento
  compartilhado "Chat de atendimento — como funciona":
  https://claude.ai/code/artifact/7999f2d2-01eb-49e4-ba7f-201e9f4b465c
- 66 testes passando (9 novos de chat), analyze sem erros nos arquivos do chat.
- **Testado no Moto E20 (APK release):** abre, mas **toda leitura do
  Firestore dá `permission-denied`** (catálogo, loja `loja_ju`, unidades,
  aparência). Causa provável: o `firestore.rules` multi-loja local nunca foi
  publicado no `loja-digital-ju0714`. Sem isso o chat abre sem nome da loja,
  entregas, unidades e pedidos.
- **Pendente seu para gerar a versão:**
  - [ ] `firebase login --reauth` (sessão do Firebase CLI expirada)
  - [ ] autorizar publicar as regras (comparar com as do ar antes)
  - [ ] criar conta + pedido de teste para validar a consulta de pedido
  - [ ] commitar: nada desta rodada nem das de 04/10 está no git

### Rodada 2026-10-04 (noite) — chat, "quero minha loja", painel completo, importação, splash
- **Regras novas:** 3 meses grátis; taxa R$ 0,99 em **todos** os pedidos;
  todas as lojas pagam o valor normal; termos dizem que o código é da
  Inforizz (cláusula 9) e como os apps são publicados (cláusula 10).
- **Chat:** menu inicial com as 5 perguntas mais feitas, botão com todos os
  assuntos (~40 tópicos), dúvida específica vai para o WhatsApp com a
  pergunta escrita. WhatsApp da Inforizz: (11) 96706-4898
  (`lib/core/platform_contact.dart`).
- **"Montar minha loja"** (`/start_store`): plano, cores (paleta ou
  código), o que já tem → WhatsApp da Inforizz pronto. Na Assinatura,
  "Quero este plano" também vai para o WhatsApp.
- **Notificações sugeridas:** produto novo/importado, volta ao estoque,
  nova unidade, nova área de entrega, app atualizado → "Deseja notificar?".
- **Importação:** Excel .xlsx, CSV, JSON, link do Google Planilhas, colar.
- **Painel-mestre:** Nova loja, produtos de cada loja (editar/ocultar),
  usuários (bloquear), registrar pagamento. Testado no navegador.
- **Splash** branca com "development by inforizz"; **ícone por loja** com
  `new_flavor.sh --logo`; `tool/build_web_flavor.sh`.
- 57 testes passando, analyze sem erros, rules testadas (bloqueio,
  criação de loja, versão anunciada).
- Pendente seu: `firebase login --reauth` (sessão expirada) e confirmar o
  e-mail de contato (usei mail.inforizz@gmail.com).

### Rodada 2026-10-04 — preços, painel-mestre, avisos, atendimento, i18n
- **Preços novos (fixos):** Loja única R$ 29,90 · Multilojas R$ 59,90 ·
  Plus R$ 119,90; (atualizado na rodada seguinte: 3 meses grátis, taxa em todo pedido) taxa R$ 0,99 só depois de R$ 50
  vendidos no mês. Estratégia custo ≈ 1/4–1/3 e planos estratégicos em
  MERCADO_E_PRECOS.md. Termos para Lojistas atualizados.
- **Painel-mestre (web):** `lib/admin/main_admin.dart` + `admin_dashboard.dart`
  — indicadores, tabela de lojas (plano/situação/visitas/produtos), trocar
  plano, +30 dias grátis, desativar/reativar, encerramentos, avisos da
  plataforma. Rodar: `flutter run -d chrome -t lib/admin/main_admin.dart`.
  Acesso: criar o doc `platform/superadmins/items/<seu uid>` no console.
- **Notificações:** loja envia avisos aos clientes com cota por plano
  (8/20/60 por mês); caixa "Notificações" com aba "Da plataforma" para a
  equipe. Push real (FCM) fica para a Fase B.
- **Atendimento (robô v1):** menu com as perguntas mais tocadas,
  respostas com as configs da loja, botão WhatsApp; só fala da própria
  loja. Para a equipe, explica como usar o sistema.
- **i18n:** estrutura gen-l10n pronta (pt + en), textos ainda em pt-BR.
- **Infográfico de uso:** 2 GB ≈ 7 mil fotos e por que o app é leve.
- **Firebase Extensions** encerram em 31/03/2027; este app não usa
  nenhuma (ver ARQUITETURA_SAAS.md).
- Uber Direct: desenvolver quando a 1ª loja chegar a 700 clientes.
- `flutter analyze` sem erros (só avisos antigos de `Radio`), 42 testes
  passando, rules compiladas no emulador.

### Sessão 2026-09-30
- **Conta:** recuperação de senha, verificação de e-mail (banner + reenvio),
  exclusão de conta, Termos de Uso + Política de Privacidade (com aceite
  obrigatório no cadastro) — tudo em `lib/screens/legal/`,
  `lib/models/user_manager.dart`, `lib/screens/profile/profile_screen.dart`.
- **Entrega própria por zona/dia:** novo modelo `DeliveryZone`
  (`lib/models/delivery_zone.dart`) — admin cadastra bairros + dias da
  semana em **Perfil → Zonas de entrega**; checkout sugere a próxima data
  disponível pelo bairro do cliente, com opção de troca.
- **Motoboy via Uber:** botão "Abrir Uber" no pedido (quando método =
  motoboy) monta um deep-link com origem (loja) e destino (cliente)
  preenchidos — sem API paga (`lib/helpers/uber_link_helper.dart`).
- **Relatório financeiro mensal:** **Perfil → Relatório financeiro** —
  receita e nº de pedidos por mês, navegável entre meses, tabela por dia
  (`lib/screens/reports/`, cálculo on-the-fly em `OrdersManager`).
- **Mercado Pago:** tela "Conectar Mercado Pago" (OAuth, só mostra status)
  em `lib/screens/mp_connect/`; `MercadoPagoService` completo do lado HTTP
  (chama `payWithCard`/`payWithPix` do backend) — **ainda não ativado**
  (`FakePaymentService` continua em uso em `main.dart`) porque as Cloud
  Functions (`oauthConnectStore`, `payWithPix`, `payWithCard`,
  `paymentWebhook`) dependem do upgrade para o plano **Blaze**, que só o
  Giovanni pode fazer (envolve cartão).
- `firestore.rules` atualizado com a nova subcoleção `deliveryZones`
  (ainda pendente de deploy, ver abaixo).
- `flutter analyze` limpo e `flutter test` com 15/15 testes passando
  (12 antigos + 3 novos de `DeliveryZone`).

### Rodada 2026-10-01 (noite) — formato BR, CEP, imagens, uso, importação, flavors
Checklist completo e atualizado: ARQUITETURA_SAAS.md → "CHECKLIST
CONSOLIDADO". Pesquisa de mercado: MERCADO_E_PRECOS.md.
- R$ 1.234,56 no app inteiro; máscaras de CEP/telefone; helper de CPF.
- Endereço (entrega, endereços salvos, unidade) começa pelo CEP e preenche
  sozinho; número obrigatório ou "Endereço sem número".
- Fotos comprimidas no aparelho + miniaturas + cache de 1 ano; foto por
  link; catálogo incremental por `updatedAt` (cache do Firestore).
- Medidor de uso na Assinatura; extra R$ 5/bloco com teto de R$ 50;
  períodos mensal/6m(-10%)/12m(-15%); taxa por pedido agora R$ 0,99.
- Tela "fora do ar" para clientes quando a loja está suspensa.
- Importação de catálogo CSV (Shopify/Nuvemshop/modelo).
- Motoboy estimado pela distância (BrasilAPI); peso/medidas no produto.
- `tool/new_flavor.sh`, `tool/delete_flavor.sh`, `tool/provision_store.js`
  e flavors automáticos no Gradle — **ainda não executados de verdade**.
- Testado na web com emuladores; 44 testes; rules compilam no emulador.

### Rodada 2026-10-01 (tarde) — entrega, papéis, preços, reposição
- **Entrega:** unidade oferece retirada (grátis), Correios (valor fixo),
  Motoboy/Uber (valor fixo estimado) e entrega própria por ÁREA (cidades
  ou bairros, dias da semana, valor fixo; só no mesmo estado da unidade).
  Cliente escolhe no checkout (+ dia preferido); **a loja define a data
  final** e pode **propor outra entrega** → cliente aceita/recusa → loja
  aplica → ajuste registrado (devolver/cobrar a diferença; ajustes somam).
  Status novos no fim do enum: `pendingPayment`, `readyForPickup`
  (retirada: separação → pronto p/ retirar → retirado).
- **Papéis:** Administrador (dono + sócios), Gerente, Funcionário. Gerente
  e funcionário = mesmos toggles; gerente começa com tudo ligado.
- **Planos:** Loja única 9,90 → 29,90 (mês 7) → 59,90 (mês 13);
  Multilojas (2 lojas) 19,90 → 49,90 → 99,90; Plus (3–5) 199,90. Máx. 5.
- **Termos para Lojistas** (`/store_terms`, link na Assinatura) com planos,
  taxa, limites de uso e cláusula de revisão. Análise em
  `docs/CUSTOS_E_PRECOS.md`.
- **Fornecedores + reposição pelo WhatsApp:** cadastro (nome, contato,
  WhatsApp), produto vinculado ao fornecedor, alerta de estoque baixo por
  unidade no Perfil, tela de reposição que monta a mensagem e abre o
  wa.me.
- **Emuladores:** `firebase.json` com auth/firestore/storage; app aceita
  `--dart-define=USE_EMULATORS=true`. Firebase CLI exige Java 21: JDK
  portátil em `C:\Users\giova\tools\jdk-21.0.12.1+1` (o JDK 17 do sistema
  continua para os builds Android). Rodar com
  `PATH=/c/Users/giova/tools/jdk-21.0.12.1+1/bin:$PATH firebase emulators:start`.
- **Testado na web (emuladores):** login, vitrine com estoque por unidade,
  carrinho, checkout com as 4 opções, pedido gravado (taxa 1,99 só na
  plataforma), proposta de troca → aceite → aplicação → devolução,
  alertas e reposição pelo WhatsApp, equipe. Regras testadas por REST:
  cliente e funcionário bloqueados no que não podem (403).
- ⚠️ Pendente da Fase B: cliente ainda pode gravar `sizes` (estoque) porque
  o checkout roda no app.

### Plano v2 — Fase A concluída (2026-10-01)
Modelo novo (detalhe no plano v2, resumo em ARQUITETURA_SAAS.md):
- **Multi-lojas:** unidade física com CEP/cidade/UF e formas de entrega
  próprias (retirada, Correios, entrega própria + taxa); 1ª unidade tem id
  fixo `principal`. **Estoque por unidade** (`sizes[].stockByLocation`;
  formato antigo `stock` é lido como estoque da `principal`). Vitrine
  mostra "disponível na loja X / em Y — envio ou retirada", produtos da
  unidade do cliente primeiro, troca manual de unidade.
- **Equipe:** `staff/{uid}` com toggles de permissão (adicionar / editar /
  excluir produto, estoque, pedidos, home, aparência, zonas, unidades) e
  unidades em que trabalha. Substitui o array `admins`.
- **Dono não se exclui:** "Encerrar loja" cria
  `platform/closureRequests/requests/{storeId}` para o Giovanni decidir.
- **Planos:** Essencial R$ 99,90 (3 primeiros meses R$ 29,90, após o trial
  de 60 dias); Multilojas com preço PROVISÓRIO R$ 199,90 (a definir).
- **Taxa de serviço R$ 1,99:** loja absorve por padrão; toggle do dono
  repassa ao consumidor (`stores/{id}.serviceFee`).
- **Rules** reescritas (permissões, unidades, `private/` para tokens MP,
  `checkouts/` só leitura). ⚠️ Não validadas no emulador: o Firebase CLI
  exige **Java 21** (máquina tem 17).
- ⚠️ **O app não compilava** com o Flutter 3.44 (`font_awesome_flutter`
  10.x estende `IconData`, que virou `final`). Atualizado para 11.0.0;
  `flutter build web` volta a passar.

### Revisão 2026-10-01
- ⚠️ **Descoberta:** o checkout do CLIENTE **não chama** nenhum
  `PaymentService` — só grava o rótulo da forma de pagamento e já cria o
  pedido + baixa estoque. O mock só é usado na assinatura da loja. Ligar o
  Mercado Pago exige: status novo "aguardando pagamento", pedido nasce
  pendente, webhook confirma, Pix expirado devolve estoque.
- ⚠️ Cartão salvo no app não serve para o MP (token do MP é de uso único).
  Para lançar rápido: **Pix (API) + cartão via Checkout Pro** (página do MP).
- Corrigido: contas de teste só em debug; exclusão de conta pede senha,
  apaga subcoleções e bloqueia o único admin-master; aviso de e-mail com
  "Já verifiquei"; aceite dos termos gravado (versão + data); zona de
  entrega não era detectada no checkout (provider lazy); despacho apagava
  data/zona do pedido; data de entrega agora aparece no pedido; botão Uber
  só para admin; relatório separa receita da loja da taxa da plataforma;
  OAuth do MP usa `state` (redirect_uri tem que ser fixo).

---

## 🎯 Em uma frase

Um único código Flutter + Firebase que roda **N lojas** (multi-tenant). A base
para virar SaaS — papéis por loja, planos, assinatura e rastreio de entrega —
**já está montada e testada**. Ainda **não** foi publicada; pagamento é
simulado (mock) de propósito, com a estrutura pronta para o Mercado Pago real.

---

## ✅ O que já está PRONTO (Fase 0)

| Área | Situação |
|---|---|
| **Segurança (Firestore + Storage)** | Regras multi-tenant escritas do zero. Cliente só vê os próprios pedidos; equipe só administra a própria loja; loja suspensa não vende; coleções antigas bloqueadas. |
| **Multi-tenant** | Todos os dados vivem em `stores/{storeId}/...`. Trocar de loja em dev é escolher a config no VS Code (ou `--dart-define=STORE_ID`). |
| **Papéis por loja** | Até **3 admins-master** (o criador é o 1º) e **5 admins**. Tela **Equipe** (só master). Cliente pertence só à loja onde se cadastrou. |
| **Planos + Assinatura** | 4 planos, trial de 60 dias, carência de 5, suspensão automática por data. Tela **Assinatura** (só master) com pagamento **simulado** Pix/cartão. |
| **Taxa de serviço** | R$ 1,99 por pedido no checkout do cliente, com ícone ℹ️ explicando. Desde a L34 (16/12) fora da tela: sem pagamento no site, não há taxa. |
| **Entrega + rastreio** | Admin informa método (Correios/motoboy/transportadora/retirada) + código ao despachar; cliente copia o código e clica em **Rastrear**. |
| **Qualidade** | `flutter analyze` limpo (só avisos herdados) e **11 testes passando** (`test/billing_test.dart`). |

### Os 4 planos (hoje)
| id | Nome | Preço | App? |
|---|---|---|---|
| `mensal_basico` | Mensal Básico | R$ 49,99/mês | site |
| `anual_basico` | Anual Básico | R$ 499,99/ano | site |
| `mensal_app` | Avançado Mensal (com App) | R$ 49,99/mês | **App — PROMO** |
| `anual_app` | Avançado Anual (com App) | R$ 499,99/ano | **App — PROMO** |

> Futuro: níveis **Básico / Médio / Avançado**, cada um com mensal e anual.

---

## 🔴 O que SÓ VOCÊ pode fazer (fora do código)

Estes passos destravam a próxima fase e envolvem console/cobrança — eu não executo:

1. **Ativar o plano Blaze** no console do Firebase (projeto `loja-digital-ju0714`;
   pode renomear o *display name* para "Inforizz Lojas"). Necessário para as
   Cloud Functions e o job de suspensão. *(Envolve cartão → só você.)*
2. **Publicar as regras** depois de criar as lojas de teste:
   ```bash
   firebase deploy --only firestore:rules,storage
   ```
3. **Criar as duas primeiras lojas** (`loja_ju`, `loja_val`): logar com uma conta
   e usar o bootstrap "tornar-me admin-master" (login de teste) — isso cria o
   doc `stores/{id}` com trial de 60 dias. *(Decidido: banco começa limpo, sem
   migração dos dados antigos.)*
4. **Segurança:** senha de conta Apple de cliente **nunca** em texto puro no
   painel — guardar em gerenciador de senhas; no painel, só e-mail/metadados.

---

## ⏭️ PRÓXIMOS PASSOS (Fase 1 — V1 vendável)

Itens já implementados em código nesta sessão (2026-09-30): conta completa
(reset de senha, verificação de e-mail, exclusão de conta, Termos/Privacidade),
zonas de entrega própria + deep-link Uber, relatório financeiro mensal, e a
tela/camada de preparação do Mercado Pago. Falta:

1. **Deploy das regras atualizadas** (inclui a nova `deliveryZones`):
   ```bash
   firebase deploy --only firestore:rules,storage
   ```
2. **Backend (precisa do Blaze — só o Giovanni pode ativar):** Cloud
   Functions do Mercado Pago — `oauthConnectStore`, `payWithPix`,
   `payWithCard`, `paymentWebhook` (com split marketplace) e notificação
   push (FCM) na mudança de status do pedido.
3. **Ligar o pagamento real:** trocar `FakePaymentService` →
   `MercadoPagoService` em `main.dart` (ambos já prontos; é troca de uma
   linha depois que o backend existir).
4. **Build release** Android/iOS testado como produção antes de publicar.
5. **Fora desta fase (futuro):** WhatsApp para pedido a distribuidor,
   cadastro/vínculo de distribuidores, integração A2 (push de ofertas),
   Melhor Envio.

> Combinado: **V1.5 entra na V1** — frete/rastreio real (Melhor Envio) e as
> melhorias de entrega fazem parte da primeira versão publicada.

---

## 🧭 Como rodar e testar agora

```bash
# Loja Ju (padrão) — ou escolha "Loja Ju/Val (dev)" no Run do VS Code
flutter run --dart-define=STORE_ID=loja_ju

# Testes da regra de negócio (planos, assinatura, rastreio)
flutter test
```

Fluxo para experimentar: logar como conta de teste → bootstrap admin-master →
Perfil mostra **Equipe** e **Assinatura** → cadastrar produto → comprar como
cliente (taxa R$1,99 aparece) → no painel de Pedidos, despachar e informar o
código de rastreio.

---

## 🗂️ Mapa dos arquivos-chave (o que olhar)

| Quero entender... | Arquivo |
|---|---|
| Visão, decisões e **checklist por fase** | [docs/ARQUITETURA_SAAS.md](ARQUITETURA_SAAS.md) |
| Pagamentos / Mercado Pago | [docs/PAGAMENTOS.md](PAGAMENTOS.md) |
| Integração com o app A2 | [docs/A2_INTEGRACAO.md](A2_INTEGRACAO.md) |
| Escopo por loja (coração do multi-tenant) | `lib/core/tenant.dart` |
| Regras de segurança | `firestore.rules` · `storage.rules` |
| A conta da loja (equipe, plano, ativa) | `lib/models/store_account.dart` · `lib/models/tenant_manager.dart` |
| Planos e assinatura | `lib/models/plan.dart` · `lib/models/subscription.dart` |
| Papéis (master/admin/cliente) | `lib/models/user_manager.dart` |
| Telas novas | `lib/screens/subscription/` · `lib/screens/team/` |
| Entrega/rastreio | `lib/models/order.dart` · `lib/screens/orders/components/order_tile.dart` |

---

## 🔒 Decisões travadas (resumo)

- **Canais:** web-first (site é o padrão de toda loja); **app nativo só nos
  planos APP** (hoje em promoção). Um app publicado por vez.
- **Firebase:** um único projeto Blaze para a plataforma inteira; apps nativos
  de lojas entram como apps adicionais no mesmo projeto (`com.inforizz.loja_x`).
- **Apps das lojas:** publicados inicialmente na conta do Giovanni; migrar para
  a conta do cliente conforme cresce (atenção à Guideline 4.3 da Apple).
- **Lojas iniciais:** `loja_ju` (mãe, produtos na mão) e `loja_val` (namorada,
  na mão + integração A2).
- **Pagamento:** mock agora, estrutura pronta para Mercado Pago (Pix/cartão) no
  checkout do cliente **e** na assinatura das lojas.
