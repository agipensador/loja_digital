// L31: uma conta, um cadastro por loja — a ordem das gravações, o que vai no
// cadastro, as falhas do "Entrar", a equipe, a exclusão em todas as lojas e
// as respostas atrasadas depois de trocar de conta. Banco falso, sem Firebase.
import 'dart:async';

import 'package:app_loja_digital/common/entrar_na_loja.dart';
import 'package:app_loja_digital/models/cadastro_na_loja.dart';
import 'package:app_loja_digital/models/user.dart';
import 'package:app_loja_digital/screens/legal/legal_screen.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _BancoFalso implements BancoDoCadastro {
  final Map<String, Map<String, dynamic>> perfis = {};
  final Map<String, Map<String, dynamic>> cadastros = {};
  final List<String> chamadas = [];

  /// Falha a partir desta chamada ('lerPerfil', 'marcarLoja', ...).
  final Map<String, Object> falhas = {};

  /// Segura a chamada até completar (para o "sem rede" da web).
  final Map<String, Completer<void>> segurar = {};

  Future<void> _passo(String nome) async {
    chamadas.add(nome);
    final s = segurar[nome];
    if (s != null) await s.future;
    final f = falhas[nome];
    if (f != null) throw f;
  }

  @override
  Object get agora => 'AGORA';

  @override
  Future<Map<String, dynamic>?> lerPerfil(String uid) async {
    await _passo('lerPerfil');
    return perfis[uid];
  }

  @override
  Future<void> marcarLoja(
    String uid,
    String loja, {
    Map<String, dynamic> perfil = const {},
  }) async {
    await _passo('marcarLoja:$loja');
    final p = perfis.putIfAbsent(uid, () => {})..addAll(perfil);
    final lojas = List<String>.from(p['lojas'] as List? ?? const []);
    if (!lojas.contains(loja)) lojas.add(loja);
    p['lojas'] = lojas;
  }

  @override
  Future<Map<String, dynamic>?> lerCadastro(String loja, String uid) async {
    await _passo('lerCadastro:$loja');
    return cadastros['$loja/$uid'];
  }

  @override
  Future<void> gravarCadastro(
    String loja,
    String uid,
    Map<String, dynamic> dados, {
    required bool novo,
  }) async {
    await _passo('${novo ? 'criar' : 'atualizar'}:$loja');
    // A regra: o perfil tem de existir e a loja já estar na lista.
    final lojas = perfis[uid]?['lojas'] as List?;
    if (lojas == null || !lojas.contains(loja)) {
      throw StateError('cadastro sem a loja em users/{uid}.lojas');
    }
    if (novo) {
      cadastros['$loja/$uid'] = Map.of(dados);
    } else {
      cadastros['$loja/$uid'] = {...?cadastros['$loja/$uid'], ...dados};
    }
  }

  @override
  Future<void> apagarCadastro(String loja, String uid) async {
    await _passo('apagar:$loja');
    cadastros.remove('$loja/$uid');
  }
}

const _ana = ContaQueEntra(
  uid: 'u1',
  nome: ' Ana ',
  email: 'Ana@Exemplo.com',
  emailVerificado: false,
);

