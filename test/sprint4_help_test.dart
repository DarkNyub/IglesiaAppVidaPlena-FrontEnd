import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Gestor_Vida_Plena/core/app_theme_colors.dart';
import 'package:Gestor_Vida_Plena/core/constants/api_constants.dart';
import 'package:Gestor_Vida_Plena/presentation/widgets/master_layout.dart';
import 'package:Gestor_Vida_Plena/presentation/widgets/ui_components/module_help_sheet.dart';

void main() {
  group('ModuleHelpSheet parsers y ApiConstants.moduleHelpByKey', () {
    test('parseSteps soporta tanto List como String JSON e ignora vacíos', () {
      expect(ModuleHelpSheet.parseSteps([' Paso 1 ', '', 'Paso 2']), [
        'Paso 1',
        'Paso 2',
      ]);
      expect(ModuleHelpSheet.parseSteps('["Abrir menú","Guardar cambios"]'), [
        'Abrir menú',
        'Guardar cambios',
      ]);
      expect(ModuleHelpSheet.parseSteps('json_roto'), isEmpty);
    });

    test('parseFaqs extrae solo pares válidos con pregunta y respuesta', () {
      final parsed = ModuleHelpSheet.parseFaqs([
        {'question': '¿Cómo exporto?', 'answer': 'Presiona Descargar .xlsx'},
        {'question': 'Sin respuesta', 'answer': '   '},
        {'question': '', 'answer': 'Sin pregunta'},
      ]);

      expect(parsed.length, 1);
      expect(parsed.first['question'], '¿Cómo exporto?');
      expect(parsed.first['answer'], 'Presiona Descargar .xlsx');
    });

    test('moduleHelpByKey normaliza espacios y mayúsculas a minúsculas', () {
      expect(
        ApiConstants.moduleHelpByKey('  Members_List  '),
        'module-helps/by-key/members_list',
      );
    });
  });

  group('MasterLayout botón de ayuda contextual "?"', () {
    Widget wrapWithTheme(Widget child) {
      return MaterialApp(
        theme: ThemeData(extensions: [AppThemeColors.light()]),
        home: child,
      );
    }

    testWidgets('muestra botón "?" cuando se configura helpModuleKey', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapWithTheme(
          const MasterLayout(
            title: 'Prueba Ayuda',
            mode: PageMode.view,
            helpModuleKey: 'members_list',
            child: SizedBox.shrink(),
          ),
        ),
      );

      expect(find.byIcon(Icons.help_outline), findsOneWidget);
    });

    testWidgets('oculta botón "?" cuando helpModuleKey es null', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapWithTheme(
          const MasterLayout(
            title: 'Sin Ayuda',
            mode: PageMode.view,
            child: SizedBox.shrink(),
          ),
        ),
      );

      expect(find.byIcon(Icons.help_outline), findsNothing);
    });
  });
}
