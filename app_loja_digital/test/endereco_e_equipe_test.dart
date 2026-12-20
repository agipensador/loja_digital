import 'package:app_loja_digital/core/endereco_da_loja.dart';
import 'package:app_loja_digital/screens/team/components/como_por_na_equipe.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// L43: o endereço que se copia é o que funciona hoje, e a Equipe explica
/// como pôr alguém.
void main() {
  group('endereço da loja', () {
    test('no site único: o endereço em que o site está aberto + a loja', () {
      expect(
        enderecoDaLoja(
          'armarinhosdaju',
          base: Uri.parse('https://loja-digital-ju0714-lojas.web.app/aal/x'),
          multiLoja: true,
        ),
        'https://loja-digital-ju0714-lojas.web.app/armarinhosdaju',
      );
    });

    test('no site de uma loja só: a raiz', () {
      expect(
        enderecoDaLoja(
          'loja_ju',
          base: Uri.parse('https://loja-ju.web.app/produtos'),
          multiLoja: false,
        ),
        'https://loja-ju.web.app',
      );
    });

    test('no site de uma loja só numa pasta: a pasta', () {
      expect(
        enderecoDaLoja(
          'loja_ju',
          base: Uri.parse('https://host.web.app/loja-ju/#/produtos'),
          multiLoja: false,
        ),
        'https://host.web.app/loja-ju/',
      );
      expect(
        enderecoDaLoja(
          'loja_ju',
          base: Uri.parse('https://host.web.app/loja-ju/index.html'),
          multiLoja: false,
        ),
        'https://host.web.app/loja-ju/',
      );
    });

    test('fora do site: o domínio da plataforma', () {
      expect(
        enderecoDaLoja('aal', base: Uri.parse('file:///app'), multiLoja: true),
        'https://lojas.inforizz.com/aal',
      );
    });
  });

  testWidgets('Equipe: três passos e copiar o endereço', (t) async {
    final copiado = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copiado.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ComoPorNaEquipe(endereco: 'https://exemplo.web.app/aal'),
        ),
      ),
    );
    expect(find.text(ComoPorNaEquipe.passo1), findsOneWidget);
    expect(find.text(ComoPorNaEquipe.passo2), findsOneWidget);
    expect(find.text(ComoPorNaEquipe.passo3), findsOneWidget);
    await t.tap(find.text('Copiar endereço'));
    await t.pump();
    expect(copiado, ['https://exemplo.web.app/aal']);
    expect(find.text('Endereço copiado.'), findsOneWidget);
  });
}
