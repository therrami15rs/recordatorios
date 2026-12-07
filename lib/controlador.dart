// El "cerebro" de la app: guarda la lista, sincroniza con Drive y
// avisa a la pantalla cuando algo cambia (ChangeNotifier).

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:googleapis_auth/googleapis_auth.dart' show AccessDeniedException, ServerRequestFailedException;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'config/google_config.dart';
import 'models/recordatorio.dart';
import 'services/almacen_local.dart';
import 'services/auth_google.dart';
import 'services/calendar_sync.dart';
import 'services/drive_sync.dart';
import 'services/escritorio.dart';
import 'services/notificaciones.dart';
import 'services/servicio_fondo.dart';
import 'services/widget_android.dart';

class Controlador extends ChangeNotifier {
  Controlador({this.escritorio, this.bienvenidaCompleta = true, this.correoEsperado});

  /// false = mostrar el asistente de primera vez.
  bool bienvenidaCompleta;

  /// Correo que la persona escribio (en el instalador o en el asistente).
  String? correoEsperado;

  static const claveBienvenida = 'bienvenida_completa';
  static const claveCorreo = 'correo_esperado';

  final Escritorio? escritorio; // null en Android
  final AuthGoogle auth = AuthGoogle();
  final _almacen = AlmacenLocal();
  final _drive = DriveSync();
  final notificaciones = Notificaciones();
  final _widget = WidgetAndroid(); // widget de pantalla de inicio (Android)

  List<Recordatorio> _todos = [];
  bool sincronizando = false;
  String? error;
  DateTime? ultimaSincronizacion;
  bool autoarranque = false;

  Timer? _timerSync;
  Timer? _timerAvisos;
  DateTime _ultimaRevision = DateTime.now();
  static const _claveUltimaRevision = 'ultima_revision_avisos';
  static const _claveAutoarranqueInicial = 'autoarranque_inicial_hecho';

  /// Lista visible (sin borrados), ordenada por la proxima fecha.
  List<Recordatorio> get visibles {
    final ahora = DateTime.now();
    final lista = _todos.where((r) => !r.borrado).toList();
    lista.sort((a, b) {
      if (a.completado != b.completado) return a.completado ? 1 : -1;
      final fa = a.proximaFecha(ahora) ?? a.fecha;
      final fb = b.proximaFecha(ahora) ?? b.fecha;
      return fa.compareTo(fb);
    });
    return lista;
  }

  Future<void> iniciar() async {
    _todos = await _almacen.cargar();
    notifyListeners();
    unawaited(_widget.actualizar(_todos));

    try {
      await notificaciones.iniciar(pedirPermisos: !bienvenidaCompleta);
    } catch (e) {
      error = 'No se pudieron activar las notificaciones: $e';
    }

    if (escritorio != null) {
      try {
        // La primera vez que se abre la version FINAL (release), se registra
        // sola para iniciar con Windows. En modo prueba (flutter run) no,
        // porque registraria el .exe temporal de depuracion.
        final prefs = await SharedPreferences.getInstance();
        if (kReleaseMode && !(prefs.getBool(_claveAutoarranqueInicial) ?? false)) {
          await escritorio!.cambiarAutoarranque(true);
          await prefs.setBool(_claveAutoarranqueInicial, true);
        }
        autoarranque = await escritorio!.autoarranqueActivo();
      } catch (_) {}
      await _iniciarRevisionWindows();
      // Resumen que se queda en el centro de notificaciones de Windows
      try {
        await notificaciones.mostrarResumen(_todos);
      } catch (_) {}
    }

    // Al regresar a la app, sincroniza de inmediato (en primer plano
    // Android si entrega el permiso de Google).
    _ciclo ??= AppLifecycleListener(onResume: () {
      if (bienvenidaCompleta) {
        unawaited(iniciarServicioFondo().catchError((Object e) {
          debugPrint('No se pudo iniciar el servicio de sincronizacion: ${e.runtimeType}');
        }));
      }
      unawaited(sincronizar());
    });

    if (GoogleConfig.faltaConfigurar) {
      error = 'Falta configurar Google (lib/config/google_config.dart).';
    } else {
      try {
        await auth.iniciarSilencioso();
      } catch (e) {
        error = 'Google: $e';
      }
    }
    notifyListeners();

    // En Windows el temporizador sigue activo aunque la ventana esté oculta.
    _timerSync = Timer.periodic(const Duration(minutes: 2), (_) => sincronizar());

    await sincronizar();
    try {
      await notificaciones.programarTodos(_todos);
    } catch (_) {}
  }

  // ------------------------------------------------------------ Google
  /// Devuelve true si la cuenta quedo conectada.
  Future<bool> conectarGoogle() async {
    error = null;
    notifyListeners();
    try {
      await auth.iniciarSesion(correo: correoEsperado);
      _requiereReconectar = false;
      if (bienvenidaCompleta) {
        unawaited(iniciarServicioFondo().catchError((Object e) {
          debugPrint('No se pudo iniciar el servicio de sincronizacion: ${e.runtimeType}');
        }));
      }
      await sincronizar();
      notifyListeners();
      return true;
    } catch (e) {
      error = _mensajeDeError(e);
      notifyListeners();
      return false;
    }
  }

