import 'package:app_loja_digital/admin/admin_dashboard.dart';
import 'package:app_loja_digital/models/conexao_a2.dart';
import 'package:app_loja_digital/models/store_account.dart';
import 'package:app_loja_digital/screens/a2_publish/a2_publish_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// L11 — "Conectar ao A2": o lojista pede, o painel-mestre guarda a chave.
class _ServicoFalso implements ServicoConexaoA2 {
  final chamadas = <String>[];
  String? chaveRecebida;
  String? nomeRecebido;
  FalhaNaConexaoA2? falha;

  @override
  Future<EstadoA2> pedir(String storeId) async {
    chamadas.add('pedir $storeId');
    return EstadoA2.pedido;
  }

  @override
  Future<EstadoA2> guardarChave(
    String storeId, {
    required String chave,
    String storeKey = '',
  }) async {
    chamadas.add('guardar $storeId');
    if (falha != null) throw falha!;
    chaveRecebida = chave;
    nomeRecebido = storeKey;
    return EstadoA2.conectada;
  }

  @override
  Future<int> desconectar(String storeId) async {
    chamadas.add('desconectar $storeId');
    return 2;
  }
}

// ignore: subtype_of_sealed_class
class _Doc implements DocumentSnapshot<Map<String, dynamic>> {
  _Doc(this.id, this._data);
  @override
  final String id;
  final Map<String, dynamic> _data;
  @override
  Map<String, dynamic> data() => _data;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('ConexaoA2', () {
    test('lê a situação gravada pelas funções', () {
      final em = DateTime(2026, 12, 11, 10);
      final c = ConexaoA2.fromMap({
        'estado': 'pedido',
        'em': Timestamp.fromDate(em),
        'por': 'u1',
      });
      expect(c.estado, EstadoA2.pedido);
      expect(c.em, em);
      expect(c.podePedir, isFalse);
      expect(c.conectada, isFalse);
    });

    test('sem campo, campo estranho ou estado desconhecido: sem conexão', () {
      for (final dados in [
        null,
        'x',
        <String, dynamic>{},
        {'estado': 'ok'},
      ]) {
        final c = ConexaoA2.fromMap(dados);
        expect(c.estado, EstadoA2.semConexao, reason: '$dados');
        expect(c.podePedir, isTrue);
      }
    });

    test('desconectada pode pedir de novo; conectada não', () {
      expect(ConexaoA2.fromMap({'estado': 'desconectada'}).podePedir, isTrue);
      expect(ConexaoA2.fromMap({'estado': 'conectada'}).podePedir, isFalse);
      expect(ConexaoA2.fromMap({'estado': 'conectada'}).conectada, isTrue);
    });

    test('a loja lê a2Connection e não a grava de volta', () {
      final loja = StoreAccount.fromDocument(
        _Doc('aal', {
          'name': 'AAL',
          'a2Connection': {'estado': 'conectada'},
        }),
      );
      expect(loja.conexaoA2.conectada, isTrue);
      expect(loja.toMap().containsKey('a2Connection'), isFalse);
    });
  });

  group('Publicar no A2 sem conexão', () {
    Future<void> montar(
      WidgetTester tester,
      ConexaoA2 conexao, {
      VoidCallback? onPedir,
      bool ocupado = false,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PainelDeConexaoA2(
            conexao: conexao,
            ocupado: ocupado,
            onPedir: onPedir ?? () {},
          ),
        ),
      ),
    );

    testWidgets('nunca pediu: explica e mostra "Conectar ao A2"', (t) async {
      var pediu = 0;
      await montar(t, const ConexaoA2(), onPedir: () => pediu++);
      expect(find.text('Conectar ao A2'), findsOneWidget);
      await t.tap(find.text('Conectar ao A2'));
      expect(pediu, 1);
    });

    testWidgets('enquanto pede, o botão não responde', (t) async {
      var pediu = 0;
      await montar(t, const ConexaoA2(), onPedir: () => pediu++, ocupado: true);
      await t.tap(find.byType(FilledButton));
      expect(pediu, 0);
    });

    testWidgets('pedido: mostra a data e nenhum botão', (t) async {
      await montar(
        t,
        ConexaoA2(estado: EstadoA2.pedido, em: DateTime(2026, 12, 11)),
      );
      expect(find.textContaining('Pedido enviado em 11/12/2026'), findsOne);
      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('desconectada: diz e deixa pedir de novo', (t) async {
      await montar(t, const ConexaoA2(estado: EstadoA2.desconectada));
      expect(find.textContaining('desconectada do A2'), findsOneWidget);
      expect(find.text('Conectar ao A2'), findsOneWidget);
    });
  });

  group('Chave do A2 no painel-mestre', () {
    final loja = StoreAccount(
      id: 'aal',
      name: 'Always About Love',
      conexaoA2: const ConexaoA2(estado: EstadoA2.pedido),
    );

    Future<_ServicoFalso> abrir(
      WidgetTester t, {
      _ServicoFalso? servico,
    }) async {
      final s = servico ?? _ServicoFalso();
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (c) => Scaffold(
                  body: TextButton(
                    onPressed:
                        () => showDialog<void>(
                          context: c,
                          builder:
                              (_) => ChaveDoA2Dialog(loja: loja, servico: s),
                        ),
                    child: const Text('abrir'),
                  ),
                ),
          ),
        ),
      );
      await t.tap(find.text('abrir'));
      await t.pumpAndSettle();
      return s;
    }

    testWidgets('a chave vai escondida para a função e o diálogo fecha', (
      t,
    ) async {
      final s = await abrir(t);
      expect(find.textContaining('A loja pediu a conexão'), findsOneWidget);
      final campo = t.widget<TextField>(find.byType(TextField).first);
      expect(campo.obscureText, isTrue);
      await t.enterText(
        find.byType(TextField).first,
        'chave-secreta-de-teste-123',
      );
      await t.enterText(find.byType(TextField).last, 'always-about-love');
      await t.tap(find.text('Salvar e conectar'));
      await t.pumpAndSettle();
      expect(s.chamadas, ['guardar aal']);
      expect(s.chaveRecebida, 'chave-secreta-de-teste-123');
      expect(s.nomeRecebido, 'always-about-love');
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Always About Love: conectada ao A2.'), findsOneWidget);
    });

    testWidgets('erro do servidor: a frase aparece e o diálogo fica', (
      t,
    ) async {
      final s =
          _ServicoFalso()
            ..falha = const FalhaNaConexaoA2('Chave do A2 inválida.');
      await abrir(t, servico: s);
      await t.enterText(find.byType(TextField).first, 'curta');
      await t.tap(find.text('Salvar e conectar'));
      await t.pumpAndSettle();
      expect(find.text('Chave do A2 inválida.'), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      // A chave digitada continua escondida.
      expect(
        t.widget<TextField>(find.byType(TextField).first).obscureText,
        isTrue,
      );
    });
  });
}
