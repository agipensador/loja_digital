import 'package:app_loja_digital/models/entrar_com_google.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// "Entrar com Google" (L32), na diretriz visual do Google para o tema
/// claro: fundo branco, borda cinza, o "G" oficial em cores e texto escuro.
/// Só no site: fora dele não ocupa espaço.
class BotaoEntrarComGoogle extends StatelessWidget {
  const BotaoEntrarComGoogle({
    super.key,
    required this.aoTocar,
    this.ocupado = false,
    bool? visivel,
  }) : visivel = visivel ?? kIsWeb;

  /// Chama a janela do Google: nada demorado antes dela.
  final VoidCallback aoTocar;

  /// Janela aberta ou login em andamento: o botão trava.
  final bool ocupado;

  final bool visivel;

  @override
  Widget build(BuildContext context) {
    if (!visivel) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: OutlinedButton(
        onPressed: ocupado ? null : aoTocar,
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF1F1F1F),
          disabledForegroundColor: const Color(0x611F1F1F),
          disabledBackgroundColor: const Color(0xFFF5F5F5),
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          side: const BorderSide(color: Color(0xFF747775)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Opacity(
              opacity: ocupado ? 0.38 : 1,
              child: const LogoDoGoogle(tamanho: 18),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                textoBotaoGoogle,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// O "G" do Google desenhado no código (nada vem da internet), a partir do
/// desenho oficial de 48 × 48.
class LogoDoGoogle extends StatelessWidget {
  const LogoDoGoogle({super.key, this.tamanho = 18});

  final double tamanho;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: tamanho,
    height: tamanho,
    child: const CustomPaint(painter: _PintorDoG()),
  );
}

class _PintorDoG extends CustomPainter {
  const _PintorDoG();

  static const List<(int, String)> _partes = [
    (
      0xFFEA4335,
      'M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 '
          '14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z',
    ),
    (
      0xFF4285F4,
      'M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 '
          '5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z',
    ),
    (
      0xFFFBBC05,
      'M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19'
          'C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z',
    ),
    (
      0xFF34A853,
      'M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 '
          '2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 '
          '48z',
    ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48, size.height / 48);
    for (final (cor, d) in _partes) {
      canvas.drawPath(caminhoDoSvg(d), Paint()..color = Color(cor));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Lê um caminho SVG simples (M, L, H, V, C, S, Z, maiúsculas e minúsculas).
/// Público para teste.
Path caminhoDoSvg(String d) {
  final tokens =
      RegExp(
        r'[MmLlHhVvCcSsZz]|-?(?:\d+\.?\d*|\.\d+)',
      ).allMatches(d).map((m) => m.group(0)!).toList();
  final path = Path();
  var i = 0;
  var cmd = '';
  double x = 0, y = 0, cx2 = 0, cy2 = 0, inicioX = 0, inicioY = 0;
  double n() => double.parse(tokens[i++]);
  bool ehComando(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
  while (i < tokens.length) {
    if (ehComando(tokens[i])) cmd = tokens[i++];
    final rel = cmd == cmd.toLowerCase();
    switch (cmd.toUpperCase()) {
      case 'M':
        x = n() + (rel ? x : 0);
        y = n() + (rel ? y : 0);
        path.moveTo(x, y);
        inicioX = x;
        inicioY = y;
        cx2 = x;
        cy2 = y;
        cmd = rel ? 'l' : 'L';
      case 'L':
        x = n() + (rel ? x : 0);
        y = n() + (rel ? y : 0);
        path.lineTo(x, y);
        cx2 = x;
        cy2 = y;
      case 'H':
        x = n() + (rel ? x : 0);
        path.lineTo(x, y);
        cx2 = x;
        cy2 = y;
      case 'V':
        y = n() + (rel ? y : 0);
        path.lineTo(x, y);
        cx2 = x;
        cy2 = y;
      case 'C':
        final x1 = n() + (rel ? x : 0), y1 = n() + (rel ? y : 0);
        final x2 = n() + (rel ? x : 0), y2 = n() + (rel ? y : 0);
        final xf = n() + (rel ? x : 0), yf = n() + (rel ? y : 0);
        path.cubicTo(x1, y1, x2, y2, xf, yf);
        cx2 = x2;
        cy2 = y2;
        x = xf;
        y = yf;
      case 'S':
        final x1 = 2 * x - cx2, y1 = 2 * y - cy2;
        final x2 = n() + (rel ? x : 0), y2 = n() + (rel ? y : 0);
        final xf = n() + (rel ? x : 0), yf = n() + (rel ? y : 0);
        path.cubicTo(x1, y1, x2, y2, xf, yf);
        cx2 = x2;
        cy2 = y2;
        x = xf;
        y = yf;
      case 'Z':
        path.close();
        x = inicioX;
        y = inicioY;
        cx2 = x;
        cy2 = y;
      default:
        i++;
    }
  }
  return path;
}

/// Textos do aceite dentro do login com Google (os do cadastro, com a
/// pergunta antes de gravar o perfil).
const String aceiteTitulo = 'Antes de entrar';
const String aceiteTexto =
    'Para usar a sua conta Google aqui, leia e aceite os Termos de Uso e a '
    'Política de Privacidade.';
const String aceiteCaixa =
    'Li e aceito os Termos de Uso e a Política de '
    'Privacidade';
const String aceiteVerTermos = 'Termos de Uso';
const String aceiteVerPrivacidade = 'Política de Privacidade';
const String aceiteCancelar = 'Cancelar';
const String aceiteContinuar = 'Continuar';

/// Mostra o aceite e devolve `true` só com a caixa marcada e "Continuar".
/// Fechar (fora, voltar, "Cancelar") é recusa.
Future<bool> pedirAceiteDosTermos(
  BuildContext context, {
  required VoidCallback aoVerTermos,
  required VoidCallback aoVerPrivacidade,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder:
        (_) => DialogoAceiteDosTermos(
          aoVerTermos: aoVerTermos,
          aoVerPrivacidade: aoVerPrivacidade,
        ),
  );
  return r == true;
}

class DialogoAceiteDosTermos extends StatefulWidget {
  const DialogoAceiteDosTermos({
    super.key,
    required this.aoVerTermos,
    required this.aoVerPrivacidade,
  });

  final VoidCallback aoVerTermos;
  final VoidCallback aoVerPrivacidade;

  @override
  State<DialogoAceiteDosTermos> createState() => _DialogoAceiteDosTermosState();
}

class _DialogoAceiteDosTermosState extends State<DialogoAceiteDosTermos> {
  bool _aceitou = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(aceiteTitulo),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(aceiteTexto),
            Wrap(
              spacing: 8,
              children: <Widget>[
                TextButton(
                  onPressed: widget.aoVerTermos,
                  child: const Text(aceiteVerTermos),
                ),
                TextButton(
                  onPressed: widget.aoVerPrivacidade,
                  child: const Text(aceiteVerPrivacidade),
                ),
              ],
            ),
            CheckboxListTile(
              value: _aceitou,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              onChanged: (v) => setState(() => _aceitou = v ?? false),
              title: const Text(aceiteCaixa),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text(aceiteCancelar),
        ),
        FilledButton(
          onPressed: _aceitou ? () => Navigator.of(context).pop(true) : null,
          child: const Text(aceiteContinuar),
        ),
      ],
    );
  }
}
