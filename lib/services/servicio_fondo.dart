// Servicio permanente (solo Android): sincroniza con Google Drive cada
// 2 minutos aunque la app este cerrada, y refresca el widget.
// Android exige mostrar una notificacion fija mientras corre.
//
// Corre en un "isolate" aparte: por eso aqui se crea todo de nuevo
// (almacen, login, Drive) en lugar de usar el Controlador de la pantalla.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:googleapis/drive/v3.dart' show DetailedApiRequestError;
import 'package:googleapis_auth/googleapis_auth.dart' show AccessDeniedException;
import 'package:intl/date_symbol_data_local.dart';

import '../models/recordatorio.dart';
import 'almacen_local.dart';
import 'auth_google.dart';
import 'drive_sync.dart';
import 'notificaciones.dart';
import 'widget_android.dart';

const _cadaMs = 2 * 60 * 1000; // 2 minutos

/// Punto de entrada que Android llama al arrancar el servicio.
@pragma('vm:entry-point')
void iniciarManejadorFondo() {
  FlutterForegroundTask.setTaskHandler(_SincronizadorFondo());
}

class _SincronizadorFondo extends TaskHandler {
  bool _ocupado = false;
  final _auth = AuthGoogleFondo();
  final _notif = Notificaciones();
  String? _correoEnRevision;
  DateTime? _primerFallo;
  bool _avisoMostrado = true; // Limpia un aviso anterior al iniciar.
  bool _notifIniciada = false;

  Future<void> _iniciarNotificaciones() async {
    if (_notifIniciada) return;
    await _notif.iniciar(pedirPermisos: false);
    _notifIniciada = true;
  }

  Future<void> _contarFallo(String correo) async {
    final ahora = DateTime.now();
    final primerFallo = _primerFallo ??= ahora;
    final exito = await _auth.ultimoExito(correo);
    final desde = exito != null && exito.isAfter(primerFallo)
        ? exito
        : primerFallo;
    if (ahora.difference(desde) < const Duration(minutes: 10)) {
      if (_avisoMostrado) await _limpiarAviso();
      return;
    }
    if (_avisoMostrado || await _auth.correoVinculado() != correo) return;
    // Antes de alertar, reintenta una vez sin pedir interacción con Google.
    if (await _intentarSincronizar(correo)) return;
    if (await _auth.correoVinculado() != correo) return;
    await _iniciarNotificaciones();
    await _notif.avisarProblemaSync();
    _avisoMostrado = true;
  }

  Future<void> _limpiarAviso() async {
    await _iniciarNotificaciones();
    await _notif.limpiarProblemaSync();
    _avisoMostrado = false;
  }

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    await initializeDateFormatting('es_MX');
    await FlutterForegroundTask.updateService(
      notificationTitle: 'Recordatorios',
      notificationText: 'Widget activo en segundo plano',
    );
    await _sincronizar();
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    _sincronizar();
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  Future<void> _sincronizar() async {
    if (_ocupado) return; // evita dos sincronizaciones encimadas
    _ocupado = true;
    try {
      final correo = await _auth.correoVinculado();
      if (correo != _correoEnRevision) {
        _correoEnRevision = correo;
        _primerFallo = null;
        if (_avisoMostrado) await _limpiarAviso();
      }
      if (correo != null && !await _intentarSincronizar(correo)) {
        await _contarFallo(correo);
      }
    } catch (error) {
      debugPrint('Servicio de sincronizacion: ${error.runtimeType}');
    } finally {
      _ocupado = false;
    }
  }

  Future<bool> _intentarSincronizar(String correo) async {
    final almacen = AlmacenLocal();
    final List<Recordatorio> lista;
    try {
      final cliente = await _auth.cliente(correo);
      if (cliente == null) return false;
      final List<Recordatorio> remoto;
      try {
        final locales = await almacen.cargar();
        remoto = await DriveSync()
            .sincronizar(cliente, locales)
            .timeout(const Duration(seconds: 40));
      } finally {
        // Cierra también las solicitudes pendientes si la conexión se queda trabada.
        cliente.close();
      }
      if (await _auth.correoVinculado() != correo) return false;

      lista = combinar(await almacen.cargar(), remoto);
      await almacen.guardar(lista);
      await WidgetAndroid().actualizar(lista);
    } catch (error) {
      debugPrint('Sincronizacion en segundo plano: ${error.runtimeType}');
      if (error is AccessDeniedException ||
          (error is DetailedApiRequestError && error.status == 401)) {
        try {
          await _auth.descartarToken();
        } catch (error) {
          debugPrint('Renovacion del permiso de Drive: ${error.runtimeType}');
        }
      }
      return false;
    }

    _primerFallo = null;
    try {
      await _auth.registrarExito(correo);
      if (_avisoMostrado) await _limpiarAviso();
      await _iniciarNotificaciones();
      await _notif.programarTodos(lista);
    } catch (error) {
      debugPrint('Avisos de Recordatorios: ${error.runtimeType}');
    }
    return true;
  }
}

/// Asegura que el servicio se inicie al abrir o volver a la app.
Future<void>? _arranqueEnCurso;

Future<void> iniciarServicioFondo({bool pedirPermisos = false}) =>
    _arranqueEnCurso ??= _arrancarServicio(pedirPermisos).whenComplete(() {
      _arranqueEnCurso = null;
    });


Future<void> _arrancarServicio(bool pedirPermisos) async {
  if (!Platform.isAndroid) return;

  FlutterForegroundTask.initCommunicationPort();
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'recordatorios_fondo',
      channelName: 'Sincronizacion de Recordatorios',
      channelDescription: 'Mantiene tus recordatorios al dia con Google Drive',
      onlyAlertOnce: true,
    ),
    iosNotificationOptions: const IOSNotificationOptions(
      showNotification: false,
      playSound: false,
    ),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.repeat(_cadaMs),
      autoRunOnBoot: true, // arranca solo al encender el celular
      autoRunOnMyPackageReplaced: true, // y al instalar una version nueva
      allowWakeLock: true,
      allowWifiLock: true,
    ),
  );

  if (pedirPermisos &&
      await FlutterForegroundTask.checkNotificationPermission() !=
          NotificationPermission.granted) {
    await FlutterForegroundTask.requestNotificationPermission();
  }

  if (await FlutterForegroundTask.isRunningService) return;
  final resultado = await FlutterForegroundTask.startService(
    serviceId: 1207,
    notificationTitle: 'Recordatorios',
    notificationText: 'Widget activo en segundo plano',
    callback: iniciarManejadorFondo,
  );
  if (resultado is ServiceRequestFailure) throw resultado.error;
}
