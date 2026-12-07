// Inicio de sesion con Google.
//  - Android: usa google_sign_in (la ventanita nativa de cuentas de Google).
//  - Windows: abre el navegador, tu aceptas, y Google regresa a la app.
//    El token se guarda CIFRADO con flutter_secure_storage.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/google_config.dart';

/// Permiso de Drive: solo archivos creados por esta app.
const List<String> permisosDrive = [drive.DriveApi.driveFileScope];

/// Permiso de Calendar: solo calendarios creados por esta app
/// (el calendario "Recordatorios"). No ve los demas calendarios.
const String permisoCalendario =
    'https://www.googleapis.com/auth/calendar.app.created';

/// Lo que se pide al conectar (version 1.2.0 en adelante).
const List<String> permisosTodos = [...permisosDrive, permisoCalendario];

abstract class AuthGoogle {
  factory AuthGoogle() =>
      Platform.isAndroid ? _AuthAndroid() : _AuthEscritorio();

  /// Correo de la cuenta conectada (o null).
  String? get correo;
  bool get conectado;

  /// Intenta reconectar sin mostrar nada al usuario.
  Future<bool> iniciarSilencioso();

  /// Muestra el login de Google. Llamar solo desde un boton.
  /// [correo] = cuenta sugerida (Windows la preselecciona en el navegador).
  Future<bool> iniciarSesion({String? correo});

  Future<void> cerrarSesion();

  /// Cliente HTTP con el token listo para la API de Drive.
  Future<http.Client?> cliente();

  /// true si hay que cerrar el cliente despues de usarlo.
  bool get clienteDesechable;

  /// Descarta el permiso guardado para pedir uno nuevo.
  void olvidarToken();
}

// ---------------------------------------------------------------- Android
class _AuthAndroid implements AuthGoogle {
  static const _claveCuenta = 'google_cuenta_drive_android';
  final _preferencias = SharedPreferencesAsync();
  final _authSinPantalla = AuthGoogleFondo();
  String? _correoVinculado;
  final GoogleSignIn _gsi = GoogleSignIn.instance;
  GoogleSignInAccount? _cuenta;
  Future<void>? _inicializacion;

  Future<void> _iniciar() => _inicializacion ??= _gsi.initialize(
    serverClientId: GoogleConfig.webClientId,
  );

  @override
  String? get correo => _correoVinculado;

  @override
  bool get conectado => _correoVinculado != null;

  @override
  bool get clienteDesechable => true;

  @override
  Future<bool> iniciarSilencioso() async {
    // Credential Manager puede abrir un selector incluso en el flujo ligero.
    // Reservamos toda interacción con Google para el botón Conectar.
    _correoVinculado = await _authSinPantalla.correoVinculado();
    return conectado;
  }

  @override
  Future<bool> iniciarSesion({String? correo}) async {
    await _iniciar();
    final cuenta = await _gsi.authenticate(scopeHint: permisosTodos);
    // Pedimos el permiso de Drive (aparece la pantalla de "Permitir").
    await cuenta.authorizationClient.authorizeScopes(permisosTodos);
    await _preferencias.setString(_claveCuenta, cuenta.email);
    olvidarToken();
    _cuenta = cuenta;
    _correoVinculado = cuenta.email;
    return true;
  }

  @override
  Future<void> cerrarSesion() async {
    await _iniciar();
    await _preferencias.remove(_claveCuenta);
    await _gsi.signOut();
    _cuenta = null;
    _correoVinculado = null;
    _token = null;
    _vence = null;
  }

  // Ultimo permiso (token) que nos dio Google y cuando vence.
  // Se reutiliza mientras siga vigente: asi no se le pide a Android
  // cada 2 minutos (a veces no lo entrega si la app esta en segundo plano).
  String? _token;
  DateTime? _vence;

  @override
  void olvidarToken() {
    _token = null;
    _vence = null;
  }

  @override
  Future<http.Client?> cliente() async {
    final cuenta = _cuenta;
    if (cuenta == null) {
      final correo = _correoVinculado;
      return correo == null ? null : _authSinPantalla.cliente(correo);
    }

    final ahora = DateTime.now();
    final vigente = _token != null && _vence != null;

    // 1) Token con mas de 5 minutos de vida: lo reutilizamos.
    if (vigente && _vence!.isAfter(ahora.add(const Duration(minutes: 5)))) {
      return _clienteCon(_token!, _vence!);
    }

    // 2) Pedimos uno nuevo sin mostrar nada al usuario.
    try {
      // Primero con Calendar; las cuentas conectadas antes de la 1.2.0
      // solo tienen Drive, asi que si no hay, seguimos solo con Drive.
      final autorizacion = await cuenta.authorizationClient
              .authorizationForScopes(permisosTodos) ??
          await cuenta.authorizationClient.authorizationForScopes(permisosDrive);
      if (autorizacion != null) {
        _token = autorizacion.accessToken;
        _vence = ahora.add(const Duration(minutes: 55)); // duran ~60 min
        return _clienteCon(_token!, _vence!);
      }
    } catch (_) {
      // Fallo pasajero (sin red, app en segundo plano...). Seguimos abajo.
    }

    // 3) Si el anterior aun no vence, lo usamos mientras tanto.
    if (vigente && _vence!.isAfter(ahora)) return _clienteCon(_token!, _vence!);
    return null;
  }

  static http.Client _clienteCon(String token, DateTime vence) =>
      authenticatedClient(
        http.Client(),
        AccessCredentials(
          AccessToken('Bearer', token, vence.toUtc()),
          null,
          permisosTodos,
        ),
    closeUnderlyingClient: true,
      );
}

