// Site único (L7): a página da plataforma, quando não há loja para abrir.
import 'package:app_loja_digital/core/endereco_loja.dart';
import 'package:app_loja_digital/screens/plataforma/plataforma_app.dart';
import 'package:app_loja_digital/screens/start_store/criar_loja_screen.dart';
import 'package:app_loja_digital/services/criacao_de_loja.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<String> abertos;

  setUp(() => abertos = []);

  Widget app(
    AberturaDoSite abertura, {
    String? slug,
    bool falhou = false,
    String? tentarDeNovoEm,
  }) => PlataformaApp(
    abertura: abertura,
    slug: slug,
    falhou: falhou,
    tentarDeNovoEm: tentarDeNovoEm,
    abrir: abertos.add,
    criacaoDeLoja: _SemConta(),
  );

  testWidgets('raiz: criar a loja ou ver a loja modelo', (tester) async {
    await tester.pumpWidget(app(AberturaDoSite.raiz));
    await tester.pumpAndSettle();

    expect(find.text('InfoRizz Lojas'), findsOneWidget);
    await tester.tap(find.text('Ver a loja modelo'));
    expect(abertos, ['/aal']);

    await tester.tap(find.text('Criar minha loja'));
    await tester.pumpAndSettle();
    expect(find.byType(CriarLojaScreen), findsOneWidget);
  });

  testWidgets('loja que não existe: diz o endereço e leva a criar', (
    tester,
  ) async {
    await tester.pumpWidget(app(AberturaDoSite.naoEncontrada, slug: 'xyz'));
    await tester.pumpAndSettle();

    expect(find.text('Loja não encontrada'), findsOneWidget);
    expect(find.textContaining('/xyz'), findsOneWidget);

    await tester.tap(find.text('Ir para o início'));
    expect(abertos, ['/']);

    await tester.tap(find.text('Criar minha loja'));
    await tester.pumpAndSettle();
    expect(find.byType(CriarLojaScreen), findsOneWidget);
  });

  testWidgets('sem internet: tenta de novo no mesmo endereço', (tester) async {
    await tester.pumpWidget(
      app(AberturaDoSite.loja, slug: 'aal', falhou: true),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Não foi possível abrir a loja'),
      findsOneWidget,
    );
    await tester.tap(find.text('Tentar de novo'));
    expect(abertos, ['/aal']);
  });

  testWidgets('tentar de novo volta ao link inteiro', (tester) async {
    await tester.pumpWidget(
      app(
        AberturaDoSite.loja,
        slug: 'aal',
        falhou: true,
        tentarDeNovoEm: '/aal#/produto/abc',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tentar de novo'));
    expect(abertos, ['/aal#/produto/abc']);
  });
}

/// "Criar minha loja" sem Firebase: ninguém logado.
class _SemConta implements CriacaoDeLoja {
  @override
  Future<ContaDoLojista?> contaAtual() async => null;

  // L32: fora do site, sem "Entrar com Google".
  @override
  bool get googleDisponivel => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
