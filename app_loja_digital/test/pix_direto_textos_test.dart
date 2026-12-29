// L27: Termos, Privacidade e chatbot falam de Pix direto à loja; cartão,
// Mercado Pago e a taxa de R$ 0,99 saem do que o cliente e o lojista leem.
import 'package:app_loja_digital/models/order.dart';
import 'package:app_loja_digital/models/plan.dart';
import 'package:app_loja_digital/models/user.dart';
import 'package:app_loja_digital/screens/legal/legal_screen.dart';
import 'package:app_loja_digital/services/chatbot.dart';
import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:flutter_test/flutter_test.dart';

ChatContext ctx({bool team = false, bool platform = false}) => ChatContext(
  storeName: 'Loja Ju',
  locations: const [],
  zones: const [],
  isTeam: team,
  isPlatformStore: platform,
);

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

/// O que nenhuma tela pode prometer enquanto só há Pix direto.
final promessas = <Pattern>[
  'split',
  '0,99',
  'provedor de pagamento',
  'Conectar Mercado Pago',
  'conta Mercado Pago',
  'pagam com Pix ou cartão',
  RegExp('retém', caseSensitive: false),
];

void naoPromete(String texto, {String onde = ''}) {
  for (final p in promessas) {
    expect(texto.contains(p), isFalse, reason: '$onde fala de "$p"');
  }
}

void main() {
  group('Termos e Privacidade', () {
    final termos = const LegalScreen(LegalDocument.terms).body;
    final lojista = const LegalScreen(LegalDocument.storeTerms).body;
    final privacidade = const LegalScreen(LegalDocument.privacy).body;

    test('§3 dos Termos é o texto aprovado pelo dono, palavra por palavra', () {
      const aprovado =
          'Os preços, o frete e o prazo de entrega são informados antes de '
          'você confirmar o pedido. O pagamento é feito por Pix diretamente à '
          'loja, que confirma o recebimento. A InfoRizz não recebe, não guarda '
          'e não repassa o valor das compras. Cancelamento, devolução e '
          'reembolso são tratados com a loja, conforme a legislação do '
          'consumidor.';
      expect(termosPedidosEPagamentos, aprovado);
      expect(termos, contains('3. Pedidos e pagamentos\n$aprovado'));
      naoPromete(termos, onde: 'Termos');
    });

    test(
      'termos do lojista: o trecho aprovado no lugar do split e da taxa',
      () {
        const aprovado =
            'No Pix direto, o valor cai na sua conta e não há taxa por pedido. '
            'Você confirma o pagamento no painel e responde pela venda, pela '
            'entrega e pelo reembolso.';
        expect(termosDoLojistaPixDireto, aprovado);
        expect(lojista, contains('2. Recebimento das vendas\n$aprovado'));
        expect(lojista, contains('3. Limites de uso'));
        expect(lojista, contains('4. Período gratuito'));
        expect(lojista, isNot(contains('Taxa de serviço por pedido')));
        expect(lojista, contains('• Formas: $formasDaMensalidade'));
        expect(lojista, isNot(contains('cartão')));
        naoPromete(lojista, onde: 'Termos do lojista');
      },
    );

    test('as cláusulas dos três seguem 1, 2, 3… sem pular número', () {
      for (final t in [termos, lojista, privacidade]) {
        final numeros =
            RegExp(
              r'^(\d+)\. ',
              multiLine: true,
            ).allMatches(t).map((m) => int.parse(m.group(1)!)).toList();
        expect(numeros, List.generate(numeros.length, (i) => i + 1));
      }
    });

    test('Privacidade: pagamento direto à loja, sem provedor', () {
      expect(
        privacidade,
        contains(
          'O pagamento é direto à loja; não guardamos dados de pagamento.',
        ),
      );
      naoPromete(privacidade, onde: 'Privacidade');
    });

    test('a versão subiu e aparece nos três', () {
      expect(User.currentTermsVersion, '2026-12-21');
      for (final t in [termos, lojista, privacidade]) {
        expect(t, contains('versão 2026-12-21'));
      }
    });
  });

  group('chatbot', () {
    test(
      '"como eu pago?": combinado com a loja, sem cartão nem Mercado Pago',
      () {
        final r = Chatbot.reply('como eu pago?', ctx());
        expect(r.intent?.id, 'pagamento');
        final texto = r.intent!.answer(ctx()).text;
        expect(texto, contains('combinado direto com a loja'));
        expect(texto, isNot(contains('cartão')));
        expect(texto, isNot(contains('Mercado Pago')));
      },
    );

    test('nenhuma resposta, de cliente, equipe ou interessado, promete', () {
      for (final c in [ctx(), ctx(team: true), ctx(platform: true)]) {
        for (final i in Chatbot.forContext(c)) {
          naoPromete(i.answer(c).text, onde: 'chatbot "${i.id}"');
        }
      }
    });

    test('lojista: como recebo — Pix direto, sem taxa', () {
      final texto = Chatbot.byId('t_mp')!.answer(ctx(team: true)).text;
      expect(texto, contains('não há taxa por pedido'));
    });

    test(
      'pedido esperando pagamento: a loja confirma, mande o comprovante',
      () {
        final o = Order.fromDocument(
          _Doc('7', {
            'status': Status.pendingPayment.index,
            'price': 20,
            'date': Timestamp.fromDate(DateTime(2026, 12, 21)),
            'shipping': {'method': ''},
          }),
        );
        final texto = Chatbot.describeOrder(o);
        expect(texto, contains('mande o comprovante pelo WhatsApp da loja'));
        expect(texto, isNot(contains('alguns minutos')));
      },
    );
  });

  test('sem taxa por pedido no Pix direto', () {
    expect(PlatformBilling.taxaNoPixDireto, 0);
  });
}
