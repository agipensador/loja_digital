import 'package:app_loja_digital/common/notify_prompt.dart';
import 'package:app_loja_digital/models/importacao_do_catalogo.dart';
import 'package:app_loja_digital/models/item_size.dart';
import 'package:app_loja_digital/models/product_manager.dart';
import 'package:app_loja_digital/models/staff_member.dart';
import 'package:app_loja_digital/models/stores_manager.dart';
import 'package:app_loja_digital/models/tenant_manager.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:app_loja_digital/screens/import_catalog/components/partes_da_importacao.dart';
import 'package:app_loja_digital/services/catalog_import.dart';
import 'package:app_loja_digital/services/gravador_do_catalogo.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

/// Importa o catálogo de uma planilha (Excel, CSV, JSON, Google Planilhas,
/// Shopify, Nuvemshop), para não cadastrar produto por produto.
///
/// L37: confere as colunas, junta fotos soltas pelo nome do arquivo, mostra
/// a prévia (novo, atualiza, com problema) e só grava em "Importar".
/// Produto que já existe é atualizado, sem duplicar (regra 7 da ficha).
class ImportCatalogScreen extends StatefulWidget {
  const ImportCatalogScreen({super.key});

  @override
  State<ImportCatalogScreen> createState() => _ImportCatalogScreenState();
}

class _ImportCatalogScreenState extends State<ImportCatalogScreen> {
  CatalogImportResult? _result;
  String? _fileName;
  String? _locationId;

  // De onde veio a planilha, para ler de novo com as colunas corrigidas.
  Uint8List? _bytes;
  String? _texto;

  final List<FotoSolta> _fotos = [];
  List<String?> _ligacoes = [];

  /// Ligações feitas à mão (nome do arquivo → key), que valem sobre o
  /// palpite quando a planilha é lida de novo.
  final Map<String, String> _ligadasAMao = {};

  bool _importing = false;
  bool _parar = false;
  int _done = 0;
  int _total = 0;
  ResultadoDaGravacao? _fim;
  List<String> _foraDaGravacao = [];
  GravadorDoCatalogo? _gravador;

  final _link = TextEditingController();
  final _pasted = TextEditingController();
  bool _loadingLink = false;

  @override
  void dispose() {
    _link.dispose();
    _pasted.dispose();
    super.dispose();
  }

  void _mostrar(String nome, CatalogImportResult r) {
    setState(() {
      _fileName = nome;
      _result = r;
      _fim = null;
      _religar();
    });
  }

