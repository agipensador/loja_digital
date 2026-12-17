// Revisão da L34 (16/12): o nome da loja nova no topo e o aviso quando o
// item não entra no carrinho. Sem Firebase.

import 'dart:async';

import 'package:app_loja_digital/models/theme_manager.dart';
import 'package:app_loja_digital/screens/product/product_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ThemeManager tema({Map<String, dynamic>? aparencia, String? loja}) =>
    ThemeManager(
      lerAparencia: () async => aparencia,
      lerNomeDaLoja: () async => loja,
    );

void main() {
  group('nome da vitrine', () {
    test('ordem: Aparência, depois o nome da loja, depois o padrão', () {
      expect(
        nomeDaVitrine(aparencia: 'Ju Aviamentos', loja: 'Ju'),
        'Ju Aviamentos',
      );
      expect(
        nomeDaVitrine(aparencia: null, loja: 'Armarinhos da Ju'),
        'Armarinhos da Ju',
      );
      expect(
        nomeDaVitrine(aparencia: '  ', loja: 'Armarinhos da Ju'),
        'Armarinhos da Ju',
      );
      expect(nomeDaVitrine(), ThemeManager.nomePadrao);
    });

    test('"Loja Digital" gravado por engano na Aparência não vale', () {
      expect(
        nomeDaVitrine(aparencia: 'Loja Digital', loja: 'Armarinhos da Ju'),
        'Armarinhos da Ju',
      );
    });

    test('enquanto carrega, vazio: não pisca "Loja Digital"', () {
      expect(nomeDaVitrine(carregou: false), '');
      final t = tema(loja: 'Armarinhos da Ju');
      expect(t.storeName, '');
    });

    test('loja recém-criada, sem Aparência salva: o nome dela', () async {
      final t = tema(loja: 'Armarinhos da Ju');
      await Future<void>.delayed(Duration.zero);
      expect(t.storeName, 'Armarinhos da Ju');
    });

    test('a Aparência salva continua mandando', () async {
      final t = tema(aparencia: {'storeName': 'Ju Aviamentos'}, loja: 'Ju');
      await Future<void>.delayed(Duration.zero);
      expect(t.storeName, 'Ju Aviamentos');
    });

    test('sem nome nenhum (ou leitura que falhou): o padrão', () async {
      final t = ThemeManager(
        lerAparencia: () async => throw Exception('sem rede'),
        lerNomeDaLoja: () async => null,
      );
      await Future<void>.delayed(Duration.zero);
      expect(t.storeName, ThemeManager.nomePadrao);
    });

    test(
      'salvar sem mexer no nome não grava nome (nem "Loja Digital")',
      () async {
        final t = tema(loja: 'Armarinhos da Ju');
        await Future<void>.delayed(Duration.zero);
        expect(t.aparenciaParaSalvar().containsKey('storeName'), isFalse);
        final vazia = tema();
        await Future<void>.delayed(Duration.zero);
        expect(vazia.storeName, ThemeManager.nomePadrao);
        expect(vazia.aparenciaParaSalvar().containsKey('storeName'), isFalse);
      },
    );

    test(
      'nome digitado na Aparência é gravado; apagado, volta ao da loja',
      () async {
        final t = tema(loja: 'Armarinhos da Ju');
        await Future<void>.delayed(Duration.zero);
        t.setStoreName('Ju Aviamentos');
        expect(t.storeName, 'Ju Aviamentos');
        expect(t.aparenciaParaSalvar()['storeName'], 'Ju Aviamentos');
        t.setStoreName('');
        expect(t.storeName, 'Armarinhos da Ju');
        expect(t.aparenciaParaSalvar().containsKey('storeName'), isFalse);
        t.setStoreName('Loja Digital');
        expect(t.aparenciaParaSalvar().containsKey('storeName'), isFalse);
      },
    );
  });

  group('aviso quando não entra no carrinho', () {
    Future<void> montar(WidgetTester tester, Future<bool> gravacao) async {
      await tester.pumpWidget(
        MaterialApp(
          routes: {'/cart': (_) => const Scaffold(body: Text('Carrinho'))},
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed: () {
                      avisarSeNaoEntrou(
                        gravacao,
                        ScaffoldMessenger.of(context),
                      );
                      Navigator.of(context).pushNamed('/cart');
                    },
                    child: const Text('Adicionar'),
                  ),
                ),
          ),
        ),
      );
      await tester.tap(find.text('Adicionar'));
      await tester.pumpAndSettle();
      expect(find.text('Carrinho'), findsOneWidget);
    }

    testWidgets('falhou: a mensagem aparece já no carrinho', (tester) async {
      final c = Completer<bool>();
      await montar(tester, c.future);
      c.complete(false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text(textoNaoEntrouNoCarrinho), findsOneWidget);
    });

    testWidgets('exceção solta também vira a mensagem', (tester) async {
      final c = Completer<bool>();
      await montar(tester, c.future);
      c.completeError(Exception('sem rede'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text(textoNaoEntrouNoCarrinho), findsOneWidget);
    });

    testWidgets('entrou: nenhuma mensagem', (tester) async {
      final c = Completer<bool>();
      await montar(tester, c.future);
      c.complete(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text(textoNaoEntrouNoCarrinho), findsNothing);
    });
  });
}
