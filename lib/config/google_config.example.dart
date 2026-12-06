// COPIA DE EJEMPLO: copia este archivo como google_config.dart y llena los datos.
// ============================================================
//  CONFIGURACION DE GOOGLE  (este archivo NO se sube a git)
// ============================================================
// Pega aqui los datos que obtienes en Google Cloud Console.
// La guia README.md (Paso 2) explica de donde sale cada uno.

import 'dart:io';

class GoogleConfig {
  /// Cliente OAuth tipo "App de escritorio" (para Windows).
  static const String desktopClientId =
      'PEGA_AQUI_EL_CLIENT_ID_DE_ESCRITORIO.apps.googleusercontent.com';

  /// Secreto del cliente de escritorio.
  /// Nota: Google sabe que en apps de escritorio este "secreto" no se
  /// puede ocultar del todo; aun asi no lo publiques en GitHub.
  static const String desktopClientSecret = 'PEGA_AQUI_EL_CLIENT_SECRET';

  /// Cliente OAuth tipo "Aplicacion web" (Android lo pide como serverClientId).
  static const String webClientId =
      'PEGA_AQUI_EL_CLIENT_ID_WEB.apps.googleusercontent.com';

  /// Zona horaria para programar las notificaciones.
  static const String zonaHoraria = 'America/Mexico_City';

  /// Devuelve true si todavia no se pegaron los datos reales.
  /// (Android solo necesita el ID web; Windows el de escritorio.)
  static bool get faltaConfigurar => Platform.isAndroid
      ? webClientId.startsWith('PEGA_AQUI')
      : desktopClientId.startsWith('PEGA_AQUI') ||
          desktopClientSecret.startsWith('PEGA_AQUI');
}
