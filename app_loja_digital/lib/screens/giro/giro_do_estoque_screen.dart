import 'dart:math';

import 'package:app_loja_digital/helpers/br_format.dart';
import 'package:app_loja_digital/models/giro_do_estoque.dart';
import 'package:app_loja_digital/models/product.dart';
import 'package:app_loja_digital/screens/giro/graficos_do_giro.dart';
import 'package:flutter/material.dart';

/// O que as três abas usam, lido de uma vez.
class _Dados {
  _Dados({
    required this.agora,
    required this.inicio,
    required this.primeiro,
    required this.meses,
    required this.produtos,
  });

  final DateTime agora;

  /// `null` = a história ainda não começou.
  final DateTime? inicio;

  /// O primeiro movimento (o início pode ser só uma mudança de preço).
  final DateTime? primeiro;
  final List<SomaDoMes> meses;
  final List<Product> produtos;
}

/// "Giro do estoque" (L40): o que entrou e saiu, o que gira e quanto vale,
/// nos últimos 6 meses.
class GiroDoEstoqueScreen extends StatefulWidget {
  const GiroDoEstoqueScreen({
    super.key,
    required this.fonte,
    this.podeVer = true,
    this.variasUnidades = false,
    this.agora = DateTime.now,
  });

  final FonteDoGiro fonte;
  final bool podeVer;
  final bool variasUnidades;
  final DateTime Function() agora;

  @override
  State<GiroDoEstoqueScreen> createState() => _GiroDoEstoqueScreenState();
}

class _GiroDoEstoqueScreenState extends State<GiroDoEstoqueScreen> {
  Future<_Dados>? _carga;

  // Guardados aqui, e não na aba: trocar de aba não lê tudo de novo.
  final Map<String, Future<List<SomaDoProduto>>> _vendidos = {};
  Future<List<Product>>? _parados;
  String? _mes;

  Future<_Dados> _carregar() async {
    final agora = widget.agora();
    final desde = somarMeses(mesDeSaoPaulo(agora), 1 - mesesNoGiro);
    final somas = await widget.fonte.meses(desde);
    final primeiro = await widget.fonte.primeiroMovimento();
    final produtos = await widget.fonte.produtos();
    final inicio = inicioDaHistoria(primeiro, somas);
    return _Dados(
      agora: agora,
      inicio: inicio,
      primeiro: primeiro,
      meses:
          inicio == null
              ? const []
              : mesesDoGiro(somas, inicio: inicio, agora: agora),
      produtos: produtos,
    );
  }

  Future<List<Product>> _lerParados(_Dados d) async => acharParados(
    d.produtos,
    await widget.fonte.movimentosDesde(d.agora.subtract(tempoParado)),
  );

  void _recarregar() => setState(() {
    _vendidos.clear();
    _parados = null;
    _carga = _carregar();
  });

