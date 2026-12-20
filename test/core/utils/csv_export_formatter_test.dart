import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/utils/csv_export_formatter.dart';

void main() {
  group('neutralizeCsvFormulaCell', () {
    test('prefixes dangerous formula starters with single quote', () {
      expect(neutralizeCsvFormulaCell('=CMD|"/C calc"!A0'), "'=CMD|\"/C calc\"!A0");
      expect(neutralizeCsvFormulaCell('+1+2'), "'+1+2");
      expect(neutralizeCsvFormulaCell('-500'), "'-500");
      expect(neutralizeCsvFormulaCell('@SUM(A1:A2)'), "'@SUM(A1:A2)");
      expect(neutralizeCsvFormulaCell('  =1+1'), "'  =1+1");
      expect(neutralizeCsvFormulaCell('\t=1+1'), "'\t=1+1");
      expect(neutralizeCsvFormulaCell('\r=1+1'), "' =1+1");
      expect(neutralizeCsvFormulaCell('\n=1+1'), "' =1+1");
      expect(neutralizeCsvFormulaCell('\t'), "'\t");
      expect(neutralizeCsvFormulaCell('\uFEFF=1+1'), "'=1+1");
      expect(neutralizeCsvFormulaCell('\u00A0=1+1'), "'\u00A0=1+1");
      expect(neutralizeCsvFormulaCell('\u200B=CMD|calc'), "'=CMD|calc");
      expect(neutralizeCsvFormulaCell('\u3000+1+2'), "'\u3000+1+2");
      expect(neutralizeCsvFormulaCell('\uFF1D1+1'), "'\uFF1D1+1");
    });

    test('strips control characters and flattens line breaks', () {
      expect(neutralizeCsvFormulaCell('Beli\nsampo\r\nbaru\u0007'), 'Beli sampo baru');
    });

    test('leaves safe ordinary strings untouched', () {
      expect(neutralizeCsvFormulaCell('Token Listrik 50rb'), 'Token Listrik 50rb');
      expect(neutralizeCsvFormulaCell(''), '');
    });
  });

  group('encodeCsvField', () {
    test('quotes commas and doubles embedded quotes following RFC 4180', () {
      expect(encodeCsvField('A, B'), '"A, B"');
      expect(encodeCsvField('Sapu "Baru"'), '"Sapu ""Baru"""');
      expect(encodeCsvField('=SUM(1,2)'), '"\'=SUM(1,2)"');
    });

    test('preserves negative numeric literals when neutralizeFormula is false', () {
      expect(encodeCsvField('-15000.00', neutralizeFormula: false), '-15000.00');
    });
  });

  group('buildCsvDocument', () {
    test('builds UTF-8 BOM + CRLF CSV neutralizing text cells while keeping numbers raw', () {
      final csv = buildCsvDocument(
        headers: const ['keterangan', 'nominal'],
        rows: const [
          [
            (value: '=1+1', isNumeric: false),
            (value: '-50000.00', isNumeric: true),
          ],
        ],
      );
      expect(csv.startsWith('\uFEFF'), isTrue);
      expect(csv, "\uFEFFketerangan,nominal\r\n'=1+1,-50000.00\r\n");

      // Non-numeric strings passed with isNumeric: true MUST still be neutralized.
      final guarded = buildCsvDocument(
        headers: const ['val'],
        rows: const [
          [(value: '=1+1', isNumeric: true)],
        ],
        includeUtf8Bom: false,
      );
      expect(guarded, "val\r\n'=1+1\r\n");
    });
  });
}
