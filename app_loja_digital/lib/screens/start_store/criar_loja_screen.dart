import 'package:app_loja_digital/common/botao_google.dart';
import 'package:app_loja_digital/core/abrir_na_mesma_aba.dart';
import 'package:app_loja_digital/core/sugestao_de_endereco.dart';
import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/l10n/app_localizations.dart';
import 'package:app_loja_digital/models/plan.dart';
import 'package:app_loja_digital/screens/legal/legal_screen.dart';
import 'package:app_loja_digital/screens/start_store/start_store_screen.dart';
import 'package:app_loja_digital/services/criacao_de_loja.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Endereço público do site único (L9 publica).
const String dominioDoSiteUnico = 'lojas.inforizz.com';

/// Para onde a loja recém-criada abre: a vitrine com os primeiros passos.
String caminhoDaLojaNova(String slug) => '/$slug#/primeiros_passos';

/// "Criar minha loja" (L8): conta → e-mail confirmado → nome e endereço →
/// a `criarLoja` do servidor cria a loja já com a pessoa como dona. O
/// caminho antigo (WhatsApp) continua em "Prefiro que a InfoRizz monte".
class CriarLojaScreen extends StatefulWidget {
  const CriarLojaScreen({
    super.key,
    this.planId,
    this.servico,
    this.abrir,
    this.aoTrocarConta,
  });

  /// Plano escolhido antes (chat, tela de planos): vai para o WhatsApp.
  final String? planId;

  /// Sem valor: o Firebase de verdade.
  final CriacaoDeLoja? servico;

  /// Abre um caminho do site na mesma aba. Sem valor: no site único abre
  /// na mesma aba; fora dele, mostra "Sua loja está pronta" com o link.
  final void Function(String caminho)? abrir;

  /// A conta do aparelho mudou (entrou, criou ou saiu). Dentro de uma loja,
  /// o `UserManager` relê a sessão: ele não ouve o Firebase sozinho.
  final VoidCallback? aoTrocarConta;

  @override
  State<CriarLojaScreen> createState() => _CriarLojaScreenState();
}

enum _Etapa { carregando, conta, confirmar, dados, pronta }

class _CriarLojaScreenState extends State<CriarLojaScreen> {
  late final CriacaoDeLoja _servico = widget.servico ?? FirebaseCriacaoDeLoja();

  _Etapa _etapa = _Etapa.carregando;
  ContaDoLojista? _conta;
  LojaCriada? _criada;

  /// Na etapa da conta: criar (padrão) ou entrar numa que já existe.
  bool _jaTenhoConta = false;
  bool _aceitouTermos = false;

  /// Um pedido por vez: toque duplo não cria duas contas nem chama duas vezes.
  bool _ocupado = false;
  String? _erro;
  String? _erroDoEndereco;

  /// `ja_tem_loja`: a loja que esta conta já tem (botão para abrir).
  String? _slugDaMinhaLoja;

  /// Enquanto a pessoa não mexe no endereço, ele acompanha o nome.
  bool _enderecoEditado = false;

