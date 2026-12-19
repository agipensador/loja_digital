import 'dart:async';

import 'package:app_loja_digital/models/clientes_da_loja.dart';
import 'package:app_loja_digital/models/staff_member.dart';
import 'package:app_loja_digital/screens/clientes/clientes_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fonte em memória: entrega [todos] na ordem, de [limite] em [limite].
class _FonteFalsa implements FonteDeClientes {
  _FonteFalsa(this.todos);

  final List<ClienteDaLoja> todos;
  Object? erro;

  /// Se posto, a próxima página depois da primeira espera por ele.
  Completer<void>? segura;
  final List<int> pedidos = [];

  @override
  Future<PaginaDeClientes> pagina({
    Object? cursor,
    int limite = clientesPorPagina,
  }) async {
    if (erro != null) throw erro!;
    pedidos.add(limite);
    final inicio = (cursor as int?) ?? 0;
    final fim = (inicio + limite).clamp(0, todos.length);
    final pagina = PaginaDeClientes(
      todos.sublist(inicio, fim),
      fim < todos.length ? fim : null,
    );
    if (cursor != null && segura != null) await segura!.future;
    return pagina;
  }

  @override
  Future<int> total() async {
    if (erro != null) throw erro!;
    return todos.length;
  }
}

ClienteDaLoja _c(
  String uid, {
  String nome = '',
  String email = '',
  int dia = 1,
}) => ClienteDaLoja(
  uid: uid,
  nome: nome,
  email: email,
  desde: DateTime(2026, 12, 1),
  ultimaVisita: DateTime(2026, 12, dia),
);

Widget _app(
  FonteDeClientes fonte, {
  bool podeVer = true,
  void Function(ClienteDaLoja)? aoAbrir,
}) => MaterialApp(
  home: ClientesScreen(
    fonte: fonte,
    enderecoDaLoja: 'https://lojas.inforizz.com/armarinhosdaju',
    podeVer: podeVer,
    aoAbrirCliente: aoAbrir,
  ),
);

