import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:Gestor_Vida_Plena/core/system_role_manager.dart';
import 'package:Gestor_Vida_Plena/data/models/user.dart';
import 'package:Gestor_Vida_Plena/data/services/api_service.dart';
import 'package:Gestor_Vida_Plena/data/services/auth_service.dart';
import 'package:Gestor_Vida_Plena/presentation/widgets/dynamic_field.dart';

/// Construye un JWT de prueba sintácticamente válido con el timestamp exp (segundos Unix) indicado.
String _buildTestJwt(int expEpochSeconds) {
  final header = base64Url.encode(utf8.encode('{"alg":"HS256","typ":"JWT"}'));
  final payload = base64Url.encode(
    utf8.encode('{"sub":"1","exp":$expEpochSeconds}'),
  );
  return '$header.$payload.signature';
}

void main() {
  group('DynamicFieldWidget.evaluateIntegerFormula (100% Enteros)', () {
    test('suma y resta campos enteros correctamente', () {
      final total = DynamicFieldWidget.evaluateIntegerFormula(
        '[adultos] + [ninos] - [ausentes]',
        {'adultos': 25, 'ninos': 8, 'ausentes': 3},
      );
      expect(total, 30);
    });

    test('redondea divisiones hacia arriba usando ceil()', () {
      final promedio = DynamicFieldWidget.evaluateIntegerFormula(
        '([adultos] + [ninos]) / 3',
        {'adultos': 7, 'ninos': 3}, // 10 / 3 = 3.33 -> ceil = 4
      );
      expect(promedio, 4);
    });

    test('devuelve 0 ante división entre cero o campo divisor vacío', () {
      final divZeroLiteral = DynamicFieldWidget.evaluateIntegerFormula(
        '[adultos] / 0',
        {'adultos': 20},
      );
      final divZeroMissing = DynamicFieldWidget.evaluateIntegerFormula(
        '[adultos] / [grupos]',
        {'adultos': 20},
      );
      expect(divZeroLiteral, 0);
      expect(divZeroMissing, 0);
    });

    test(
      'cuenta elementos cuando una variable corresponde a checklist MEMBER_SELECTION',
      () {
        final totalAsistentes = DynamicFieldWidget.evaluateIntegerFormula(
          '[lideres_presentes] + [invitados]',
          {
            'lideres_presentes': [10, 14, 22, 31],
            'invitados': 5,
          },
        );
        expect(totalAsistentes, 9);
      },
    );
  });

  group('SystemRoles (3 roles oficiales sin obsoletos)', () {
    test('normaliza mayúsculas, espacios y tildes correctamente', () {
      expect(SystemRoles.normalize('  Súper Admin  '), SystemRoles.superAdmin);
      expect(SystemRoles.normalize('Líder'), SystemRoles.lider);
      expect(SystemRoles.isSuperAdmin('SuperAdmin'), isTrue);
      expect(SystemRoles.isAdminOrSuper('Admin'), isTrue);
      expect(SystemRoles.isAdminOrSuper('Lider'), isFalse);
    });
  });

  group('AuthService.parseJwtExpiration', () {
    test('extrae fecha UTC exacta para tokens vigentes y expirados', () {
      final futureEpoch =
          DateTime.now()
              .toUtc()
              .add(const Duration(hours: 2))
              .millisecondsSinceEpoch ~/
          1000;
      final pastEpoch =
          DateTime.now()
              .toUtc()
              .subtract(const Duration(hours: 1))
              .millisecondsSinceEpoch ~/
          1000;

      final futureExp = AuthService.parseJwtExpiration(
        _buildTestJwt(futureEpoch),
      );
      final pastExp = AuthService.parseJwtExpiration(_buildTestJwt(pastEpoch));

      expect(futureExp, isNotNull);
      expect(futureExp!.isAfter(DateTime.now().toUtc()), isTrue);
      expect(pastExp, isNotNull);
      expect(pastExp!.isBefore(DateTime.now().toUtc()), isTrue);
    });

    test('devuelve null para tokens malformados', () {
      expect(AuthService.parseJwtExpiration('token_invalido'), isNull);
    });
  });

  group('ApiService (Cloudflare R2) y User.fromJson', () {
    test('resuelve rutas relativas R2 y descarta rutas rotas de assets', () {
      final privateUrl = ApiService.resolveMediaUrl(
        'media/private/members/foto.jpg',
      );
      final publicUrl = ApiService.resolveMediaUrl(
        'media/public/system/logo.png',
      );

      expect(privateUrl, endsWith('/media/private/members/foto.jpg'));
      expect(ApiService.isPrivateMediaUrl(privateUrl), isTrue);
      expect(publicUrl, endsWith('/media/public/system/logo.png'));
      expect(ApiService.isPrivateMediaUrl(publicUrl), isFalse);
      expect(ApiService.resolveMediaUrl('../assets/images/logo.png'), isNull);
    });

    test(
      'mapea User desde camelCase con mustChangePassword y canAccessReports',
      () {
        final user = User.fromJson({
          'userId': 7,
          'memberId': 15,
          'username': 'facilitador1',
          'systemRole': 'Lider',
          'token': 'abc.def.ghi',
          'firstName': 'Juan',
          'lastName': 'Pérez',
          'photoUrl': '../assets/images/logo.png',
          'mustChangePassword': true,
          'maxAuthorityLevel': 80,
          'minAuthorityLevelReports': 80,
          'canAccessReports': true,
        });

        expect(user.fullName, 'Juan Pérez');
        expect(user.photoUrl, isNull);
        expect(user.mustChangePassword, isTrue);
        expect(user.canAccessReports, isTrue);
      },
    );
  });
}