  final _nome = TextEditingController();
  final _email = TextEditingController();
  final _senha = TextEditingController();
  final _nomeDaLoja = TextEditingController();
  final _endereco = TextEditingController();

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    for (final c in [_nome, _email, _senha, _nomeDaLoja, _endereco]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _carregar() async {
    ContaDoLojista? conta;
    try {
      conta = await _servico.contaAtual();
    } catch (e) {
      debugPrint('Criar loja: sessão não lida: $e');
    }
    if (!mounted) return;
    _irPara(conta);
  }

  void _irPara(ContaDoLojista? conta) => setState(() {
    _conta = conta;
    _erro = null;
    _etapa =
        conta == null
            ? _Etapa.conta
            : conta.emailConfirmado
            ? _Etapa.dados
            : _Etapa.confirmar;
  });

  /// Roda [acao] com o botão travado e a falha virando texto na tela.
  Future<void> _fazer(Future<void> Function() acao) async {
    if (_ocupado) return;
    setState(() {
      _ocupado = true;
      _erro = null;
      _erroDoEndereco = null;
      _slugDaMinhaLoja = null;
    });
    try {
      await acao();
    } on FalhaNaCriacao catch (f) {
      if (mounted) _mostrarFalha(f);
    } catch (e) {
      debugPrint('Criar loja: $e');
      if (mounted) {
        setState(
          () => _erro = AppLocalizations.of(context).criarLojaErroGenerico,
        );
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  void _mostrarFalha(FalhaNaCriacao f) {
    final t = AppLocalizations.of(context);
    // O servidor diz que falta login ou confirmação: volta à etapa certa.
    if (f.motivoDoServidor == 'sem_login') {
      _irPara(null);
    } else if (f.motivoDoServidor == 'email_nao_confirmado' && _conta != null) {
      _irPara(ContaDoLojista(email: _conta!.email, emailConfirmado: false));
    }
    setState(() {
      _slugDaMinhaLoja = f.slugDaMinhaLoja;
      if (f.doEndereco) {
        _erroDoEndereco = f.fraseDoServidor;
        return;
      }
      _erro = switch (f.motivo) {
        MotivoDaFalha.servidor => f.fraseDoServidor,
        MotivoDaFalha.google => f.fraseDoGoogle,
        MotivoDaFalha.semInternet => t.criarLojaSemInternet,
        MotivoDaFalha.emailEmUso => t.criarLojaEmailEmUso,
        MotivoDaFalha.senhaFraca => t.criarLojaSenhaFraca,
        MotivoDaFalha.emailInvalido => t.criarLojaEmailInvalido,
        MotivoDaFalha.loginInvalido => t.criarLojaLoginInvalido,
        MotivoDaFalha.muitasTentativas => t.criarLojaMuitasTentativas,
        MotivoDaFalha.desconhecido => t.criarLojaErroGenerico,
      };
    });
  }

  Future<void> _entrarOuCriarConta() async {
    final t = AppLocalizations.of(context);
    if (_email.text.trim().isEmpty || _senha.text.isEmpty) {
      setState(() => _erro = t.criarLojaPreenchaEmailSenha);
      return;
    }
    if (!_jaTenhoConta && _nome.text.trim().isEmpty) {
      setState(() => _erro = t.criarLojaDigaSeuNome);
      return;
    }
    await _fazer(() async {
      final conta =
          _jaTenhoConta
              ? await _servico.entrar(email: _email.text, senha: _senha.text)
              : await _servico.criarConta(
                nome: _nome.text,
                email: _email.text,
                senha: _senha.text,
              );
      widget.aoTrocarConta?.call();
      if (mounted) _irPara(conta);
    });
  }

  /// L32: a janela do Google abre na hora (o `_fazer` só trava os botões
  /// antes). Sem perfil com aceite, pergunta; a caixa já marcada vale.
  Future<void> _entrarComGoogle() => _fazer(() async {
    final conta = await _servico.entrarComGoogle(
      pedirAceite: () async {
        if (!_jaTenhoConta && _aceitouTermos) return true;
        if (!mounted) return false;
        return pedirAceiteDosTermos(
          context,
          aoVerTermos: () => _verDocumento(LegalDocument.terms),
          aoVerPrivacidade: () => _verDocumento(LegalDocument.privacy),
        );
      },
    );
    // Fechou a janela ou não aceitou: fica onde estava.
    if (conta == null) return;
    widget.aoTrocarConta?.call();
    if (mounted) _irPara(conta);
  });

  Future<void> _jaConfirmei() => _fazer(() async {
    final conta = await _servico.conferirConfirmacao();
    if (!mounted) return;
    _irPara(conta);
    if (conta != null && !conta.emailConfirmado) {
      setState(
        () => _erro = AppLocalizations.of(context).criarLojaAindaNaoConfirmado,
      );
    }
  });

  Future<void> _reenviar() => _fazer(() async {
    await _servico.reenviarConfirmacao();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).criarLojaReenviado)),
    );
  });