  /// true si la cuenta conectada no es la que la persona escribio.
  bool get correoNoCoincide {
    final real = auth.correo?.trim().toLowerCase();
    final esperado = correoEsperado?.trim().toLowerCase();
    return real != null && esperado != null && esperado.isNotEmpty && real != esperado;
  }

  Future<void> guardarCorreo(String correo) async {
    correoEsperado = correo.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(claveCorreo, correoEsperado!);
    notifyListeners();
  }

  Future<void> terminarBienvenida() async {
    bienvenidaCompleta = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(claveBienvenida, true);
    notifyListeners();
  }

  // Traduce los errores de Google a algo que cualquiera entienda.
  String _mensajeDeError(Object e) {
    final t = e.toString().toLowerCase();
    if (t.contains('access_denied') || t.contains('access blocked') || t.contains('403')) {
      return 'Google no dej\u00f3 entrar a esta cuenta. Si dice "Acceso bloqueado", '
          'pide a quien te comparti\u00f3 la app que autorice tu correo.';
    }
    if (t.contains('cancel')) {
      return 'Cancelaste el inicio de sesi\u00f3n. Toca "Conectar" para intentarlo otra vez.';
    }
    if (t.contains('timeout')) {
      return 'Se tard\u00f3 demasiado. Toca "Conectar" otra vez y termina los pasos en el navegador.';
    }
    if (t.contains('socket') || t.contains('network')) {
      return 'Sin internet. Revisa tu conexi\u00f3n y vuelve a intentar.';
    }
    return 'No se pudo iniciar sesi\u00f3n: $e';
  }

  Future<void> desconectarGoogle() async {
    await auth.cerrarSesion();
    notifyListeners();
  }

  bool _syncPendiente = false;

  int _fallosToken = 0; // fallos seguidos al pedir permiso a Google
  bool _intentoSilencioso = false;
  bool _requiereReconectar = false;
  AppLifecycleListener? _ciclo;

  Future<void> sincronizar() async {
    if (_requiereReconectar) return;
    if (!auth.conectado) {
      // Si al abrir no habia internet, reintentamos reconectar en silencio.
      if (Platform.isAndroid || _intentoSilencioso || GoogleConfig.faltaConfigurar) return;
      _intentoSilencioso = true;
      try {
        if (!await auth.iniciarSilencioso()) return;
      } catch (_) {
        return;
      } finally {
        _intentoSilencioso = false;
      }
    }
    if (sincronizando) {
      _syncPendiente = true; // Hubo un cambio: sincronizar otra vez al terminar
      return;
    }
    sincronizando = true;
    _syncPendiente = false;
    notifyListeners();

    final cliente = await _clienteSeguro();
    try {
      if (cliente == null) {
        if (Platform.isAndroid) return; // El servicio avisa tras 10 minutos.
        // Puede ser algo pasajero: solo avisamos si falla 3 veces seguidas.
        // Con la app en segundo plano Android casi nunca entrega el permiso:
        // eso es normal y no cuenta. Solo cuenta con la app en pantalla.
        final enPantalla = WidgetsBinding.instance.lifecycleState ==
            AppLifecycleState.resumed;
        if (enPantalla) _fallosToken++;
        if (_fallosToken >= 3) error = 'Vuelve a conectar tu cuenta de Google.';
        return;
      }
      _fallosToken = 0;
      final resultado =
          await _drive.sincronizar(cliente, List<Recordatorio>.of(_todos));
      // Combinamos otra vez por si el usuario cambio algo durante la espera.
      _todos = combinar(_todos, resultado);
      await _almacen.guardar(_todos);
      if (Platform.isAndroid && auth.correo != null) {
        await AuthGoogleFondo().registrarExito(auth.correo!);
      }
      await notificaciones.programarTodos(_todos);
      await _widget.actualizar(_todos);
      ultimaSincronizacion = DateTime.now();
      error = null;
      if (CalendarSync.faltaPermiso) {
        // Cuentas conectadas antes de la 1.2.0: falta autorizar Google Calendar.
        error = 'Para usar Google Calendar y Alexa, toca Dar permiso y acepta el '
            'acceso a calendarios.';
      }
    } on SocketException {
      if (!Platform.isAndroid) error = 'Sin internet. Se sincronizara despues.';
    } on ServerRequestFailedException catch (e) {
      if (!Platform.isWindows) return;
      final respuesta = e.responseContent;
      if (respuesta is Map && respuesta['error'] == 'invalid_grant') {
        // Una renovación fallida de un cliente viejo no debe cerrar una sesión nueva.
        if (!identical(cliente, await auth.cliente())) return;
        _requiereReconectar = true;
        error = 'Tu sesión de Google venció o fue revocada. Vuelve a conectar.';
        try {
          await auth.cerrarSesion();
        } catch (error) {
          debugPrint('No se pudieron limpiar las credenciales: ${error.runtimeType}');
        }
      } else {
        error = 'Error al sincronizar: $e';
      }
    } on AccessDeniedException {
      if (Platform.isAndroid) return;
      // Token revocado o vencido: hay que volver a conectar.
      await auth.cerrarSesion();
      error = 'Google pidio volver a conectar tu cuenta.';
    } catch (e) {
      // 401 = el permiso guardado ya no sirve: se pide uno nuevo la proxima vez.
      if (e.toString().contains('401')) {
        auth.olvidarToken();
      } else if (!Platform.isAndroid) {
        error = 'Error al sincronizar: $e';
      }
    } finally {
      if (cliente != null && auth.clienteDesechable) cliente.close();
      sincronizando = false;
      notifyListeners();
      if (_syncPendiente) unawaited(sincronizar());
    }
  }

