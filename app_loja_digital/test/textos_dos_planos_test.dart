import 'package:app_loja_digital/models/plan.dart';
import 'package:app_loja_digital/services/chatbot.dart';
import 'package:flutter_test/flutter_test.dart';

/// L14 (dono, 08/12): a Loja única é site; o app com a marca da loja é de um
/// plano mais alto, ainda sem preço. Nenhum texto de plano promete app.
void main() {
  const quemQuerLoja = ChatContext(
    storeName: 'Inforizz',
    locations: [],
    zones: [],
    isTeam: false,
    isPlatformStore: true,
  );

  /// Promessas que existiam antes da L14 e não podem voltar.
  final promessas = <RegExp>[
    RegExp(r'app (e site|com a sua marca)', caseSensitive: false),
    RegExp(r'Android \+ iPhone', caseSensitive: false),
    RegExp(r'ícone do app', caseSensitive: false),
    RegExp(r'loja com app próprio', caseSensitive: false),
    RegExp(r'app android costuma ser aprovado', caseSensitive: false),
  ];

  test('a Loja única é site e não promete app', () {
    final unica = PlanCatalog.unica.description;
    expect(unica, contains('site'));
    expect(unica.toLowerCase(), isNot(contains('app')));
  });

  test('preços e limites não mudaram', () {
    expect(PlanCatalog.unica.price, 29.90);
    expect(PlanCatalog.unica.maxLocations, 1);
    expect(PlanCatalog.multilojas.price, 59.90);
    expect(PlanCatalog.multilojas.maxLocations, 2);
    expect(PlanCatalog.multilojasPlus.price, 119.90);
    expect(PlanCatalog.multilojasPlus.maxLocations, 5);
  });

  test('a lista de planos do atendimento traz o "em breve" do app', () {
    final precos = Chatbot.byId('p_precos')!.answer(quemQuerLoja).text;
    expect(precos, contains(PlanCatalog.appProprioEmBreve));
    expect(precos, contains('site'));
  });

  test('nenhuma resposta para quem quer loja promete app', () {
    final respostas = [
      for (final i in Chatbot.intents)
        if (i.audience == ChatAudience.prospect)
          '${i.question}\n${i.answer(quemQuerLoja).text}',
    ];
    expect(respostas, isNotEmpty);
    for (final r in respostas) {
      for (final p in promessas) {
        expect(p.hasMatch(r), isFalse, reason: 'promete app: $r');
      }
    }
  });

  test('onde o atendimento fala de app próprio, diz que é em breve', () {
    for (final i in Chatbot.intents) {
      final texto = i.answer(quemQuerLoja).text;
      if (texto.toLowerCase().contains('app próprio')) {
        expect(texto, contains('em breve, no plano com app'), reason: i.id);
      }
    }
  });
}