  Future<void> _outraConta() => _fazer(() async {
    await _servico.sair();
    widget.aoTrocarConta?.call();
    if (mounted) _irPara(null);
  });

  Future<void> _criarLoja() async {
    final t = AppLocalizations.of(context);
    final nome = _nomeDaLoja.text.trim();
    final slug = _endereco.text.trim();
    if (nome.isEmpty) {
      setState(() => _erro = t.criarLojaNomeVazio);
      return;
    }
    if (!enderecoValido(slug)) {
      setState(() => _erroDoEndereco = t.criarLojaEnderecoInvalido);
      return;
    }
    await _fazer(() async {
      final loja = await _servico.criarLoja(nome: nome, slug: slug);
      if (!mounted) return;
      setState(() {
        _criada = loja;
        _etapa = _Etapa.pronta;
      });
      _abrirLoja(loja.slug, automatico: true);
    });
  }

  void _abrirLoja(String slug, {bool automatico = false}) {
    final caminho = caminhoDaLojaNova(slug);
    if (widget.abrir != null) {
      widget.abrir!(caminho);
    } else if (kIsWeb && Tenant.multiLoja) {
      abrirNaMesmaAba(caminho);
    } else if (!automatico) {
      // App por loja: o site único é outro endereço.
      launchUrl(
        Uri.parse('https://$dominioDoSiteUnico$caminho'),
        mode: LaunchMode.externalApplication,
      );
    }
  }

  void _nomeDaLojaMudou(String nome) {
    if (_enderecoEditado) return;
    _endereco.text = sugerirEndereco(nome);
    setState(() => _erroDoEndereco = null);
  }