  @override
  Widget build(BuildContext context) {
    if (!widget.podeVer) {
      return Scaffold(
        appBar: AppBar(title: const Text('Giro do estoque')),
        body: const _Aviso('Você não tem permissão para ver o estoque.'),
      );
    }
    final carga = _carga ??= _carregar();
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: const Text('Giro do estoque'),
          actions: [
            IconButton(
              tooltip: 'Atualizar',
              icon: const Icon(Icons.refresh),
              onPressed: _recarregar,
            ),
          ],
          bottom: const TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            labelPadding: EdgeInsets.symmetric(horizontal: 4),
            tabs: [
              Tab(child: _NomeDaAba('Entrou e saiu')),
              Tab(child: _NomeDaAba('O que gira')),
              Tab(child: _NomeDaAba('Quanto vale')),
            ],
          ),
        ),
        body: FutureBuilder<_Dados>(
          future: carga,
          builder: (context, s) {
            if (s.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (s.hasError) {
              return _Falha(s.error, aoTentar: _recarregar);
            }
            final d = s.data!;
            if (d.inicio == null) {
              return _Aviso(
                'Os gráficos começam a contar em ${diaDeSaoPaulo(d.agora)}.\n\n'
                'Assim que entrar ou sair estoque, os números aparecem aqui.',
              );
            }
            return TabBarView(
              // Builder: cada aba só monta (e lê o banco) quando é aberta.
              children: [
                Builder(builder: (_) => _entrouESaiu(d)),
                Builder(builder: (_) => _oQueGira(d)),
                Builder(builder: (_) => _quantoVale(d)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _rodape(_Dados d) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Text(
      'Conta desde ${diaDeSaoPaulo(d.inicio!)}.'
      '${widget.variasUnidades ? ' Soma todas as unidades.' : ''}',
      style: const TextStyle(fontSize: 12, color: tintaFraca),
    ),
  );

  Widget _entrouESaiu(_Dados d) {
    final perdas = d.meses.fold(0, (t, m) => t + m.perdeu);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            _Legenda(corEntrou, 'Entrou'),
            _Legenda(corVendeu, 'Vendeu'),
          ],
        ),
        const SizedBox(height: 12),
        GraficoDeEntradaESaida(d.meses),
        const SizedBox(height: 8),
        Text(
          perdas == 0
              ? 'Nenhuma perda no período.'
              : 'Perda no período: ${_unidades(perdas)}.',
        ),
        const Divider(height: 24),
        for (final m in d.meses.reversed)
          _Linha(
            titulo: _tituloDoMes(d, m.mes),
            detalhe:
                'Entrou ${m.entrou} · Vendeu ${m.vendeu} · Perdeu ${m.perdeu}'
                '${m.vendeu < 0 ? '\nHouve mais cancelamentos que vendas.' : ''}',
          ),
        _rodape(d),
      ],
    );
  }

  Widget _quantoVale(_Dados d) {
    final hoje = d.produtos.fold(0, (t, p) => t + valorEmCentavos(p));
    final valores = valorNoFimDeCadaMes(d.meses, hoje);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('O estoque vale hoje', style: TextStyle(color: tintaFraca)),
        Text(
          Br.money(hoje / 100),
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
        ),
        const Text(
          'Pelo preço de venda.',
          style: TextStyle(fontSize: 12, color: tintaFraca),
        ),
        const SizedBox(height: 16),
        GraficoDoValor(d.meses, valores),
        const Divider(height: 24),
        for (var i = d.meses.length - 1; i >= 0; i--)
          _Linha(
            titulo: _tituloDoMes(d, d.meses[i].mes),
            detalhe: Br.money(valores[i] / 100),
          ),
        _rodape(d),
      ],
    );
  }

  Widget _oQueGira(_Dados d) {
    final mes = d.meses.any((m) => m.mes == _mes) ? _mes! : d.meses.last.mes;
    // `ignore`: se falhar antes de a parte aparecer na tela, o erro espera
    // por ela (o FutureBuilder o recebe do mesmo jeito).
    final vendidos =
        _vendidos[mes] ??= widget.fonte.maisVendidos(mes)..ignore();
    final faltaPara = paradosSoEm(d.primeiro, d.agora);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey(mes),
          initialValue: mes,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Mais vendidos em',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          items: [
            for (final m in d.meses.reversed)
              DropdownMenuItem(
                value: m.mes,
                child: Text(_tituloDoMes(d, m.mes)),
              ),
          ],
          onChanged: (m) => setState(() => _mes = m),
        ),
        const SizedBox(height: 12),
        _Parte<List<SomaDoProduto>>(
          futuro: vendidos,
          aoTentar:
              () => setState(() {
                _vendidos.remove(mes);
              }),
          pronto:
              (lista) =>
                  lista.isEmpty
                      ? Text(
                        'Nenhuma venda em ${nomeDoMes(mes).toLowerCase()}.',
                      )
                      : _MaisVendidos(lista, d.produtos),
        ),
        const Divider(height: 32),
        const Text(
          'Parados',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const Text(
          'Com estoque e sem venda há 60 dias.',
          style: TextStyle(fontSize: 12, color: tintaFraca),
        ),
        const SizedBox(height: 8),
        if (faltaPara != null)
          Text(
            'Ainda não há 60 dias de história. Os parados aparecem a partir '
            'de ${diaDeSaoPaulo(faltaPara)}.',
          )
        else
          _Parte<List<Product>>(
            futuro: _parados ??= _lerParados(d)..ignore(),
            aoTentar: () => setState(() => _parados = null),
            pronto:
                (lista) =>
                    lista.isEmpty
                        ? const Text('Nenhum produto parado.')
                        : _Parados(lista),
          ),
        _rodape(d),
      ],
    );
  }
}

