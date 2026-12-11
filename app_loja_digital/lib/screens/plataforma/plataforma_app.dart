import 'package:app_loja_digital/core/abrir_na_mesma_aba.dart';
import 'package:app_loja_digital/core/endereco_loja.dart';
import 'package:app_loja_digital/l10n/app_localizations.dart';
import 'package:app_loja_digital/screens/start_store/criar_loja_screen.dart';
import 'package:app_loja_digital/services/criacao_de_loja.dart';
import 'package:flutter/material.dart';

/// Loja de exemplo da plataforma (dono, 08/12: a AAL, Always About Love).
const String slugDaLojaModelo = 'aal';

/// O que fazer quando a página da plataforma manda abrir um endereço.
/// No site, troca a página inteira (a loja é escolhida ao carregar).
typedef AbrirEndereco = void Function(String caminho);

void _abrirNaMesmaAba(String caminho) => abrirNaMesmaAba(caminho);

/// O site único quando não há loja para abrir: a raiz da plataforma, a loja
/// que não existe, ou a falha ao ler a loja. App pequeno, sem os gerentes
/// da loja — nada aqui lê dado de loja nenhuma.
class PlataformaApp extends StatelessWidget {
  const PlataformaApp({
    super.key,
    required this.abertura,
    this.slug,
    this.falhou = false,
    this.tentarDeNovoEm,
    this.abrir = _abrirNaMesmaAba,
    this.criacaoDeLoja,
  });

  final AberturaDoSite abertura;

  /// O slug pedido (para dizer "não existe loja em `/<slug>`").
  final String? slug;

  /// Não deu para ler a loja (sem internet): oferece tentar de novo.
  final bool falhou;

  /// O endereço inteiro que falhou (com o `#/produto/...`), para voltar a ele.
  final String? tentarDeNovoEm;

  final AbrirEndereco abrir;

  /// "Criar minha loja". Sem valor: o Firebase de verdade (teste passa outro).
  final CriacaoDeLoja? criacaoDeLoja;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (c) => AppLocalizations.of(c).plataformaNome,
      locale: const Locale('pt'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF6A1B9A)),
      home: _PaginaDaPlataforma(
        abertura: abertura,
        slug: slug,
        falhou: falhou,
        tentarDeNovoEm: tentarDeNovoEm ?? '/${slug ?? ''}',
        abrir: abrir,
        criacaoDeLoja: criacaoDeLoja,
      ),
    );
  }
}

class _PaginaDaPlataforma extends StatelessWidget {
  const _PaginaDaPlataforma({
    required this.abertura,
    required this.slug,
    required this.falhou,
    required this.tentarDeNovoEm,
    required this.abrir,
    required this.criacaoDeLoja,
  });

  final AberturaDoSite abertura;
  final String? slug;
  final bool falhou;
  final String tentarDeNovoEm;
  final AbrirEndereco abrir;
  final CriacaoDeLoja? criacaoDeLoja;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final tema = Theme.of(context);

    final String titulo;
    final String texto;
    final List<Widget> botoes;
    if (falhou) {
      titulo = t.plataformaNome;
      texto = t.erroAoAbrirLoja;
      botoes = [
        FilledButton(
          onPressed: () => abrir(tentarDeNovoEm),
          child: Text(t.tentarDeNovo),
        ),
      ];
    } else if (abertura == AberturaDoSite.naoEncontrada) {
      titulo = t.lojaNaoEncontradaTitulo;
      texto = t.lojaNaoEncontradaTexto(slug ?? '');
      botoes = [
        FilledButton(
          onPressed: () => _criarLoja(context),
          child: Text(t.plataformaCriarLoja),
        ),
        TextButton(
          onPressed: () => abrir('/'),
          child: Text(t.lojaNaoEncontradaInicio),
        ),
      ];
    } else {
      titulo = t.plataformaNome;
      texto = t.plataformaChamada;
      botoes = [
        FilledButton(
          onPressed: () => _criarLoja(context),
          child: Text(t.plataformaCriarLoja),
        ),
        OutlinedButton(
          onPressed: () => abrir('/$slugDaLojaModelo'),
          child: Text(t.plataformaVerLojaModelo),
        ),
      ];
    }

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Icon(
                    abertura == AberturaDoSite.naoEncontrada || falhou
                        ? Icons.storefront_outlined
                        : Icons.storefront,
                    size: 72,
                    color: tema.colorScheme.primary,
                  ),
                  const SizedBox(height: 24),
                  Text(
                    titulo,
                    textAlign: TextAlign.center,
                    style: tema.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    texto,
                    textAlign: TextAlign.center,
                    style: tema.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  for (final b in botoes) ...[b, const SizedBox(height: 12)],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _criarLoja(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CriarLojaScreen(servico: criacaoDeLoja, abrir: abrir),
      ),
    );
  }
}
