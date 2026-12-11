/// Abre um caminho do site único na mesma aba e garante que a página
/// recarregue: a loja é escolhida ao carregar (L7), e o navegador não
/// recarrega quando só o `#` muda (`/doces` → `/doces#/primeiros_passos`).
/// A regra (`precisaRecarregar`) está em `endereco_loja.dart`.
library;

export 'abrir_na_mesma_aba_fora_do_web.dart'
    if (dart.library.js_interop) 'abrir_na_mesma_aba_web.dart';
