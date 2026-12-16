import 'package:app_loja_digital/core/tenant.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// Nome mostrado no topo, no menu e na aba do navegador: o salvo na
/// Aparência; sem ele, o da loja (`stores/{id}.name`); sem nenhum,
/// [ThemeManager.nomePadrao]. Enquanto carrega, vazio (não pisca o nome
/// errado). O padrão gravado por engano na Aparência não vale.
String nomeDaVitrine({String? aparencia, String? loja, bool carregou = true}) {
  final a = aparencia?.trim() ?? '';
  if (a.isNotEmpty && a != ThemeManager.nomePadrao) return a;
  final l = loja?.trim() ?? '';
  if (l.isNotEmpty) return l;
  return carregou ? ThemeManager.nomePadrao : '';
}

Future<Map<String, dynamic>?> _lerAparenciaDoBanco() async =>
    (await Tenant.col('config').doc('appearance').get()).data();

Future<String?> _lerNomeDaLojaDoBanco() async =>
    (await Tenant.storeRef.get()).data()?['name'] as String?;

/// Aparência personalizável da loja (nome + cores), salva em
/// stores/{storeId}/config/appearance. O admin edita e o app inteiro se ajusta.
class ThemeManager extends ChangeNotifier {
  ThemeManager({
    Future<Map<String, dynamic>?> Function() lerAparencia =
        _lerAparenciaDoBanco,
    Future<String?> Function() lerNomeDaLoja = _lerNomeDaLojaDoBanco,
  }) : _lerAparencia = lerAparencia,
       _lerNomeDaLoja = lerNomeDaLoja {
    _load();
  }

  static const String nomePadrao = 'Loja Digital';

  final Future<Map<String, dynamic>?> Function() _lerAparencia;
  final Future<String?> Function() _lerNomeDaLoja;

  /// Salvo na Aparência (ou digitado agora, na pré-visualização).
  String? _nomeDaAparencia;

  /// `stores/{id}.name`: o nome da loja recém-criada.
  String? _nomeDaLoja;
  bool _carregou = false;

  String get storeName => nomeDaVitrine(
    aparencia: _nomeDaAparencia,
    loja: _nomeDaLoja,
    carregou: _carregou,
  );

  // Paleta padrão da loja (usada até o admin personalizar).
  Color primary = const Color(0xFF047D8D);
  Color background = const Color(0xFFD9C7B3); // marrom clarinho
  Color menu = const Color(0xFF047D8D); // menu combina com a cor principal

  /// Últimas cores usadas pelo admin (máx. 4).
  List<Color> recentColors = [];

  DocumentReference<Map<String, dynamic>> get _ref =>
      Tenant.col('config').doc('appearance');

  Future<void> _load() async {
    await Future.wait([_carregarAparencia(), _carregarNomeDaLoja()]);
    _carregou = true;
    notifyListeners();
  }

  Future<void> _carregarNomeDaLoja() async {
    try {
      _nomeDaLoja = await _lerNomeDaLoja();
    } catch (e) {
      debugPrint('Erro ao ler o nome da loja: $e');
    }
  }

  Future<void> _carregarAparencia() async {
    try {
      final data = await _lerAparencia();
      _nomeDaAparencia = data?['storeName'] as String?;
      if (data != null) {
        primary = _color(data['primary'], primary);
        background = _color(data['background'], background);
        menu = _color(data['menu'], menu);
        final recent = data['recentColors'];
        if (recent is List) {
          recentColors = recent.whereType<int>().map((v) => Color(v)).toList();
        }
      }
    } catch (e) {
      debugPrint('Erro ao carregar aparência: $e');
    }
  }

  Color _color(dynamic value, Color fallback) =>
      value is int ? Color(value) : fallback;

  // Setters de pré-visualização (aplicam na hora, sem persistir).
  void setStoreName(String v) {
    _nomeDaAparencia = v;
    notifyListeners();
  }

  void setPrimary(Color c) {
    primary = c;
    notifyListeners();
  }

  void setBackground(Color c) {
    background = c;
    notifyListeners();
  }

  void setMenu(Color c) {
    menu = c;
    notifyListeners();
  }

  /// Registra uma cor como "usada recentemente" (dedup, máx. 4) e persiste.
  void pushRecent(Color c) {
    recentColors.removeWhere((x) => x.toARGB32() == c.toARGB32());
    recentColors.insert(0, c);
    if (recentColors.length > 4) {
      recentColors = recentColors.sublist(0, 4);
    }
    notifyListeners();
    _ref.set({
      'recentColors': recentColors.map((c) => c.toARGB32()).toList(),
    }, SetOptions(merge: true));
  }

  /// O que a Aparência grava. O nome só vai se alguém o digitou (ou já
  /// estava salvo): sem isso, a loja continua com o nome de
  /// `stores/{id}.name`, e "Loja Digital" nunca é gravado por engano.
  Map<String, dynamic> aparenciaParaSalvar() {
    final nome = _nomeDaAparencia?.trim() ?? '';
    return {
      if (nome.isNotEmpty && nome != nomePadrao) 'storeName': nome,
      'primary': primary.toARGB32(),
      'background': background.toARGB32(),
      'menu': menu.toARGB32(),
      'recentColors': recentColors.map((c) => c.toARGB32()).toList(),
    };
  }

  Future<void> save() async {
    await _ref.set(aparenciaParaSalvar());
  }

  Future<void> discard() => _load();

  /// Cor de texto/ícone legível sobre uma cor de fundo (preto/branco).
  static Color onColor(Color c) =>
      c.computeLuminance() > 0.5 ? Colors.black : Colors.white;

  /// Cor do texto do menu — automática, sempre contrastando com o fundo.
  Color get onMenu => onColor(menu);

  /// Cor de destaque do menu (item selecionado / "Sair"): usa a cor
  /// principal se ela contrastar com o menu; senão, a cor de contraste.
  Color get menuAccent {
    final diff = (primary.computeLuminance() - menu.computeLuminance()).abs();
    return diff > 0.25 ? primary : onMenu;
  }
}