  void _verDocumento(LegalDocument doc) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => LegalScreen(doc)));

  void _inforizzMonta() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => StartStoreScreen(planId: widget.planId),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t.criarLojaTitulo)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child:
                _etapa == _Etapa.carregando
                    ? const Center(child: CircularProgressIndicator())
                    : ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        ...switch (_etapa) {
                          _Etapa.conta => _etapaConta(t),
                          _Etapa.confirmar => _etapaConfirmar(t),
                          _Etapa.dados => _etapaDados(t),
                          _Etapa.pronta => _etapaPronta(t),
                          _Etapa.carregando => const <Widget>[],
                        },
                        if (_etapa != _Etapa.pronta) ...[
                          const SizedBox(height: 24),
                          const Divider(),
                          TextButton(
                            onPressed: _inforizzMonta,
                            child: Text(t.criarLojaInforizzMonta),
                          ),
                        ],
                      ],
                    ),
          ),
        ),
      ),
    );
  }

  Widget _titulo(String texto, [String? apoio]) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(texto, style: tema.textTheme.headlineSmall),
          if (apoio != null) ...[
            const SizedBox(height: 8),
            Text(apoio, style: tema.textTheme.bodyMedium),
          ],
        ],
      ),
    );
  }

  Widget? _textoDoErro() =>
      _erro == null
          ? null
          : Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _erro!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          );

  Widget _botao(String texto, VoidCallback? acao) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      onPressed: _ocupado ? null : acao,
      child:
          _ocupado
              ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
              : Text(texto),
    ),
  );

  List<Widget> _etapaConta(AppLocalizations t) => [
    _titulo(t.criarLojaContaTitulo, t.criarLojaContaTexto),
    // L32: só no site.
    if (_servico.googleDisponivel)
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: BotaoEntrarComGoogle(
          visivel: true,
          ocupado: _ocupado,
          aoTocar: _entrarComGoogle,
        ),
      ),
    if (!_jaTenhoConta)
      TextField(
        controller: _nome,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: t.criarLojaSeuNome),
      ),
    TextField(
      controller: _email,
      keyboardType: TextInputType.emailAddress,
      autocorrect: false,
      decoration: InputDecoration(labelText: t.criarLojaEmail),
    ),
    TextField(
      controller: _senha,
      obscureText: true,
      decoration: InputDecoration(labelText: t.criarLojaSenha),
    ),
    if (!_jaTenhoConta) ...[
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: _aceitouTermos,
        onChanged: (v) => setState(() => _aceitouTermos = v ?? false),
        title: Text(t.criarLojaAceite),
      ),
      Wrap(
        spacing: 8,
        children: [
          TextButton(
            onPressed: () => _verDocumento(LegalDocument.terms),
            child: Text(t.criarLojaVerTermos),
          ),
          TextButton(
            onPressed: () => _verDocumento(LegalDocument.privacy),
            child: Text(t.criarLojaVerPrivacidade),
          ),
        ],
      ),
    ],
    if (_erro != null) _textoDoErro()!,
    _botao(
      _jaTenhoConta ? t.criarLojaEntrar : t.criarLojaCriarConta,
      _jaTenhoConta || _aceitouTermos ? _entrarOuCriarConta : null,
    ),
    TextButton(
      onPressed:
          _ocupado
              ? null
              : () => setState(() {
                _jaTenhoConta = !_jaTenhoConta;
                _erro = null;
              }),
      child: Text(
        _jaTenhoConta ? t.criarLojaNaoTenhoConta : t.criarLojaJaTenhoConta,
      ),
    ),
  ];

  List<Widget> _etapaConfirmar(AppLocalizations t) => [
    _titulo(
      t.criarLojaConfirmeTitulo,
      t.criarLojaConfirmeTexto(_conta?.email ?? ''),
    ),
    if (_erro != null) _textoDoErro()!,
    _botao(t.criarLojaJaConfirmei, _jaConfirmei),
    TextButton(
      onPressed: _ocupado ? null : _reenviar,
      child: Text(t.criarLojaReenviar),
    ),
    TextButton(
      onPressed: _ocupado ? null : _outraConta,
      child: Text(t.criarLojaOutraConta),
    ),
  ];

  List<Widget> _etapaDados(AppLocalizations t) {
    final endereco = _endereco.text.trim();
    return [
      _titulo(
        t.criarLojaDadosTitulo,
        t.criarLojaGratis(PlatformBilling.trialDays ~/ 30),
      ),
      TextField(
        controller: _nomeDaLoja,
        textCapitalization: TextCapitalization.words,
        maxLength: 60,
        decoration: InputDecoration(labelText: t.criarLojaNomeDaLoja),
        onChanged: _nomeDaLojaMudou,
      ),
      TextField(
        controller: _endereco,
        autocorrect: false,
        maxLength: enderecoMaximo,
        decoration: InputDecoration(
          labelText: t.criarLojaEndereco,
          prefixText: '$dominioDoSiteUnico/',
          errorText: _erroDoEndereco,
          errorMaxLines: 3,
          helperText:
              enderecoValido(endereco)
                  ? t.criarLojaEnderecoComoFica('$dominioDoSiteUnico/$endereco')
                  : null,
        ),
        onChanged:
            (v) => setState(() {
              // Apagou tudo: volta a acompanhar o nome.
              _enderecoEditado = v.isNotEmpty;
              _erroDoEndereco = null;
            }),
      ),
      if (_erro != null) _textoDoErro()!,
      if (_slugDaMinhaLoja != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton(
            onPressed: () => _abrirLoja(_slugDaMinhaLoja!),
            child: Text(t.criarLojaAbrir),
          ),
        ),
      _botao(t.criarLojaTitulo, _criarLoja),
      TextButton(
        onPressed: _ocupado ? null : _outraConta,
        child: Text(t.criarLojaOutraConta),
      ),
    ];
  }

  List<Widget> _etapaPronta(AppLocalizations t) {
    final slug = _criada?.slug ?? '';
    return [
      Icon(
        Icons.storefront,
        size: 64,
        color: Theme.of(context).colorScheme.primary,
      ),
      const SizedBox(height: 16),
      _titulo(
        t.criarLojaPronta,
        t.criarLojaProntaTexto('$dominioDoSiteUnico/$slug'),
      ),
      _botao(t.criarLojaAbrir, () => _abrirLoja(slug)),
    ];
  }
}
