import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:Gestor_Vida_Plena/presentation/pages/RegistryEvents/registry_event_detail_page.dart';
import 'package:Gestor_Vida_Plena/presentation/pages/RegistryEvents/registry_event_list_page.dart';
import 'package:Gestor_Vida_Plena/presentation/pages/admin/Reports/report_export_page.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es', null);
    await initializeDateFormatting('es_CO', null);
  });

  group('RegistryEventListPage.computeWeekRangeLabel (FIRST_DAY_OF_WEEK)', () {
    test('calcula semana de Lunes a Domingo cuando startDay = 1', () {
      // Miércoles 30/12/2026 -> Lunes 28/12/2026 al Domingo 03/01/2027
      final label = RegistryEventListPage.computeWeekRangeLabel(
        DateTime(2026, 12, 30),
        1,
      );
      expect(label, 'Semana del 28/12/2026 al 03/01/2027');
    });

    test('calcula semana de Domingo a Sábado cuando startDay = 7', () {
      // Miércoles 30/12/2026 -> Domingo 27/12/2026 al Sábado 02/01/2027
      final label = RegistryEventListPage.computeWeekRangeLabel(
        DateTime(2026, 12, 30),
        7,
      );
      expect(label, 'Semana del 27/12/2026 al 02/01/2027');
    });
  });

  group('RegistryEventDetailPage (PDF limpio y Consolidado 100% Enteros)', () {
    test(
      'formatea booleanos en Sí/No, moneda con \$ y listas de evidencias',
      () {
        expect(
          RegistryEventDetailPage.formatReportValue('hubo_santa_cena', true),
          'Sí',
        );
        expect(
          RegistryEventDetailPage.formatReportValue('hubo_santa_cena', false),
          'No',
        );
        expect(
          RegistryEventDetailPage.formatReportValue(
            'ofrenda_total',
            150000,
            label: 'Ofrenda Total',
          ),
          startsWith('\$ '),
        );
        expect(
          RegistryEventDetailPage.formatReportValue('fotos', [
            'media/private/evidences/1.jpg',
            'media/private/evidences/2.jpg',
          ]),
          '2 fotografía(s) adjunta(s)',
        );
      },
    );

    test(
      'consolida únicamente reportes activos e ignora isNoMeeting y _field_order',
      () {
        final totals = RegistryEventDetailPage.calculateWeeklyIntegerTotals([
          {
            'isDeleted': false,
            'isNoMeeting': false,
            'dataJson': {
              '_field_order': ['adultos', 'ofrenda'],
              'adultos': 18,
              'ofrenda': 45000,
            },
          },
          {
            'isDeleted': false,
            'isNoMeeting': true,
            'noMeetingReason': 'Festivo',
            'dataJson': {'adultos': 999},
          },
          {
            'isDeleted': false,
            'isNoMeeting': false,
            'dataJson': {'adultos': 12, 'ofrenda': 55000},
          },
        ]);

        expect(totals['adultos'], 30);
        expect(totals['ofrenda'], 100000);
        expect(totals.containsKey('_field_order'), isFalse);
      },
    );
  });

  group('ReportExportPage.buildXlsxBytes (.xlsx nativo 100% Enteros)', () {
    test('genera un archivo .xlsx válido con celdas enteras IntCellValue', () {
      final bytes = ReportExportPage.buildXlsxBytes(
        sheetName: 'Asistencia/Semanal*',
        headers: ['Semana', 'Red / Estructura', 'Adultos', 'Ofrenda'],
        rows: [
          {
            'Semana': 'Semana (28/12 al 03/01)',
            'Red / Estructura': 'Red 102',
            'Adultos': 25,
            'Ofrenda': 120000,
          },
          {
            'Semana': 'TOTAL GENERAL DEL PERÍODO',
            'Red / Estructura': '',
            'Adultos': 25,
            'Ofrenda': 120000,
          },
        ],
      );

      final decoded = Excel.decodeBytes(bytes);
      expect(decoded.tables.keys, contains('AsistenciaSemanal'));
      final sheet = decoded.tables['AsistenciaSemanal']!;
      expect(sheet.rows.length, 3);
      expect(sheet.rows[1][2]?.value, isA<IntCellValue>());
      expect((sheet.rows[1][2]!.value as IntCellValue).value, 25);
      expect((sheet.rows[2][3]!.value as IntCellValue).value, 120000);
    });
  });
}
