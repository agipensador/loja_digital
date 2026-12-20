import 'dart:async';

import 'package:app_loja_digital/helpers/br_format.dart';
import 'package:app_loja_digital/models/address.dart';
import 'package:app_loja_digital/models/vendedor.dart';
import 'package:app_loja_digital/screens/dados_da_loja/dados_da_loja_screen.dart';
import 'package:app_loja_digital/screens/home/components/rodape_da_loja.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const cpfValido = '52998224725';

Vendedor ju({String tipo = Vendedor.tipoCpf, String doc = cpfValido}) =>
    Vendedor(
      tipo: tipo,
      documento: doc,
      nome: 'Juliana Souza',
      endereco: Address(
        street: 'Rua das Flores',
        number: '10',
        district: 'Centro',
        city: 'Canoas',
        state: 'RS',
        zipCode: '92010000',
      ),
      contato: '51999998888',
    );

Future<void> abrirFormulario(
  WidgetTester t, {
  Vendedor? inicial,
  required Future<void> Function(Map<String, dynamic>) gravar,
}) async {
  t.view.physicalSize = const Size(900, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: FormularioDoVendedor(inicial: inicial, gravar: gravar),
      ),
    ),
  );
}

void main() {
  group('CNPJ', () {
    test('numérico e com letras (exemplo da Receita) valem', () {
      expect(Br.isValidCnpj('11.222.333/0001-81'), isTrue);
      expect(Br.isValidCnpj('12.ABC.345/01DE-35'), isTrue);
      expect(Br.isValidCnpj('12abc34501de35'), isTrue);
    });

    test('dígito errado, repetido, tamanho ou letra no fim não valem', () {
      expect(Br.isValidCnpj('11.222.333/0001-82'), isFalse);
      expect(Br.isValidCnpj('00.000.000/0000-00'), isFalse);
      expect(Br.isValidCnpj('1122233300018'), isFalse);
      expect(Br.isValidCnpj('12ABC34501DE3A'), isFalse);
    });

    test('formato e máscara', () {
      expect(Br.cnpj('12abc34501de35'), '12.ABC.345/01DE-35');
      final m = CnpjFormatter().formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(text: '12abc34501deX35999'),
      );
      expect(m.text, '12.ABC.345/01DE-35');
    });
  });

  group('vendedor', () {
    test('grava só dígitos (CPF) e maiúsculas (CNPJ)', () {
      expect(ju(doc: '529.982.247-25').toMap()['documento'], cpfValido);
      expect(
        ju(tipo: Vendedor.tipoCnpj, doc: '12.abc.345/01de-35').toMap(),
        containsPair('documento', '12ABC34501DE35'),
      );
    });

    test('lê do documento da loja; sem o campo, nada', () {
      expect(Vendedor.deDocumento(null), isNull);
      final v = Vendedor.deDocumento(ju().toMap())!;
      expect(v.completo, isTrue);
      expect(v.documentoFormatado, 'CPF 529.982.247-25');
      expect(v.contatoFormatado, '(51) 99999-8888');
      expect(
        v.enderecoEmLinha,
        'Rua das Flores, 10 - Centro - Canoas/RS - CEP 92010-000',
      );
    });

    test('contato: e-mail ou telefone com DDD', () {
      expect(conferirContato('ju@loja.com'), isNull);
      expect(conferirContato('(51) 3333-4444'), isNull);
      expect(conferirContato('ju@'), isNotNull);
      expect(conferirContato('9999'), isNotNull);
      expect(conferirContato(''), isNotNull);
    });
  });

  group('rodapé', () {
    testWidgets('com os dados, mostra quem vende', (t) async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: RodapeDaLoja(ju()))));
      expect(find.text('Juliana Souza'), findsOneWidget);
      expect(find.text('CPF 529.982.247-25'), findsOneWidget);
    });

    testWidgets('sem dados ou com documento inválido, não aparece', (t) async {
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: RodapeDaLoja(null))),
      );
      expect(find.byType(Text), findsNothing);
      await t.pumpWidget(
        MaterialApp(home: Scaffold(body: RodapeDaLoja(ju(doc: '11111111111')))),
      );
      expect(find.byType(Text), findsNothing);
    });
  });

  group('só o dono', () {
    testWidgets('quem não é dono não vê o formulário', (t) async {
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: CorpoDosDadosDaLoja(dono: false)),
        ),
      );
      expect(find.byType(FormularioDoVendedor), findsNothing);
      expect(find.textContaining('Só o dono'), findsOneWidget);
    });
  });

  group('formulário', () {
    testWidgets('mostra o aviso e grava o vendedor', (t) async {
      Map<String, dynamic>? gravado;
      await abrirFormulario(
        t,
        inicial: ju(doc: ''),
        gravar: (v) async => gravado = v,
      );
      expect(find.text(FormularioDoVendedor.aviso), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('campo_documento')),
        cpfValido,
      );
      await t.enterText(find.byKey(const ValueKey('campo_nome')), 'Juliana');
      await t.enterText(
        find.byKey(const ValueKey('campo_contato')),
        'ju@loja.com',
      );
      await t.tap(find.text('Salvar'));
      await t.pumpAndSettle();
      expect(gravado?['documento'], cpfValido);
      expect(gravado?['tipo'], 'cpf');
      expect(find.text('Dados da loja salvos.'), findsOneWidget);
    });

    testWidgets('CPF inválido não grava', (t) async {
      var gravou = false;
      await abrirFormulario(t, gravar: (_) async => gravou = true);
      await t.enterText(
        find.byKey(const ValueKey('campo_documento')),
        '11111111111',
      );
      await t.enterText(find.byKey(const ValueKey('campo_nome')), 'Juliana');
      await t.enterText(find.byKey(const ValueKey('campo_contato')), 'a@b.co');
      await t.tap(find.text('Salvar'));
      await t.pumpAndSettle();
      expect(gravou, isFalse);
      expect(find.text('CPF inválido'), findsOneWidget);
    });

    testWidgets('trocar de CPF para CNPJ limpa o número', (t) async {
      await abrirFormulario(t, inicial: ju(), gravar: (_) async {});
      expect(find.text('529.982.247-25'), findsOneWidget);
      await t.tap(find.text('CNPJ'));
      await t.pumpAndSettle();
      final campo = t.widget<TextFormField>(
        find.byKey(const ValueKey('campo_documento')),
      );
      expect(campo.controller!.text, isEmpty);
      expect(find.text('Razão social'), findsOneWidget);
    });

    testWidgets('sem rede: avisa e deixa tentar de novo', (t) async {
      await abrirFormulario(
        t,
        inicial: ju(),
        gravar: (_) async => throw TimeoutException('sem rede'),
      );
      await t.tap(find.text('Salvar'));
      await t.pumpAndSettle();
      expect(find.text('Sem conexão. Tente de novo.'), findsOneWidget);
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
    });
  });
}