String _unidades(int n) => n == 1 ? '1 unidade' : '$n unidades';

String _tituloDoMes(_Dados d, String mes) =>
    mes == d.meses.last.mes ? '${nomeDoMes(mes)} (até agora)' : nomeDoMes(mes);

/// Cabe em três abas em 360 px, também com letra grande.
class _NomeDaAba extends StatelessWidget {
  const _NomeDaAba(this.nome);
  final String nome;

  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(nome));
}

class _Legenda extends StatelessWidget {
  const _Legenda(this.cor, this.nome);
  final Color cor;
  final String nome;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: cor,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 6),
      Text(nome),
    ],
  );
}

class _Linha extends StatelessWidget {
  const _Linha({required this.titulo, required this.detalhe});
  final String titulo;
  final String detalhe;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(detalhe),
        ],
      ),
    ),
  );
}

/// Barras deitadas com o nome e o número escritos: é gráfico e lista.
class _MaisVendidos extends StatelessWidget {
  const _MaisVendidos(this.lista, this.produtos);
  final List<SomaDoProduto> lista;
  final List<Product> produtos;

  @override
  Widget build(BuildContext context) {
    final nomes = {for (final p in produtos) p.id: p.name};
    final maior = lista.fold(1, (m, p) => max(m, p.vendeu));
    String nome(SomaDoProduto s) {
      // O nome de agora vale mais que o da última vez que o estoque mudou.
      final atual = nomes[s.id];
      if (atual != null && atual.isNotEmpty) return atual;
      final antigo = s.nome.isEmpty ? 'Produto sem nome' : s.nome;
      return nomes.containsKey(s.id) ? antigo : '$antigo (excluído)';
    }

    return Column(
      children: [
        for (final s in lista)
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(nome(s))),
                      const SizedBox(width: 8),
                      Text(
                        '${s.vendeu}',
                        semanticsLabel: 'vendeu ${_unidades(s.vendeu)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  FractionallySizedBox(
                    widthFactor: s.vendeu / maior,
                    child: Container(
                      height: 8,
                      decoration: const BoxDecoration(
                        color: corVendeu,
                        borderRadius: BorderRadius.horizontal(
                          right: Radius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Parados extends StatefulWidget {
  const _Parados(this.lista);
  final List<Product> lista;

  @override
  State<_Parados> createState() => _ParadosState();
}

class _ParadosState extends State<_Parados> {
  static const _primeiros = 20;
  bool _todos = false;

  @override
  Widget build(BuildContext context) {
    final lista = widget.lista;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final p in _todos ? lista : lista.take(_primeiros))
          _Linha(
            titulo: p.name,
            detalhe:
                '${_unidades(p.totalStock)} · '
                '${Br.money(valorEmCentavos(p) / 100)} parados',
          ),
        if (!_todos && lista.length > _primeiros)
          TextButton(
            onPressed: () => setState(() => _todos = true),
            child: Text('Mostrar todos (${lista.length})'),
          ),
      ],
    );
  }
}

/// Um pedaço da aba que carrega sozinho: se falhar, o resto continua.
class _Parte<T> extends StatelessWidget {
  const _Parte({
    required this.futuro,
    required this.aoTentar,
    required this.pronto,
  });

  final Future<T> futuro;
  final VoidCallback aoTentar;
  final Widget Function(T) pronto;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: futuro,
    builder: (_, s) {
      if (s.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      if (s.hasError) return _Falha(s.error, aoTentar: aoTentar);
      return pronto(s.data as T);
    },
  );
}

class _Falha extends StatelessWidget {
  const _Falha(this.erro, {required this.aoTentar});
  final Object? erro;
  final VoidCallback aoTentar;

  @override
  Widget build(BuildContext context) {
    final e = erro;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              e is FalhaDoGiro
                  ? e.mensagem
                  : 'Não deu para carregar agora. Tente de novo.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: aoTentar,
              child: const Text('Tentar de novo'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(texto, textAlign: TextAlign.center),
    ),
  );
}