void main() {
  group('ClienteDaLoja', () {
    test('lê o cadastro; sem nome, o título é o e-mail', () {
      final c = ClienteDaLoja.doMapa('u1', {
        'name': '  ',
        'email': 'ana@x.com',
        'photoUrl': '',
        'createdAt': DateTime(2026, 12, 3),
        'lastSeenAt': 'não é data',
      });
      expect(c.titulo, 'ana@x.com');
      expect(c.subtitulo, isNull);
      expect(c.photoUrl, isNull);
      expect(c.ultimaVisita, isNull);
      expect(linhaDeDatas(c), 'cliente desde 03/12/2026');
      expect(c.inicial, 'A');
    });

    test('cadastro vazio não quebra', () {
      final c = ClienteDaLoja.doMapa('u2', {});
      expect(c.titulo, '');
      expect(c.inicial, '?');
      expect(linhaDeDatas(c), '');
    });

    test('busca pelo começo do nome, de uma palavra dele ou do e-mail', () {
      final c = _c('1', nome: 'João da Silva', email: 'jsilva@x.com');
      expect(combinaComBusca(c, 'joao'), isTrue);
      expect(combinaComBusca(c, 'SIL'), isTrue);
      expect(combinaComBusca(c, 'jsil'), isTrue);
      expect(combinaComBusca(c, 'ilva'), isFalse);
      expect(combinaComBusca(c, '   '), isTrue);
    });

    test('ordem: visita mais recente primeiro, sem data no fim', () {
      final l = ordenarPorVisita([
        _c('a', dia: 2),
        const ClienteDaLoja(uid: 'sem'),
        _c('b', dia: 9),
      ]);
      expect(l.map((c) => c.uid), ['b', 'a', 'sem']);
    });

    test('total no singular e no plural', () {
      expect(textoDoTotal(1), '1 cliente');
      expect(textoDoTotal(0), '0 clientes');
    });
  });

  group('Perm.customers', () {
    test('desligada de fábrica, também para gerente', () {
      expect(StaffMember.defaultPerms, isNot(contains(Perm.customers)));
      expect(StaffRole.manager.defaultPerms, isNot(contains(Perm.customers)));
      expect(StaffRole.manager.defaultPerms, contains(Perm.notifications));
      expect(Perm.customers.label, 'Ver clientes');
    });

    test('quem já é da equipe não ganha a permissão sozinho', () {
      final m = StaffMember(
        uid: 'x',
        role: StaffRole.manager,
        perms: {
          for (final p in Perm.values)
            if (p != Perm.customers) p,
        },
      );
      expect(m.can(Perm.customers), isFalse);
      expect(m.toMap()['perms']['customers'], isFalse);
    });
  });

  group('tela Clientes', () {
    testWidgets('mostra o total e a lista, a mais recente primeiro', (t) async {
      final fonte = _FonteFalsa([
        _c('1', nome: 'Ana', email: 'ana@x.com', dia: 3),
        _c('2', email: 'semnome@x.com', dia: 10),
      ]);
      await t.pumpWidget(_app(fonte));
      await t.pumpAndSettle();
      expect(find.text('2 clientes'), findsOneWidget);
      expect(find.text('semnome@x.com'), findsOneWidget);
      final y1 = t.getTopLeft(find.text('semnome@x.com')).dy;
      final y2 = t.getTopLeft(find.text('Ana')).dy;
      expect(y1, lessThan(y2));
    });

    testWidgets('pede de 30 em 30', (t) async {
      final fonte = _FonteFalsa([
        for (var i = 0; i < 45; i++) _c('$i', nome: 'Cliente $i', dia: 1),
      ]);
      await t.pumpWidget(_app(fonte));
      await t.pumpAndSettle();
      expect(fonte.pedidos.first, 30);
      expect(find.text('45 clientes'), findsOneWidget);
    });

    testWidgets('busca filtra e traz o resto antes de filtrar', (t) async {
      final fonte = _FonteFalsa([
        for (var i = 0; i < 40; i++) _c('$i', nome: 'Pessoa $i', dia: 2),
        _c('z', nome: 'Zélia', email: 'zelia@x.com', dia: 1),
      ]);
      await t.pumpWidget(_app(fonte));
      await t.pumpAndSettle();
      expect(find.text('Zélia'), findsNothing);
      await t.enterText(find.byType(TextField), 'zel');
      await t.pumpAndSettle();
      expect(find.text('Zélia'), findsOneWidget);
      expect(find.text('Pessoa 1'), findsNothing);
      await t.enterText(find.byType(TextField), 'ninguem');
      await t.pumpAndSettle();
      expect(find.text(textoBuscaVazia), findsOneWidget);
    });

    testWidgets('tocar abre o cliente', (t) async {
      ClienteDaLoja? aberto;
      final fonte = _FonteFalsa([_c('1', nome: 'Ana')]);
      await t.pumpWidget(_app(fonte, aoAbrir: (c) => aberto = c));
      await t.pumpAndSettle();
      await t.tap(find.text('Ana'));
      expect(aberto?.uid, '1');
    });

    testWidgets('vazia: convida a divulgar e copia o endereço', (t) async {
      String? copiado;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiado = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      await t.pumpWidget(_app(_FonteFalsa([])));
      await t.pumpAndSettle();
      expect(find.text(textoVazia), findsOneWidget);
      await t.tap(find.text('Copiar endereço'));
      await t.pumpAndSettle();
      expect(copiado, 'https://lojas.inforizz.com/armarinhosdaju');
      expect(find.text('Endereço copiado.'), findsOneWidget);
    });

    testWidgets('sem rede: avisa e tenta de novo', (t) async {
      final fonte = _FonteFalsa([_c('1', nome: 'Ana')])
        ..erro = Exception('rede');
      await t.pumpWidget(_app(fonte));
      await t.pumpAndSettle();
      expect(find.text(textoSemRede), findsOneWidget);
      fonte.erro = null;
      await t.tap(find.text('Tentar de novo'));
      await t.pumpAndSettle();
      expect(find.text('Ana'), findsOneWidget);
    });

    testWidgets('a regra recusou: aviso de permissão', (t) async {
      final fonte = _FonteFalsa([])..erro = const SemPermissao();
      await t.pumpWidget(_app(fonte));
      await t.pumpAndSettle();
      expect(find.text(textoSemPermissao), findsOneWidget);
    });

    testWidgets('permissão tirada com a tela aberta: a lista some', (t) async {
      final fonte = _FonteFalsa([_c('1', nome: 'Ana')]);
      await t.pumpWidget(_app(fonte));
      await t.pumpAndSettle();
      expect(find.text('Ana'), findsOneWidget);
      await t.pumpWidget(_app(fonte, podeVer: false));
      await t.pumpAndSettle();
      expect(find.text('Ana'), findsNothing);
      expect(find.text(textoSemPermissao), findsOneWidget);
    });

    testWidgets('recarregar com uma página a caminho joga a velha fora', (
      t,
    ) async {
      final fonte = _FonteFalsa([
        for (var i = 0; i < 60; i++) _c('v$i', nome: 'Velho $i', dia: 1),
      ])..segura = Completer<void>();
      await t.pumpWidget(_app(fonte));
      await t.pumpAndSettle();
      // Rola até o fim: a 2ª página (Velho 30 a 59) fica presa no caminho.
      await t.drag(find.byType(ListView), const Offset(0, -5000));
      await t.pump();
      // A loja mudou; volta ao topo e puxa para atualizar.
      fonte.todos
        ..clear()
        ..addAll([
          for (var i = 0; i < 30; i++) _c('n$i', nome: 'Novo $i', dia: 1),
        ]);
      await t.drag(find.byType(ListView), const Offset(0, 5000));
      await t.pump();
      await t.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      fonte.segura!.complete();
      fonte.segura = null;
      await t.pumpAndSettle();
      expect(find.text('30 clientes'), findsOneWidget);
      for (var passo = 0; passo < 15; passo++) {
        expect(find.textContaining('Velho'), findsNothing);
        await t.drag(find.byType(ListView), const Offset(0, -300));
        await t.pumpAndSettle();
      }
      expect(find.text('Novo 29'), findsOneWidget);
    });
  });
}
