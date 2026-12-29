/// Catálogo centralizado de rutas relativas de la API REST de Vida Plena.
/// Evita rutas quemadas dispersas en pantallas y asegura homologación exacta con el backend .NET.
class ApiConstants {
  // === AUTH ===
  static const String login = "auth/login";
  static const String changePassword = "auth/change-password";

  // === CONFIGURACIÓN GLOBAL, AYUDA Y MEDIA (R2) ===
  static const String settings = "settings";
  static const String settingsPublic = "settings/public";
  static const String uploadSystemImage = "settings/upload-system-image";
  static const String mediaUploadEvidence = "media/upload-evidence";
  static const String moduleHelps = "module-helps";

  // === MAESTROS DE SISTEMA ===
  static const String systemRoles = "system-roles";
  static const String userSystemRoles = "user-system-roles";

  // === ARQUITECTURA ORGANIZACIONAL ===
  static const String organizationTypes = "organization-types";
  static const String organizationStructures = "organization-structures";
  static const String churchRoles = "church-function-roles";
  static const String organizationMembers = "organization-members";

  // === MIEMBROS Y USUARIOS ===
  static const String members = "members";
  static const String membersPaged = "members/paged";
  static const String membersSearchAvailable = "members/search-available";
  static const String membersExtraDataCategories =
      "members/extra-data-categories";
  static const String myUiConfig = "members/me/ui-config";
  static const String membersBulkUpload = "members/bulk-upload";
  static const String users = "users";
  static const String usersPaged = "users/paged";

  // === GESTIÓN DE EVENTOS Y FORMULARIOS ===
  static const String events = "events";
  static const String recordTypes = "record-types";
  static const String recordTypeFields = "record-type-fields";
  static const String registryEvents = "registry-events";
  static const String registryEventsMissing = "registry-events/missing";
  static const String reports = "reports";

  /// Retorna la ruta para obtener la lista de formularios permitidos y pendientes de un evento según los cargos del líder.
  static String eventStructure(int eventId) => "$events/$eventId/structure";

  /// Retorna la ruta para consultar los campos activos de una plantilla de formulario.
  static String fieldsByRecordType(int recordTypeId) =>
      "$recordTypeFields/by-record-type/$recordTypeId";

  /// Retorna la ruta para obtener la guía visual activa de un módulo por su clave técnica snake_case.
  static String moduleHelpByKey(String moduleKey) =>
      "$moduleHelps/by-key/${Uri.encodeComponent(moduleKey.trim().toLowerCase())}";
}