  Future<void> _pick() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['csv', 'txt', 'json', 'xlsx', 'xls'],
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    _bytes = bytes;
    _texto = null;
    _mostrar(file.name, CatalogImport.parseFile(file.name, bytes));
  }

  /// Link do Google Planilhas (ou de um CSV/JSON publicado).
  Future<void> _fromLink() async {
    final link = _link.text.trim();
    if (link.isEmpty) return;
    setState(() => _loadingLink = true);
    try {
      final res = await http.get(Uri.parse(CatalogImport.sheetCsvUrl(link)));
      if (res.statusCode != 200 || res.body.trimLeft().startsWith('<')) {
        throw Exception('status ${res.statusCode}');
      }
      _bytes = null;
      _texto = res.body;
      _mostrar('Planilha do link', CatalogImport.parseText(res.body));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não consegui abrir o link. No Google Planilhas, '
            'compartilhe como "Qualquer pessoa com o link" ou baixe como '
            'CSV e escolha o arquivo.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _loadingLink = false);
    }
  }

  void _fromPasted() {
    if (_pasted.text.trim().isEmpty) return;
    _bytes = null;
    _texto = _pasted.text;
    _mostrar('Texto colado', CatalogImport.parseText(_pasted.text));
  }

  /// Lê de novo com outra aba ou com as colunas corrigidas.
  void _reler({String? aba, Map<String, int>? mapa}) {
    final r = _result;
    if (r == null) return;
    final CatalogImportResult novo;
    if (_bytes != null) {
      novo = CatalogImport.parseFile(
        _fileName ?? 'planilha.xlsx',
        _bytes!,
        sheet: aba ?? r.sheet,
        // Aba nova: palpite de novo.
        mapping: aba != null ? null : mapa,
      );
    } else if (_texto != null) {
      novo = CatalogImport.parseText(_texto!, mapping: mapa);
    } else {
      return;
    }
    setState(() {
      _result = novo;
      _religar();
    });
  }

  /// Liga as fotos soltas aos produtos lidos (as ligadas à mão primeiro).
  void _religar() {
    final produtos = _result?.products ?? const <ImportedProduct>[];
    final chaves = {for (final p in produtos) p.key};
    final palpite = ligarFotos([for (final f in _fotos) f.nome], produtos);
    _ligacoes = [
      for (final (i, f) in _fotos.indexed)
        chaves.contains(_ligadasAMao[f.nome])
            ? _ligadasAMao[f.nome]
            : palpite[i],
    ];
  }

  Future<void> _juntarFotos() async {
    final arquivos = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png'],
    );
    if (arquivos.isEmpty) return;
    var recusadas = 0;
    for (final a in arquivos) {
      if (!fotoAceita(a.name)) {
        recusadas++;
        continue;
      }
      // A mesma foto escolhida duas vezes entra uma vez.
      if (_fotos.any((f) => f.nome == a.name)) continue;
      _fotos.add(FotoSolta(a.name, await a.readAsBytes()));
    }
    if (!mounted) return;
    setState(_religar);
    if (recusadas > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            recusadas == 1
                ? '1 arquivo não é JPG nem PNG e ficou de fora.'
                : '$recusadas arquivos não são JPG nem PNG e ficaram de fora.',
          ),
        ),
      );
    }
  }

  Map<String, List<FotoParaGravar>> _fotosPorProduto() {
    final mapa = <String, List<FotoParaGravar>>{};
    for (final (i, f) in _fotos.indexed) {
      final k = i < _ligacoes.length ? _ligacoes[i] : null;
      if (k == null) continue;
      (mapa[k] ??= []).add(FotoParaGravar(f.bytes, f.tipo, f.nome));
    }
    return mapa;
  }

  PlanoDaImportacao _plano(CatalogImportResult r) {
    final users = context.read<UserManager>();
    final produtos = context.read<ProductManager>().allProducts;
    final plan = context.read<TenantManager>().store?.plan;
    return planejarImportacao(
      importados: r.products,
      existentes: produtos,
      vagas: plan == null ? null : plan.maxProducts - produtos.length,
      podeCriar: users.can(Perm.productsCreate),
      podeEditar: users.can(Perm.productsEdit),
    );
  }

  Future<void> _import(CatalogImportResult r, String locationId) async {
    final plano = _plano(r);
    _foraDaGravacao = [
      for (final i in plano.problemas) '${i.importado.name}: ${i.motivo}',
      for (final p in r.problems) '$p',
    ];
    _gravador = GravadorDoCatalogo(
      DestinoFirestore(context.read<ProductManager>()),
      unidade: locationId,
      fotosPorProduto: _fotosPorProduto(),
    );
    await _gravar(plano.aGravar, ResultadoDaGravacao());
  }

  /// "Tentar os que faltaram": planeja de novo só esses, contra a lista
  /// atual (o que entrou pela metade agora é "atualiza", não "novo").
  Future<void> _tentarDeNovo() async {
    final fim = _fim;
    final r = _result;
    if (fim == null || r == null) return;
    final faltaram = {for (final f in fim.falhas) f.item.importado};
    final plano = _plano(r);
    final itens = [
      for (final i in plano.aGravar)
        if (faltaram.contains(i.importado)) i,
    ];
    final acumulado =
        ResultadoDaGravacao()
          ..novos = fim.novos
          ..atualizados = fim.atualizados;
    // O que faltou e agora nem entra (ex.: o plano encheu) continua na lista.
    for (final i in plano.problemas) {
      if (faltaram.contains(i.importado)) {
        acumulado.falhas.add(FalhaDaGravacao(i, i.motivo));
      }
    }
    await _gravar(itens, acumulado);
  }

  Future<void> _gravar(
    List<ItemDaImportacao> itens,
    ResultadoDaGravacao acumulado,
  ) async {
    final gravador = _gravador;
    if (gravador == null) return;
    setState(() {
      _importing = true;
      _parar = false;
      _done = 0;
      _total = itens.length;
    });
    final r = await gravador.gravar(
      itens,
      progresso: (n) {
        if (mounted) setState(() => _done = n);
      },
      parar: () => _parar,
    );
    acumulado
      ..novos += r.novos
      ..atualizados += r.atualizados
      ..falhas.addAll(r.falhas);
    if (!mounted) return;
    setState(() {
      _importing = false;
      _fim = acumulado;
    });
  }

  Future<void> _concluir() async {
    final novos = _fim?.novos ?? 0;
    if (novos > 0) {
      await NotifyPrompt.ask(
        context,
        question: 'Deseja enviar uma notificação de novos produtos?',
        title: 'Novidades na loja!',
        body:
            novos == 1
                ? 'Um produto novo acabou de chegar. Confira no app!'
                : '$novos produtos novos acabaram de chegar. Confira no app!',
      );
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  /// Sair no meio da importação: avisa, e se a pessoa sair, para depois do
  /// produto que está gravando.
  Future<void> _sairImportando() async {
    final sair = await showDialog<bool>(
      context: context,
      builder:
          (c) => AlertDialog(
            title: const Text('A importação está no meio'),
            content: const Text(
              'Se sair agora, o que falta não entra. Importar a mesma planilha '
              'de novo completa, sem duplicar.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Continuar importando'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Sair'),
              ),
            ],
          ),
    );
    if (sair != true || !mounted) return;
    _parar = true;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).primaryColor;
    final locations = context.watch<UserManager>().allowedLocations(
      context.watch<StoresManager>(),
    );
    final locationId =
        locations.any((l) => l.id == _locationId)
            ? _locationId!
            : (locations.isEmpty ? kDefaultLocationId : locations.first.id!);
    // Reconstrói quando a lista de produtos ou a loja mudam (a prévia
    // compara com elas).
    context.watch<ProductManager>();
    context.watch<TenantManager>();

    final r = _result;
    final plano = r == null || r.products.isEmpty ? null : _plano(r);
    final fim = _fim;

    return PopScope(
      canPop: !_importing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _sairImportando();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Importar catálogo')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            const Text(
              'Traga todos os produtos de uma vez, em vez de cadastrar um a '
              'um. Funciona com:\n'
              '• planilha do Excel (.xlsx) ou CSV, com as fotos coladas nela;\n'
              '• link do Google Planilhas;\n'
              '• arquivo JSON;\n'
              '• exportação da Shopify ou Nuvemshop;\n'
              '• o modelo do app (colunas: nome, descricao, categoria, '
              'variante, preco, estoque, imagem).\n'
              'Importar de novo atualiza os produtos que já existem (pelo '
              'código ou pelo nome), sem duplicar.',
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.copy),
              label: const Text('Copiar modelo de planilha'),
              onPressed: () {
                Clipboard.setData(
                  ClipboardData(
                    text:
                        '${CatalogImport.templateHeader}\n'
                        '${CatalogImport.templateExample}',
                  ),
                );
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Modelo copiado — cole numa planilha.'),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.upload_file),
              label: const Text('Escolher arquivo (Excel, CSV ou JSON)'),
              onPressed: _importing ? null : _pick,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _link,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: 'Ou cole o link do Google Planilhas',
                hintText: 'https://docs.google.com/spreadsheets/d/...',
                suffixIcon:
                    _loadingLink
                        ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                        : IconButton(
                          tooltip: 'Ler planilha do link',
                          icon: const Icon(Icons.download),
                          onPressed: _importing ? null : _fromLink,
                        ),
              ),
              onSubmitted: (_) => _fromLink(),
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Ou cole o conteúdo (CSV ou JSON)'),
              children: <Widget>[
                TextField(
                  controller: _pasted,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: CatalogImport.jsonExample,
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.check),
                    label: const Text('Ler conteúdo'),
                    onPressed: _importing ? null : _fromPasted,
                  ),
                ),
              ],
            ),
            if (_fileName != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Lido: $_fileName',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            if (r != null) ...[
              const SizedBox(height: 12),
              _Lido(resultado: r),
              if (r.sheets.length > 1)
                DropdownButtonFormField<String>(
                  initialValue: r.sheet,
                  decoration: const InputDecoration(labelText: 'Aba'),
                  items: [
                    for (final s in r.sheets)
                      DropdownMenuItem(value: s, child: Text(s)),
                  ],
                  onChanged:
                      _importing || fim != null ? null : (s) => _reler(aba: s),
                ),
              if (r.columns.isNotEmpty && r.format != 'JSON' && fim == null)
                ConfiraAsColunas(
                  resultado: r,
                  onTrocar: (mapa) => _reler(mapa: mapa),
                ),
              if (r.products.isNotEmpty && fim == null) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.add_photo_alternate),
                  label: const Text('Juntar fotos'),
                  onPressed: _importing ? null : _juntarFotos,
                ),
                const Text(
                  'Escolha várias fotos de uma vez. O nome do arquivo liga a '
                  'foto ao produto: o código (ex.: 1234.jpg) ou o nome '
                  '(ex.: linha-de-croche.jpg, linha-de-croche-2.jpg).',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                if (_fotos.isNotEmpty)
                  FotosSoltas(
                    fotos: _fotos,
                    ligacoes: _ligacoes,
                    produtos: r.products,
                    onLigar:
                        (i, k) => setState(() {
                          if (k != null) _ligadasAMao[_fotos[i].nome] = k;
                          _religar();
                        }),
                    onTirar:
                        (i) => setState(() {
                          _ligadasAMao.remove(_fotos[i].nome);
                          _fotos.removeAt(i);
                          _religar();
                        }),
                  ),
              ],
              if (locations.length > 1 && fim == null)
                DropdownButtonFormField<String>(
                  initialValue: locationId,
                  decoration: const InputDecoration(
                    labelText: 'O estoque da planilha vai para a unidade',
                  ),
                  items:
                      locations
                          .map(
                            (l) => DropdownMenuItem(
                              value: l.id,
                              child: Text(l.name),
                            ),
                          )
                          .toList(),
                  onChanged:
                      _importing
                          ? null
                          : (v) => setState(() => _locationId = v),
                ),
              const SizedBox(height: 12),
              if (plano != null && fim == null && !_importing)
                PreviaDaImportacao(plano: plano, problemasDeLinha: r.problems),
              const SizedBox(height: 12),
              if (_importing)
                Column(
                  children: <Widget>[
                    LinearProgressIndicator(
                      value: _total == 0 ? null : _done / _total,
                    ),
                    const SizedBox(height: 8),
                    Text('Importando $_done de $_total...'),
                  ],
                )
              else if (fim != null)
                FimDaImportacao(
                  resultado: fim,
                  foraDaGravacao: _foraDaGravacao,
                  onTentarDeNovo: _tentarDeNovo,
                  onConcluir: _concluir,
                )
              else if (plano != null && plano.aGravar.isNotEmpty)
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => _import(r, locationId),
                  child: Text(
                    plano.aGravar.length == 1
                        ? 'Importar 1 produto'
                        : 'Importar ${plano.aGravar.length} produtos',
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// O que foi lido: formato, contagem e avisos do leitor.
class _Lido extends StatelessWidget {
  const _Lido({required this.resultado});

  final CatalogImportResult resultado;

  @override
  Widget build(BuildContext context) {
    final r = resultado;
    final variantes = r.products.fold<int>(0, (t, p) => t + p.variants.length);
    final links = r.products.fold<int>(0, (t, p) => t + p.images.length);
    final dentro = r.products.fold<int>(0, (t, p) => t + p.photos.length);
    // Problemas de linha aparecem na prévia; aqui, só os outros avisos.
    final linhas = {for (final p in r.problems) '$p'};
    final avisos = [
      for (final w in r.warnings)
        if (!linhas.contains(w)) w,
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Formato: ${r.format}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              '${r.products.length} produtos, $variantes variantes'
              '${dentro > 0 ? ', $dentro fotos de dentro da planilha' : ''}'
              '${links > 0 ? ', $links fotos por link' : ''}',
            ),
            for (final w in avisos.take(5))
              Text(
                '⚠ $w',
                style: const TextStyle(color: Colors.orange, fontSize: 12),
              ),
            if (avisos.length > 5)
              Text(
                'e mais ${avisos.length - 5} avisos',
                style: const TextStyle(color: Colors.orange, fontSize: 12),
              ),
          ],
        ),
      ),
    );
  }
}
