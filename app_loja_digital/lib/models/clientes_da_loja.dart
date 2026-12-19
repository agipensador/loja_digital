/// Tela "Clientes" (L33): a loja vê só quem entrou nela.
///
/// Aqui fica a lógica, sem Firebase: como ler um cadastro, como mostrar o
/// nome, a busca e os textos. Quem fala com o Firestore é a
/// [FonteDeClientes] (`services/clientes_firestore.dart`).
library;

import 'package:intl/intl.dart';

/// Quantos clientes cada página traz.
const int clientesPorPagina = 30;

/// Teto da busca: ela procura nos mais recentes, até este número.
const int tetoDaBusca = 500;

const String textoVazia = 'Ninguém entrou na loja ainda. Divulgue o endereço:';
const String textoSemRede =
    'Não deu para carregar os clientes. Confira a internet e tente de novo.';
const String textoSemPermissao =
    'Você não tem mais acesso aos clientes desta loja. Fale com o dono.';
const String textoSemPedidos = 'Esta pessoa ainda não fez pedido nesta loja.';
const String textoPedidosSemPermissao =
    'Você não tem permissão para ver os pedidos. Fale com o dono.';
const String textoBuscaVazia = 'Ninguém com esse nome ou e-mail.';

/// Um cadastro `stores/{loja}/customers/{uid}`.
class ClienteDaLoja {
  const ClienteDaLoja({
    required this.uid,
    this.nome = '',
    this.email = '',
    this.photoUrl,
    this.desde,
    this.ultimaVisita,
  });

  /// [dados] é o documento; datas chegam como `Timestamp` (qualquer coisa com
  /// `toDate()`) ou `DateTime`. Campo ausente ou de tipo errado fica vazio.
  factory ClienteDaLoja.doMapa(String uid, Map<String, dynamic> dados) {
    final foto = dados['photoUrl'];
    return ClienteDaLoja(
      uid: uid,
      nome: dados['name'] is String ? (dados['name'] as String).trim() : '',
      email: dados['email'] is String ? (dados['email'] as String).trim() : '',
      photoUrl: foto is String && foto.trim().isNotEmpty ? foto : null,
      desde: _data(dados['createdAt']),
      ultimaVisita: _data(dados['lastSeenAt']),
    );
  }

  final String uid;
  final String nome;
  final String email;
  final String? photoUrl;
  final DateTime? desde;
  final DateTime? ultimaVisita;

  /// O que aparece em destaque: o nome, ou o e-mail se não há nome.
  String get titulo => nome.isNotEmpty ? nome : email;

  /// A linha de baixo: o e-mail, quando o título já é o nome.
  String? get subtitulo => nome.isNotEmpty && email.isNotEmpty ? email : null;

  /// A letra do círculo quando não há foto.
  String get inicial {
    final t = titulo.trim();
    return t.isEmpty ? '?' : t.substring(0, 1).toUpperCase();
  }
}

DateTime? _data(Object? valor) {
  if (valor is DateTime) return valor;
  try {
    final d = (valor as dynamic)?.toDate();
    return d is DateTime ? d : null;
  } catch (_) {
    return null; // FieldValue pendente, texto, número: sem data.
  }
}

/// "cliente desde 03/12/2026 · última visita 18/12/2026".
String linhaDeDatas(ClienteDaLoja c) {
  final f = DateFormat('dd/MM/yyyy');
  final partes = [
    if (c.desde != null) 'cliente desde ${f.format(c.desde!)}',
    if (c.ultimaVisita != null) 'última visita ${f.format(c.ultimaVisita!)}',
  ];
  return partes.join(' · ');
}

/// "1 cliente", "12 clientes".
String textoDoTotal(int total) => total == 1 ? '1 cliente' : '$total clientes';

/// Minúsculas e sem acento, para "joão" achar "Joao" e vice-versa.
String semAcento(String s) {
  const de = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const para = 'aaaaaeeeeiiiiooooouuuucn';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = de.indexOf(ch);
    b.write(i < 0 ? ch : para[i]);
  }
  return b.toString();
}

/// Começo do nome (ou de qualquer palavra dele) ou começo do e-mail.
bool combinaComBusca(ClienteDaLoja c, String busca) {
  final q = semAcento(busca.trim());
  if (q.isEmpty) return true;
  if (semAcento(c.email).startsWith(q)) return true;
  final nome = semAcento(c.nome);
  if (nome.startsWith(q)) return true;
  return nome.split(RegExp(r'\s+')).any((p) => p.startsWith(q));
}

/// A lista na ordem da tela: última visita mais recente primeiro; sem data
/// vai para o fim.
List<ClienteDaLoja> ordenarPorVisita(Iterable<ClienteDaLoja> lista) {
  final l = lista.toList();
  l.sort((a, b) {
    final da = a.ultimaVisita, db = b.ultimaVisita;
    if (da == null && db == null) return 0;
    if (da == null) return 1;
    if (db == null) return -1;
    return db.compareTo(da);
  });
  return l;
}

/// Uma página da lista. [cursor] vai de volta na próxima chamada; `null` =
/// acabou.
class PaginaDeClientes {
  const PaginaDeClientes(this.clientes, this.cursor);
  final List<ClienteDaLoja> clientes;
  final Object? cursor;
}

/// O acesso não foi permitido (regra do Firestore): a permissão foi tirada.
class SemPermissao implements Exception {
  const SemPermissao();
}

/// Onde a tela busca os clientes e os pedidos de cada um.
abstract class FonteDeClientes {
  /// Mais recentes primeiro, [limite] por vez, a partir de [cursor].
  Future<PaginaDeClientes> pagina({Object? cursor, int limite});

  /// Quantos clientes a loja tem.
  Future<int> total();
}