void main() {
  group('textos da ficha', () {
    test('pergunta e aviso, sem mudar uma palavra', () {
      expect(
        perguntaDeEntrar('Armarinhos da Ju', 'Ana'),
        'Entrar na Armarinhos da Ju como Ana?',
      );
      expect(
        avisoDeEntrar,
        'A loja vai ver o seu nome, o seu e-mail e os pedidos que você '
        'fizer nela.',
      );
      expect(botaoEntrar, 'Entrar');
      expect(botaoAgoraNao, 'Agora não');
    });

    test('sem nome, a pergunta usa o e-mail', () {
      expect(nomeParaPergunta('  ', 'ana@x.com'), 'ana@x.com');
      expect(nomeParaPergunta(' Ana ', 'ana@x.com'), 'Ana');
    });

    test('trecho novo da Política, sem mudar uma palavra, e a versão sobe', () {
      const trecho =
          'O login é o mesmo em todas as lojas da plataforma. Cada loja só vê '
          'quem escolheu entrar nela como cliente: o nome, o e-mail e os '
          'pedidos feitos nela.';
      expect(trechoLoginUnico, trecho);
      final politica = const LegalScreen(LegalDocument.privacy).body;
      expect(politica, contains(trecho));
      expect(politica, contains('versão 2026-12'));
      expect(User.currentTermsVersion, '2026-12');
    });
  });

  group('o que vai no cadastro', () {
    test('só os campos da regra; e-mail em minúsculas', () {
      final novo = dadosDoCadastro(
        nome: ' Ana ',
        email: ' Ana@Exemplo.COM ',
        emailVerificado: true,
        agora: 'T',
        novo: true,
      );
      expect(novo.keys.toSet(), {
        'name',
        'email',
        'emailVerificado',
        'photoUrl',
        'createdAt',
        'lastSeenAt',
      });
      expect(novo['email'], 'ana@exemplo.com');
      expect(novo['name'], 'Ana');
      expect(novo['emailVerificado'], isTrue);
    });

    test('atualizar não mexe em createdAt', () {
      final visita = dadosDoCadastro(
        nome: 'Ana',
        email: 'a@b.com',
        emailVerificado: false,
        agora: 'T',
      );
      expect(visita.containsKey('createdAt'), isFalse);
      expect(visita['lastSeenAt'], 'T');
    });
  });

  group('Entrar', () {
    test('perfil primeiro, loja na lista, depois o cadastro', () async {
      final banco = _BancoFalso();
      final r = await CadastroNaLoja(banco).entrar('ju', _ana);
      expect(r, ResultadoDeEntrar.entrou);
      expect(banco.chamadas, [
        'lerPerfil',
        'marcarLoja:ju',
        'lerCadastro:ju',
        'criar:ju',
      ]);
      // Sem perfil: nasce com nome e e-mail (a regra exige o perfil).
      expect(banco.perfis['u1']!['name'], 'Ana');
      expect(banco.perfis['u1']!['email'], 'ana@exemplo.com');
      expect(banco.cadastros['ju/u1']!['createdAt'], 'AGORA');
      expect(banco.cadastros['ju/u1']!['emailVerificado'], isFalse);
    });

    test('perfil que já existe não é sobrescrito', () async {
      final banco = _BancoFalso()..perfis['u1'] = {'name': 'Ana Maria'};
      await CadastroNaLoja(banco).entrar('ju', _ana);
      expect(banco.perfis['u1']!['name'], 'Ana Maria');
      expect(banco.perfis['u1']!['lojas'], ['ju']);
    });

    test('uma conta, duas lojas: um cadastro em cada', () async {
      final banco = _BancoFalso();
      final cadastro = CadastroNaLoja(banco);
      await cadastro.entrar('ju', _ana);
      await cadastro.entrar('aal', _ana);
      expect(banco.perfis['u1']!['lojas'], ['ju', 'aal']);
      expect(banco.cadastros.keys, containsAll(['ju/u1', 'aal/u1']));
    });

    test('entrar de novo atualiza, sem criar outra vez', () async {
      final banco = _BancoFalso();
      final cadastro = CadastroNaLoja(banco);
      await cadastro.entrar('ju', _ana);
      banco.chamadas.clear();
      await cadastro.entrar('ju', _ana);
      expect(banco.chamadas.last, 'atualizar:ju');
      expect(banco.cadastros['ju/u1']!['createdAt'], 'AGORA');
    });

    test('conta bloqueada não entra em loja nenhuma', () async {
      final banco = _BancoFalso()..perfis['u1'] = {'blocked': true};
      final r = await CadastroNaLoja(banco).entrar('ju', _ana);
      expect(r, ResultadoDeEntrar.bloqueada);
      expect(fraseDoResultado(r), falhaContaBloqueada);
      expect(banco.chamadas, ['lerPerfil']);
      expect(banco.cadastros, isEmpty);
    });

    test('sem rede: para antes de gravar e diz para tocar de novo', () async {
      final banco =
          _BancoFalso()
            ..falhas['lerPerfil'] = FirebaseException(
              plugin: 'cloud_firestore',
              code: 'unavailable',
            );
      final r = await CadastroNaLoja(banco).entrar('ju', _ana);
      expect(r, ResultadoDeEntrar.semRede);
      expect(fraseDoResultado(r), contains('toque em "Entrar" de novo'));
      expect(banco.chamadas, ['lerPerfil']);
    });

    test(
      'gravação que nunca responde (web sem rede) vira "sem rede"',
      () async {
        final banco = _BancoFalso()..segurar['marcarLoja:ju'] = Completer();
        final r = await CadastroNaLoja(
          banco,
          prazo: const Duration(milliseconds: 10),
        ).entrar('ju', _ana);
        expect(r, ResultadoDeEntrar.semRede);
        expect(banco.cadastros, isEmpty);
      },
    );

    test('loja que nega (fora do ar) tem frase própria', () async {
      final banco =
          _BancoFalso()
            ..falhas['criar:ju'] = FirebaseException(
              plugin: 'cloud_firestore',
              code: 'permission-denied',
            );
      final r = await CadastroNaLoja(banco).entrar('ju', _ana);
      expect(r, ResultadoDeEntrar.lojaNaoAceita);
      expect(fraseDoResultado(r), falhaLojaNaoAceita);
    });

    test('queda entre a lista e o cadastro: a loja fica na lista', () async {
      final banco = _BancoFalso()..falhas['criar:ju'] = StateError('caiu');
      final r = await CadastroNaLoja(banco).entrar('ju', _ana);
      expect(r, ResultadoDeEntrar.erro);
      // A exclusão da conta acha a loja (e passa por ela sem cadastro).
      expect(banco.perfis['u1']!['lojas'], ['ju']);
      expect(banco.cadastros, isEmpty);
    });

    test('atualizar nunca cria cadastro', () async {
      final banco = _BancoFalso()..perfis['u1'] = {'lojas': <String>[]};
      await expectLater(
        CadastroNaLoja(banco).atualizar('ju', _ana),
        throwsA(anything),
      );
      expect(banco.chamadas, ['atualizar:ju']);
      expect(banco.cadastros, isEmpty);
    });
  });

  group('equipe', () {
    test('só entra quem entrou na loja e confirmou o e-mail', () {
      expect(recusaParaEquipe(null), contains('tocar em "Entrar"'));
      expect(
        recusaParaEquipe({'emailVerificado': false}),
        contains('ainda não confirmou o e-mail'),
      );
      expect(recusaParaEquipe({'email': 'a@b.com'}), isNotNull);
      expect(recusaParaEquipe({'emailVerificado': true}), isNull);
    });
  });

  group('excluir a conta', () {
    test('apaga o cadastro em todas as lojas da lista e na aberta', () async {
      final banco = _BancoFalso();
      final cadastro = CadastroNaLoja(banco);
      await cadastro.entrar('ju', _ana);
      await cadastro.entrar('aal', _ana);
      banco.chamadas.clear();
      await cadastro.apagarDeTodas(
        'u1',
        lojas: banco.perfis['u1']!['lojas'],
        lojaAberta: 'outra',
      );
      expect(banco.chamadas, ['apagar:ju', 'apagar:aal', 'apagar:outra']);
      expect(banco.cadastros, isEmpty);
    });

    test('uma loja falhou: para e relança (o perfil fica)', () async {
      final banco = _BancoFalso()..falhas['apagar:ju'] = StateError('x');
      await expectLater(
        CadastroNaLoja(banco).apagarDeTodas('u1', lojas: ['ju', 'aal']),
        throwsStateError,
      );
      expect(banco.chamadas, ['apagar:ju']);
    });

    test('lista estranha ou vazia não derruba', () {
      expect(lojasParaApagar(null, 'ju'), ['ju']);
      expect(lojasParaApagar('ju', null), isEmpty);
      expect(lojasParaApagar(['ju', '', 3, 'ju', 'aal'], 'aal'), ['ju', 'aal']);
    });
  });

  group('troca de conta com a tela aberta', () {
    test('mesma conta e loja não recarrega', () {
      final c = ContaDaVez();
      expect(c.trocar('u1', 'ju'), isTrue);
      expect(c.trocar('u1', 'ju'), isFalse);
    });

    test('outra conta, outra loja ou sair recarregam', () {
      final c = ContaDaVez()..trocar('u1', 'ju');
      expect(c.trocar('u2', 'ju'), isTrue);
      expect(c.trocar('u2', 'aal'), isTrue);
      expect(c.trocar(null, 'aal'), isTrue);
    });

    test('resposta atrasada da conta anterior é jogada fora', () async {
      final c = ContaDaVez()..trocar('u1', 'ju');
      final carrinhoNaTela = <String>[];
      final rede = Completer<List<String>>();

      Future<void> carregar(int vez) async {
        final itens = await rede.future;
        if (!c.valeAinda(vez)) return;
        carrinhoNaTela.addAll(itens);
      }

      final carregando = carregar(c.vez);
      c.trocar('u2', 'ju'); // trocou de conta antes de a rede responder
      rede.complete(['linha da conta u1']);
      await carregando;
      expect(carrinhoNaTela, isEmpty);
    });
  });

  group('a pergunta na tela', () {
    Future<bool?> abrir(
      WidgetTester tester,
      Future<String?> Function() aoEntrar,
    ) async {
      bool? resposta;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => TextButton(
                  onPressed: () async {
                    resposta = await showDialog<bool>(
                      context: context,
                      builder:
                          (_) => DialogoEntrarNaLoja(
                            loja: 'Armarinhos da Ju',
                            nome: 'Ana',
                            aoEntrar: aoEntrar,
                          ),
                    );
                  },
                  child: const Text('abrir'),
                ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      return resposta;
    }

    testWidgets('mostra os textos da ficha', (tester) async {
      await abrir(tester, () async => null);
      expect(find.text('Entrar na Armarinhos da Ju como Ana?'), findsOneWidget);
      expect(find.text(avisoDeEntrar), findsOneWidget);
      expect(find.text('Entrar'), findsOneWidget);
      expect(find.text('Agora não'), findsOneWidget);
    });

    testWidgets('"Agora não" fecha sem cadastrar', (tester) async {
      var chamou = false;
      await abrir(tester, () async {
        chamou = true;
        return null;
      });
      await tester.tap(find.text('Agora não'));
      await tester.pumpAndSettle();
      expect(find.byType(DialogoEntrarNaLoja), findsNothing);
      expect(chamou, isFalse);
    });

    testWidgets('sem rede: a frase aparece e dá para tocar de novo', (
      tester,
    ) async {
      var vezes = 0;
      await abrir(tester, () async {
        vezes++;
        return vezes == 1 ? falhaSemRede : null;
      });
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(find.text(falhaSemRede), findsOneWidget);
      expect(find.byType(DialogoEntrarNaLoja), findsOneWidget);

      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(vezes, 2);
      expect(find.byType(DialogoEntrarNaLoja), findsNothing);
    });

    testWidgets('cartão do Perfil: "Agora não" avisa quem mostra', (
      tester,
    ) async {
      var adiou = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CartaoEntrarNaLoja(
              loja: 'AAL',
              nome: 'Ana',
              aoEntrar: () async => falhaContaBloqueada,
              aoAgoraNao: () => adiou = true,
            ),
          ),
        ),
      );
      expect(find.text('Entrar na AAL como Ana?'), findsOneWidget);
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(find.text(falhaContaBloqueada), findsOneWidget);
      await tester.tap(find.text('Agora não'));
      expect(adiou, isTrue);
    });
  });
}
