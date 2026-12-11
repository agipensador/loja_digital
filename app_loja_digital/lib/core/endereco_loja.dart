/// O site único (`lojas.inforizz.com/<slug>`, L7): o primeiro pedaço do
/// caminho diz qual loja abrir. As telas internas andam no `#` do endereço
/// (`/aal#/cart`, `/aal#/produto/<id>`), então recarregar a página e abrir
/// um link direto continuam na mesma loja.
///
/// Mesmo formato que o servidor aceita ao criar a loja
/// (`functions/src/loja/regras.ts`).
library;

final RegExp _formatoDoSlug = RegExp(r'^[a-z][a-z0-9_]{2,30}$');

/// O slug da loja no caminho do endereço, ou `null` quando o caminho está
/// vazio (raiz da plataforma) ou o primeiro pedaço não tem cara de loja.
String? slugDoCaminho(String caminho) {
  final pedacos = caminho.split('/').where((p) => p.isNotEmpty);
  if (pedacos.isEmpty) return null;
  final String primeiro;
  try {
    primeiro = Uri.decodeComponent(pedacos.first).toLowerCase();
  } on FormatException {
    return null; // "%E0%A4" e afins: não é loja.
  }
  return _formatoDoSlug.hasMatch(primeiro) ? primeiro : null;
}

/// O que o site único faz ao abrir.
enum AberturaDoSite {
  /// Sem slug: a página da plataforma.
  raiz,

  /// Slug com formato errado, loja que não existe ou desativada.
  naoEncontrada,

  /// A loja abre.
  loja,
}

/// [dadosDaLoja] é `stores/{slug}` lido do Firestore (`null` se não existe).
/// Loja suspensa por mensalidade abre (o `StoreGate` mostra "fora do ar" e
/// deixa a equipe entrar para pagar); desativada não.
AberturaDoSite lojaAbre(Map<String, dynamic>? dadosDaLoja) {
  if (dadosDaLoja == null) return AberturaDoSite.naoEncontrada;
  if (dadosDaLoja['active'] == false) return AberturaDoSite.naoEncontrada;
  return AberturaDoSite.loja;
}

/// Caminho (na parte do `#`) que abre o produto [id] direto.
String rotaDoProduto(String id) => '/produto/$id';

/// O id do produto numa rota `/produto/<id>`, ou `null`.
String? idDaRotaDoProduto(String? rota) {
  if (rota == null || !rota.startsWith('/produto/')) return null;
  final id = rota.substring('/produto/'.length);
  return id.isEmpty || id.contains('/') ? null : id;
}

/// Telas que abrem por link sem precisar de nada da tela anterior.
/// `/primeiros_passos`: onde a loja recém-criada abre (L8).
const Set<String> rotasDeLink = {
  '/terms',
  '/privacy',
  '/store_terms',
  '/primeiros_passos',
};

/// As rotas da pilha inicial para o endereço [rota] (parte do `#`).
///
/// O padrão do Flutter quebra `/a/b` em `/`, `/a`, `/a/b` — e `/produto`
/// sozinho cairia numa segunda tela inicial (duas `BaseScreen` com o mesmo
/// `PageController`). Aqui a pilha é sempre a tela inicial e, por cima, só
/// produto ou documento legal. Qualquer outra coisa abre na tela inicial.
List<String> pilhaInicial(String rota) {
  if (idDaRotaDoProduto(rota) != null || rotasDeLink.contains(rota)) {
    return ['/', rota];
  }
  return const ['/'];
}

/// Cada cliente pertence só à loja onde se cadastrou (`users/{uid}.storeId`).
/// Conta antiga sem loja ainda não pertence a nenhuma. Quem é da equipe da
/// loja aberta entra nela mesmo com conta feita em outra: é o caso de quem
/// cria a própria loja pelo site único (`criarLoja` não muda o `storeId`).
bool contaDeOutraLoja(
  String lojaDaConta,
  String lojaAtual, {
  bool daEquipe = false,
}) => !daEquipe && lojaDaConta.isNotEmpty && lojaDaConta != lojaAtual;

/// Se ir de [atual] para [alvo] precisa recarregar além de trocar o endereço:
/// mesmo caminho e mesma busca (só o `#` muda, ou nada muda). O navegador
/// não recarrega nesse caso, e a loja só é escolhida ao carregar (L8).
bool precisaRecarregar(Uri atual, Uri alvo) =>
    atual.path == alvo.path && atual.query == alvo.query;
