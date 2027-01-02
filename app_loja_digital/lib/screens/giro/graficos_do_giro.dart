import 'dart:math';

import 'package:app_loja_digital/helpers/br_format.dart';
import 'package:app_loja_digital/models/giro_do_estoque.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Cores fixas, e não a da loja: a da loja pode ser qualquer uma, e as duas
/// séries têm de se distinguir também para quem não vê bem as cores (par
/// conferido com o validador de paleta).
const Color corEntrou = Color(0xFF257DE0);
const Color corVendeu = Color(0xFFF47230);
const Color tintaFraca = Color(0xFF666666);
const Color _grade = Color(0xFFE7E7E7);
const Color _balao = Color(0xFF191919);
const double _altura = 220;

final NumberFormat _curto = NumberFormat.compact(locale: 'pt_BR');

const _textoDoBalao = TextStyle(color: Colors.white, fontSize: 13);

/// Grade, eixos e rótulos iguais nos dois gráficos. Os rótulos crescem com a
/// letra do aparelho, e o espaço deles também.
class _Moldura {
  _Moldura(BuildContext context, this.meses, num maximo)
    : passo = passoDoEixo(maximo),
      escala = MediaQuery.textScalerOf(context).scale(11) / 11 {
    topo = passo * max(1, (maximo / passo).ceil());
  }

  final List<SomaDoMes> meses;
  final double passo;
  final double escala;
  late final double topo;

  static const _estilo = TextStyle(fontSize: 11, color: tintaFraca);

  final borda = FlBorderData(
    show: true,
    border: const Border(bottom: BorderSide(color: Color(0xFFC2C2C2))),
  );

  FlGridData get grade => FlGridData(
    drawVerticalLine: false,
    horizontalInterval: passo,
    getDrawingHorizontalLine:
        (_) => const FlLine(color: _grade, strokeWidth: 1),
  );

  FlTitlesData titulos(String Function(double) valor) => FlTitlesData(
    topTitles: const AxisTitles(),
    rightTitles: const AxisTitles(),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        interval: passo,
        reservedSize: 44 * escala,
        getTitlesWidget:
            (v, meta) => SideTitleWidget(
              meta: meta,
              child: Text(valor(v), style: _estilo),
            ),
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        interval: 1,
        reservedSize: 26 * escala,
        getTitlesWidget: (v, meta) {
          final i = v.round();
          if (i != v || i < 0 || i >= meses.length) {
            return const SizedBox.shrink();
          }
          return SideTitleWidget(
            meta: meta,
            child: Text(mesCurto(meses[i].mes), style: _estilo),
          );
        },
      ),
    ),
  );
}

/// O desenho não é lido pelo leitor de tela; a lista embaixo diz o mesmo.
class _Desenho extends StatelessWidget {
  const _Desenho({required this.rotulo, required this.child});
  final String rotulo;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: '$rotulo. Os mesmos números estão na lista abaixo.',
    child: ExcludeSemantics(child: SizedBox(height: _altura, child: child)),
  );
}

/// Duas colunas por mês: o que entrou e o que vendeu.
class GraficoDeEntradaESaida extends StatelessWidget {
  const GraficoDeEntradaESaida(this.meses, {super.key});
  final List<SomaDoMes> meses;

  @override
  Widget build(BuildContext context) {
    final maximo = meses.fold(0, (m, s) => max(m, max(s.entrou, s.vendeu)));
    final moldura = _Moldura(context, meses, maximo);
    BarChartRodData coluna(int valor, Color cor) => BarChartRodData(
      // Soma negativa (mais cancelamento que venda) fica sem coluna; o
      // número certo está no balão e na lista.
      toY: max(0, valor).toDouble(),
      color: cor,
      width: 14,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
    );
    return _Desenho(
      rotulo: 'Gráfico do que entrou e do que vendeu em cada mês',
      child: BarChart(
        BarChartData(
          maxY: moldura.topo,
          minY: 0,
          gridData: moldura.grade,
          borderData: moldura.borda,
          titlesData: moldura.titulos(_curto.format),
          barGroups: [
            for (var i = 0; i < meses.length; i++)
              BarChartGroupData(
                x: i,
                barsSpace: 2,
                barRods: [
                  coluna(meses[i].entrou, corEntrou),
                  coluna(meses[i].vendeu, corVendeu),
                ],
              ),
          ],
          barTouchData: BarTouchData(
            touchExtraThreshold: const EdgeInsets.symmetric(
              horizontal: 6,
              vertical: 200,
            ),
            touchTooltipData: BarTouchTooltipData(
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipColor: (_) => _balao,
              getTooltipItem: (grupo, _, __, qual) {
                final m = meses[grupo.x];
                return BarTooltipItem(
                  '${nomeDoMes(m.mes)}\n'
                  '${qual == 0 ? 'Entrou ${m.entrou}' : 'Vendeu ${m.vendeu}'}',
                  _textoDoBalao,
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// A linha do valor do estoque no fim de cada mês.
class GraficoDoValor extends StatelessWidget {
  const GraficoDoValor(this.meses, this.centavos, {super.key});
  final List<SomaDoMes> meses;
  final List<int> centavos;

  @override
  Widget build(BuildContext context) {
    final maximo = centavos.fold(0, max) / 100;
    final moldura = _Moldura(context, meses, maximo);
    return _Desenho(
      rotulo: 'Gráfico do valor do estoque no fim de cada mês',
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: moldura.topo,
          // Folga dos lados: a bolinha do primeiro e do último mês cabe.
          minX: -0.3,
          maxX: meses.length - 0.7,
          gridData: moldura.grade,
          borderData: moldura.borda,
          titlesData: moldura.titulos(_curto.format),
          lineBarsData: [
            LineChartBarData(
              spots: [
                for (var i = 0; i < centavos.length; i++)
                  FlSpot(i.toDouble(), max(0, centavos[i]) / 100),
              ],
              color: corEntrou,
              barWidth: 2,
              isStrokeCapRound: true,
              isStrokeJoinRound: true,
              belowBarData: BarAreaData(
                show: true,
                color: corEntrou.withAlpha(25),
              ),
              dotData: FlDotData(
                getDotPainter:
                    (_, __, ___, ____) => FlDotCirclePainter(
                      radius: 4,
                      color: corEntrou,
                      strokeWidth: 2,
                      strokeColor: Colors.white,
                    ),
              ),
            ),
          ],
          lineTouchData: LineTouchData(
            touchSpotThreshold: 40,
            touchTooltipData: LineTouchTooltipData(
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipColor: (_) => _balao,
              getTooltipItems:
                  (pontos) => [
                    for (final p in pontos)
                      LineTooltipItem(
                        '${nomeDoMes(meses[p.spotIndex].mes)}\n'
                        '${Br.money(centavos[p.spotIndex] / 100)}',
                        _textoDoBalao,
                      ),
                  ],
            ),
          ),
        ),
      ),
    );
  }
}
