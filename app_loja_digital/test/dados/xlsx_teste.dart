import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Bytes mínimos que passam por PNG, JPG e GIF (só o começo importa).
final pngTeste = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  1,
  2,
  3,
]);
final jpgTeste = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 4, 5, 6]);
final gifTeste = Uint8List.fromList(utf8.encode('GIF89a...'));

/// Foto sobre as células, presa à linha [linha] (1 = primeira, como no
/// Excel). [absoluta]: âncora sem linha.
class FotoTeste {
  FotoTeste(this.linha, this.bytes, this.ext, {this.absoluta = false});
  final int linha;
  final Uint8List bytes;
  final String ext;
  final bool absoluta;
}

/// Uma aba. Linha vazia (`[]`) vira `<row r="N"/>`, como o Excel grava
/// linha só com formatação. [naCelula]: linhas (1 = primeira) com uma foto
/// "dentro da célula" (`vm="1"`).
class AbaTeste {
  AbaTeste(
    this.nome,
    this.linhas, {
    this.fotos = const [],
    this.naCelula = const [],
  });
  final String nome;
  final List<List<Object>> linhas;
  final List<FotoTeste> fotos;
  final List<int> naCelula;
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// Monta um .xlsx com a estrutura que o Excel grava: workbook, relações,
/// abas, desenhos e mídia.
Uint8List xlsxTeste(List<AbaTeste> abas) {
  final strings = <String>[];
  int sid(String s) {
    final i = strings.indexOf(s);
    if (i >= 0) return i;
    strings.add(s);
    return strings.length - 1;
  }

  final archive = Archive();
  void add(String path, String xml) =>
      archive.addFile(ArchiveFile.bytes(path, utf8.encode(xml)));

  final wb = StringBuffer('<workbook xmlns:r="r"><sheets>');
  final wbRels = StringBuffer('<Relationships>');
  var media = 0;
  for (final (a, aba) in abas.indexed) {
    final n = a + 1;
    wb.write('<sheet name="${_esc(aba.nome)}" sheetId="$n" r:id="rId$n"/>');
    wbRels.write(
      '<Relationship Id="rId$n" Type="http://x/worksheet" '
      'Target="worksheets/sheet$n.xml"/>',
    );

    final sheet = StringBuffer('<worksheet><sheetData>');
    for (var r = 0; r < aba.linhas.length; r++) {
      final linha = r + 1;
      final cells = aba.linhas[r];
      if (cells.isEmpty && !aba.naCelula.contains(linha)) {
        sheet.write('<row r="$linha"/>');
        continue;
      }
      sheet.write('<row r="$linha" spans="1:9">');
      for (var c = 0; c < cells.length; c++) {
        final ref = '${String.fromCharCode(65 + c)}$linha';
        final v = cells[c];
        if (v is num) {
          sheet.write('<c r="$ref"><v>$v</v></c>');
        } else if ('$v'.isEmpty) {
          sheet.write('<c r="$ref" s="1"/>');
        } else {
          sheet.write('<c r="$ref" t="s"><v>${sid('$v')}</v></c>');
        }
      }
      if (aba.naCelula.contains(linha)) {
        sheet.write('<c r="Z$linha" t="e" vm="1"><v>#VALUE!</v></c>');
      }
      sheet.write('</row>');
    }
    sheet.write('</sheetData>');

    if (aba.fotos.isNotEmpty) {
      sheet.write('<drawing r:id="rId1"/>');
      add(
        'xl/worksheets/_rels/sheet$n.xml.rels',
        '<Relationships><Relationship Id="rId1" Type="http://x/drawing" '
            'Target="../drawings/drawing$n.xml"/></Relationships>',
      );
      final drawing = StringBuffer(
        '<xdr:wsDr xmlns:xdr="x" xmlns:a="a" '
        'xmlns:r="r">',
      );
      final drawingRels = StringBuffer('<Relationships>');
      for (final (f, foto) in aba.fotos.indexed) {
        media++;
        final name = 'image$media.${foto.ext}';
        archive.addFile(ArchiveFile.bytes('xl/media/$name', foto.bytes));
        drawingRels.write(
          '<Relationship Id="rId${f + 1}" '
          'Type="http://x/image" Target="../media/$name"/>',
        );
        final pic =
            '<xdr:pic><xdr:blipFill><a:blip r:embed="rId${f + 1}"/>'
            '</xdr:blipFill></xdr:pic><xdr:clientData/>';
        if (foto.absoluta) {
          drawing.write(
            '<xdr:absoluteAnchor><xdr:pos x="0" y="0"/>'
            '$pic</xdr:absoluteAnchor>',
          );
        } else {
          final row0 = foto.linha - 1;
          drawing.write(
            '<xdr:twoCellAnchor editAs="oneCell"><xdr:from>'
            '<xdr:col>4</xdr:col><xdr:colOff>0</xdr:colOff>'
            '<xdr:row>$row0</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from>'
            '<xdr:to><xdr:col>5</xdr:col><xdr:colOff>0</xdr:colOff>'
            '<xdr:row>${row0 + 1}</xdr:row><xdr:rowOff>0</xdr:rowOff>'
            '</xdr:to>$pic</xdr:twoCellAnchor>',
          );
        }
      }
      drawing.write('</xdr:wsDr>');
      drawingRels.write('</Relationships>');
      add('xl/drawings/drawing$n.xml', drawing.toString());
      add('xl/drawings/_rels/drawing$n.xml.rels', drawingRels.toString());
    }
    sheet.write('</worksheet>');
    add('xl/worksheets/sheet$n.xml', sheet.toString());
  }
  wb.write('</sheets></workbook>');
  wbRels.write('</Relationships>');
  add('xl/workbook.xml', wb.toString());
  add('xl/_rels/workbook.xml.rels', wbRels.toString());
  add(
    'xl/sharedStrings.xml',
    '<sst>${strings.map((s) => '<si><t>${_esc(s)}</t></si>').join()}</sst>',
  );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}