  Future<http.Client?> _clienteSeguro() async {
    try {
      return await auth.cliente();
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------ Cambios
  Future<void> guardar({
    String? id,
    required String titulo,
    required String nota,
    required DateTime fecha,
    required Repeticion repeticion,
  }) async {
    final indice = id == null ? -1 : _todos.indexWhere((r) => r.id == id);
    if (indice == -1) {
      _todos.add(Recordatorio(
        id: const Uuid().v4(),
        titulo: titulo,
        nota: nota,
        fecha: fecha,
        repeticion: repeticion,
        actualizado: DateTime.now().toUtc(),
      ));
    } else {
      _todos[indice] = _todos[indice].copiarCon(
        titulo: titulo,
        nota: nota,
        fecha: fecha,
        repeticion: repeticion,
        completado: false,
      );
    }
    await _despuesDeCambiar();
  }

  // Siempre partimos de la version ACTUAL de la lista (pudo llegar una
  // edicion del otro equipo despues de pintar la pantalla).
  Future<void> alternarCompletado(Recordatorio r) =>
      _modificar(r.id, (actual) => actual.copiarCon(completado: !actual.completado));

  Future<void> borrar(Recordatorio r) =>
      _modificar(r.id, (actual) => actual.copiarCon(borrado: true));

  Future<void> restaurar(Recordatorio r) =>
      _modificar(r.id, (actual) => actual.copiarCon(borrado: false));

  Future<void> _modificar(
      String id, Recordatorio Function(Recordatorio actual) cambio) async {
    final i = _todos.indexWhere((x) => x.id == id);
    if (i == -1) return;
    _todos[i] = cambio(_todos[i]);
    await _despuesDeCambiar();
  }

  Future<void> _despuesDeCambiar() async {
    notifyListeners();
    await _almacen.guardar(_todos);
    try {
      await notificaciones.programarTodos(_todos);
    } catch (_) {}
    await _widget.actualizar(_todos);
    unawaited(sincronizar());
  }

  // ------------------------------------------------------------ Windows
  Future<void> cambiarAutoarranque(bool activar) async {
    if (escritorio == null) return;
    await escritorio!.cambiarAutoarranque(activar);
    autoarranque = await escritorio!.autoarranqueActivo();
    notifyListeners();
  }

  Future<void> _iniciarRevisionWindows() async {
    final prefs = await SharedPreferences.getInstance();
    final ahora = DateTime.now();
    final guardada = DateTime.tryParse(prefs.getString(_claveUltimaRevision) ?? '');
    // Si la PC estuvo apagada, avisamos lo pendiente de las ultimas 24 h.
    final limite = ahora.subtract(const Duration(hours: 24));
    if (guardada == null) {
      _ultimaRevision = ahora; // Primera vez: no avisar nada viejo
    } else if (guardada.isBefore(limite)) {
      _ultimaRevision = limite;
    } else {
      _ultimaRevision = guardada;
    }

    await _revisarAvisos();
    _timerAvisos =
        Timer.periodic(const Duration(seconds: 30), (_) => _revisarAvisos());
  }

  /// Avisa de todo lo que "toco" entre la ultima revision y ahora.
  bool _revisando = false;

  Future<void> _revisarAvisos() async {
    if (_revisando) return; // Evita dos revisiones encimadas
    _revisando = true;
    try {
      final ahora = DateTime.now();
      final desde = _ultimaRevision.add(const Duration(milliseconds: 1));
      // Copia fija de la lista: el usuario puede agregar algo mientras tanto.
      final activos = _todos.where((r) => r.activo).toList();
      for (final r in activos) {
        final toca = r.proximaFecha(desde);
        if (toca != null && !toca.isAfter(ahora)) {
          try {
            await notificaciones.mostrar(r);
          } catch (_) {}
        }
      }
      _ultimaRevision = ahora;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_claveUltimaRevision, ahora.toIso8601String());
    } catch (_) {
      // Nunca dejar que un error detenga el reloj de avisos.
    } finally {
      _revisando = false;
    }
  }

  @override
  void dispose() {
    _timerSync?.cancel();
    _timerAvisos?.cancel();
    super.dispose();
  }
}
