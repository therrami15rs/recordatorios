# Recordatorios

App de recordatorios para **Windows y Android** hecha con **Flutter (Dart)**. Cada usuario guarda sus recordatorios en **su propio Google Drive**, así que ve los mismos pendientes en la computadora y en el celular. No usa servidor propio ni base de datos tradicional.

**Versión:** 1.2.0 · **Autor:** Ramiro Rojas Sánchez

- 📄 [Reporte técnico (PDF)](docs/Reporte_tecnico_Recordatorios_1.1.5.pdf): arquitectura, diagramas, tecnologías, decisiones de diseño, seguridad e historial de versiones.
- 🧭 [Arquitectura y contrato de datos](docs/Arquitectura.md)
- 📱 [Guía de instalación para usuarios (PDF)](docs/Guia_instalacion_Recordatorios.pdf)
- ⬇️ **Descargas** (instalador de Windows y APK): sección **Releases** de este repositorio.

## Qué hace

| Función | Windows | Android |
|---|---|---|
| Crear, editar, completar y eliminar con Deshacer | ✅ | ✅ |
| Repetición diaria o semanal | ✅ | ✅ |
| Sincronización con Google Drive cada 2 minutos | ✅ (en la bandeja) | ✅ (servicio en segundo plano) |
| Avisos | Notificaciones de Windows | Programados por el sistema, aunque la app esté cerrada |
| Arranque automático | Ventana flotante al encender la PC | Servicio al encender el celular |
| Vista siempre visible | Ventana flotante encima de todo | Widget en la pantalla de inicio |
| Asistente de primera vez | ✅ | ✅ |
| Google Calendar y Alexa (calendario "Recordatorios") | ✅ | ✅ |

## Google Calendar y Alexa

La app crea en el Google Calendar del usuario un calendario aparte llamado **Recordatorios** y lo sincroniza en ambos sentidos cada 2 minutos:

- Lo que creas en la app aparece como evento en Google Calendar.
- Lo que agregas a ese calendario (en Google Calendar o con Alexa) aparece en la app como recordatorio.

**Configurar Alexa (una vez):** app de Alexa → Más → Configuración → Calendario y correo → Google → vincular la cuenta → en *Calendario para eventos nuevos* elegir **Recordatorios**. Después: *"Alexa, agrega pagar la luz a mi calendario mañana a las 5"*.

Permiso usado: `calendar.app.created` (solo los calendarios creados por la app; no ve los demás).

## Arquitectura en breve

```mermaid
flowchart LR
  subgraph PC["PC con Windows"]
    UIw[Interfaz] --> Cw[Controlador] --> Sw[Servicios] --> Lw[(JSON local)]
  end
  subgraph CEL["Celular Android"]
    UIa[Interfaz y widget] --> Ca[Controlador] --> Sa[Servicios y servicio de fondo] --> La[(JSON local)]
  end
  Sw <-->|HTTPS OAuth 2.0| G[Google OAuth]
  Sa <-->|HTTPS OAuth 2.0| G
  Sw <-->|HTTPS Drive API v3| D[(Drive: Recordatorios App/recordatorios.json)]
  Sa <-->|HTTPS Drive API v3| D
```

- **Offline-first:** cada equipo trabaja con su copia local y la combina con el archivo de Drive.
- **Última escritura gana**, por recordatorio, según el campo `actualizado`.
- **Borrado con marca** (`borrado: true`) durante 60 días, para que viaje al otro equipo.
- **Permiso mínimo:** `drive.file`, la app solo ve los archivos que ella misma crea.

## Estructura

| Carpeta / archivo | Contenido |
|---|---|
| `lib/main.dart` | Arranque de la app y de la ventana en Windows |
| `lib/controlador.dart` | Estado, guardar, sincronizar y avisos de Windows |
| `lib/models/` | Modelo `Recordatorio` y regla para combinar listas |
| `lib/pantallas/` | Bienvenida, inicio, editor, ventana flotante y botón de eliminar |
| `lib/services/` | Google (OAuth), Drive, copia local, notificaciones, bandeja de Windows, widget y servicio de Android |
| `lib/config/google_config.example.dart` | Plantilla de los IDs de Google (la real no se sube) |
| `android/` | Proyecto Android, manifiesto y widget en Kotlin |
| `windows/` | Programa anfitrión de Windows en C++ |
| `instalador/Recordatorios.iss` | Instalador de Windows (Inno Setup) |
| `test/` | Prueba automática de Eliminar y Deshacer |
| `docs/` | Reporte, arquitectura, guía y páginas web de inicio y privacidad |

## Compilar el proyecto

### 1. Requisitos

- Flutter 3.47.4 / Dart 3.13.3 (versiones usadas; el mínimo está en `pubspec.yaml`).
- **Windows:** Visual Studio con "Desarrollo para el escritorio con C++".
- **Android:** Android Studio con Android SDK 36 y JDK 21.
- **Instalador (opcional):** [Inno Setup](https://jrsoftware.org/isdl.php).

```powershell
flutter doctor -v
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

### 2. Configurar Google (necesario para sincronizar)

1. Copia `lib/config/google_config.example.dart` como `lib/config/google_config.dart`.
2. En [Google Cloud Console](https://console.cloud.google.com) crea un proyecto y habilita **Google Drive API**.
3. Habilita también **Google Calendar API** y configura la pantalla de consentimiento con los permisos `https://www.googleapis.com/auth/drive.file` y `https://www.googleapis.com/auth/calendar.app.created`. En modo **Prueba**, agrega tu correo como usuario de prueba.
4. Crea tres clientes OAuth y pega sus datos en `google_config.dart`:
   - **App de escritorio** → `desktopClientId` y `desktopClientSecret` (Windows).
   - **Aplicación web** → `webClientId` (Android lo usa como `serverClientId`).
   - **Android** → paquete `com.ramiro.recordatorios` + huella SHA-1 de la llave que firma el APK (`gradlew signingReport` desde `android/`).

Sin este paso la app funciona solo con la copia local.

### 3. Compilar

| Plataforma | Probar | Versión final |
|---|---|---|
| Windows | `flutter run -d windows` | `flutter build windows --release` |
| Android | `flutter run -d <dispositivo>` | `flutter build apk --release` |

O con un doble clic en **`CONSTRUIR.bat`**: compila el APK y la app de Windows, incluye las DLL de Visual C++ y arma el instalador. Deja todo en `Escritorio\Recordatorios_para_compartir`.

## Seguridad

- Las llaves de Google (`google_config.dart`), los tokens y las llaves de firma **no se suben** (están en `.gitignore`).
- En Windows el token se guarda cifrado con `flutter_secure_storage`; en Android lo maneja el sistema de cuentas de Google.
- Inicio de sesión con OAuth 2.0 y PKCE; todo el tráfico va por HTTPS.

## Limitaciones conocidas

- Si dos equipos suben al mismo tiempo, uno puede pisar al otro (no hay control de versiones del archivo en Drive).
- La resolución de conflictos depende del reloj de cada equipo.
- Windows solo avisa mientras el programa está abierto en la bandeja.
- macOS, iOS y Linux no están implementados.

## Créditos

Desarrollado por Ramiro Rojas Sánchez con apoyo de asistentes de IA (Claude y ChatGPT) para el diseño, la programación, la revisión y la documentación.