/// Autoriza Drive para la cuenta vinculada sin abrir el selector de Google.
/// El motor Flutter del servicio no tiene una Activity de Android.
class AuthGoogleFondo {
  static const _claveUltimoExito = 'google_ultimo_exito_android';

  Future<void> registrarExito(String correo) => _preferencias.setString(
        _claveUltimoExito,
        '$correo|${DateTime.now().millisecondsSinceEpoch}',
      );

  Future<DateTime?> ultimoExito(String correo) async {
    final valor = await _preferencias.getString(_claveUltimoExito);
    final prefijo = '$correo|';
    if (valor == null || !valor.startsWith(prefijo)) return null;
    final ms = int.tryParse(valor.substring(prefijo.length));
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  final _preferencias = SharedPreferencesAsync();
  late final _plataforma = GoogleSignInPlatform.instance;
  Future<void>? _inicializacion;
  String? _ultimoToken;

  Future<void> descartarToken() async {
    final token = _ultimoToken;
    _ultimoToken = null;
    if (token == null) return;
    await _plataforma
        .clearAuthorizationToken(ClearAuthorizationTokenParams(accessToken: token))
        .timeout(const Duration(seconds: 10));
  }

  Future<String?> correoVinculado() =>
      _preferencias.getString(_AuthAndroid._claveCuenta);

  Future<http.Client?> cliente(String correo) async {
    try {
      await (_inicializacion ??= _plataforma.init(
        InitParameters(serverClientId: GoogleConfig.webClientId),
      ).timeout(const Duration(seconds: 10)));
    } catch (_) {
      _inicializacion = null;
      rethrow;
    }
    pedir(List<String> permisos) =>
        _plataforma.clientAuthorizationTokensForScopes(
          ClientAuthorizationTokensForScopesParameters(
            request: AuthorizationRequestDetails(
              scopes: permisos,
              userId: null,
              email: correo,
              promptIfUnauthorized: false,
            ),
          ),
        ).timeout(const Duration(seconds: 20));
    // Primero con Calendar; si la cuenta aun no lo autorizo, solo Drive.
    final autorizacion = await pedir(permisosTodos) ?? await pedir(permisosDrive);
    if (autorizacion == null || await correoVinculado() != correo) return null;
    _ultimoToken = autorizacion.accessToken;
    return _AuthAndroid._clienteCon(
      autorizacion.accessToken,
      DateTime.now().add(const Duration(minutes: 55)),
    );
  }
}

// ---------------------------------------------------------------- Windows
class _AuthEscritorio implements AuthGoogle {
  static const _claveCredenciales = 'google_credenciales';
  static const _claveCorreo = 'google_correo';

  final _almacen = const FlutterSecureStorage();
  AutoRefreshingAuthClient? _cliente;
  StreamSubscription<AccessCredentials>? _escucha;
  String? _correo;

  ClientId get _clientId =>
      ClientId(GoogleConfig.desktopClientId, GoogleConfig.desktopClientSecret);

  @override
  String? get correo => _correo;

  @override
  bool get conectado => _cliente != null;

  @override
  bool get clienteDesechable => false;

  @override
  void olvidarToken() {} // En Windows el token se renueva solo

  @override
  Future<bool> iniciarSilencioso() async {
    try {
      final texto = await _almacen.read(key: _claveCredenciales);
      if (texto == null) return false;
      final credenciales = AccessCredentials.fromJson(
          jsonDecode(texto) as Map<String, dynamic>);
      if (credenciales.refreshToken == null) return false;
      _usarCliente(autoRefreshingClient(_clientId, credenciales, http.Client()));
      _correo = await _almacen.read(key: _claveCorreo);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> iniciarSesion({String? correo}) async {
    // Abre el navegador; googleapis_auth levanta un mini servidor en
    // 127.0.0.1 para recibir la respuesta de Google.
    // login_hint hace que Google preseleccione el correo que escribiste.
    final pista = (correo == null || correo.isEmpty)
        ? ''
        : '&login_hint=${Uri.encodeQueryComponent(correo)}';
    final cliente = await clientViaUserConsent(
      _clientId,
      permisosTodos,
      (url) => launchUrl(Uri.parse('$url$pista'),
          mode: LaunchMode.externalApplication),
    ).timeout(const Duration(minutes: 5)); // Por si cierras el navegador
    _usarCliente(cliente);
    await _guardar(cliente.credentials);

    // Obtenemos el correo para mostrarlo en pantalla.
    try {
      final about =
          await drive.DriveApi(cliente).about.get($fields: 'user(emailAddress)');
      _correo = about.user?.emailAddress;
      if (_correo != null) {
        await _almacen.write(key: _claveCorreo, value: _correo);
      }
    } catch (_) {}
    return true;
  }

  void _usarCliente(AutoRefreshingAuthClient cliente) {
    _escucha?.cancel();
    _cliente?.close();
    _cliente = cliente;
    // Cada vez que el token se renueva solo, lo volvemos a guardar.
    _escucha = cliente.credentialUpdates.listen(_guardar);
  }

  Future<void> _guardar(AccessCredentials c) =>
      _almacen.write(key: _claveCredenciales, value: jsonEncode(c.toJson()));

  @override
  Future<void> cerrarSesion() async {
    await _escucha?.cancel();
    _cliente?.close();
    _cliente = null;
    _correo = null;
    await _almacen.delete(key: _claveCredenciales);
    await _almacen.delete(key: _claveCorreo);
  }

  @override
  Future<http.Client?> cliente() async => _cliente;
}
