// Muestra y programa las notificaciones.
//  - Android: se programan en el sistema (suenan aunque la app este cerrada).
//  - Windows: la app vive junto al reloj y revisa cada 30 s (ver controlador).

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdatos;
import 'package:timezone/timezone.dart' as tz;

import '../config/google_config.dart';
import '../models/recordatorio.dart';

class Notificaciones {
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  // Canal "alarma": suena con el tono y el VOLUMEN DE ALARMA del celular
  // (no el de notificaciones, que muchas veces esta en silencio) y vibra.
  // Android no deja cambiar el sonido de un canal ya creado, por eso es
  // un canal nuevo; el anterior ('recordatorios') se borra al iniciar.
  static const _canal = 'recordatorios_alarma';

  static final _detalles = NotificationDetails(
    android: AndroidNotificationDetails(
      _canal,
      'Recordatorios (con sonido)',
      channelDescription: 'Avisos de tus recordatorios, con tono de alarma',
      importance: Importance.max,
      priority: Priority.high,
      category: AndroidNotificationCategory.alarm,
      playSound: true,
      sound: const UriAndroidNotificationSound(
          'content://settings/system/alarm_alert'),
      audioAttributesUsage: AudioAttributesUsage.alarm,
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 600, 400, 600, 400, 600]),
      visibility: NotificationVisibility.private, // nota oculta en pantalla bloqueada
    ),
    windows: const WindowsNotificationDetails(),
  );

  // Las notificaciones de recordatorios usan identificadores no negativos.
  static const _idProblemaSync = -1208;

  Future<void> avisarProblemaSync() => _plugin.show(
        _idProblemaSync,
        'Recordatorios lleva 10 minutos sin sincronizar',
        'Revisa la conexión. Si sigue pendiente, abre Recordatorios.',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'recordatorios_sync_problemas',
            'Problemas de sincronización',
            importance: Importance.defaultImportance,
            onlyAlertOnce: true,
          ),
        ),
      );

  Future<void> limpiarProblemaSync() => _plugin.cancel(_idProblemaSync);

  // Zona horaria del equipo (ej. America/Bogota). Si falla, la de config.
  Future<String> _zonaDelEquipo() async {
    try {
      final dynamic r = await FlutterTimezone.getLocalTimezone();
      final String id = r is String ? r : (r.identifier as String);
      tz.getLocation(id); // valida que exista
      return id;
    } catch (_) {
      return GoogleConfig.zonaHoraria;
    }
  }

  Future<void> iniciar({bool pedirPermisos = true}) async {
    tzdatos.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation(await _zonaDelEquipo()));

    const ajustes = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      windows: WindowsInitializationSettings(
        appName: 'Recordatorios',
        appUserModelId: 'RamiroRojas.Recordatorios.App.1',
        guid: '1738d08b-977a-455a-8f0e-cdddf76c9722',
      ),
    );
    await _plugin.initialize(ajustes);

    if (Platform.isAndroid && pedirPermisos) {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission(); // Android 13+
      // Canal viejo sin sonido de alarma: se quita para que no se duplique.
      await android?.deleteNotificationChannel('recordatorios');

      // Permiso de "alarmas exactas": lo pedimos UNA sola vez. Si no lo das,
      // los avisos llegan igual, solo que con unos minutos de margen.
      final puede = await android?.canScheduleExactNotifications() ?? true;
      final prefs = await SharedPreferences.getInstance();
      if (!puede && !(prefs.getBool('pidio_alarmas_exactas') ?? false)) {
        await prefs.setBool('pidio_alarmas_exactas', true);
        await android?.requestExactAlarmsPermission();
      }
    }
  }

  /// Muestra un aviso ahora mismo.
  /// En Windows es tipo "alarma": se queda en pantalla hasta que tocas
  /// Listo o Abrir, y despues queda guardado en el centro de notificaciones.
  Future<void> mostrar(Recordatorio r) async {
    if (Platform.isWindows) {
      final cuerpo = r.nota.isEmpty ? 'Es hora de tu recordatorio' : r.nota;
      final xml = '<toast scenario="reminder" launch="abrir">'
          '<visual><binding template="ToastGeneric">'
          '<text>\u{1F514} ${_xml(r.titulo)}</text>'
          '<text>${_xml(cuerpo)}</text>'
          '</binding></visual>'
          '<actions>'
          '<action content="Abrir" arguments="abrir" activationType="foreground"/>'
          '<action content="Listo" arguments="dismiss" activationType="system"/>'
          '</actions>'
          '<audio src="ms-winsoundevent:Notification.Reminder"/>'
          '</toast>';
      if (await _mostrarXmlWindows(r.idNotificacion, xml)) return;
    }
    await _plugin.show(
      r.idNotificacion,
      r.titulo,
      r.nota.isEmpty ? null : r.nota,
      _detalles,
    );
  }

  /// Solo Windows: resumen de los proximos recordatorios. Se queda en el
  /// centro de notificaciones (panel de la derecha) hasta que lo borres.
  Future<void> mostrarResumen(List<Recordatorio> lista) async {
    if (!Platform.isWindows) return;
    final ahora = DateTime.now();
    final proximos = <(DateTime, Recordatorio)>[];
    for (final r in lista.where((r) => r.activo)) {
      final f = r.proximaFecha(ahora);
      if (f != null) proximos.add((f, r));
    }
    proximos.sort((a, b) => a.$1.compareTo(b.$1));
    final formato = DateFormat('EEE d MMM, HH:mm', 'es_MX');
    final lineas = proximos.isEmpty
        ? 'No tienes recordatorios pendientes'
        : proximos
            .take(5)
            .map((p) => '\u2022 ${formato.format(p.$1)}  ${p.$2.titulo}')
            .join('\n');
    final xml = '<toast launch="abrir">'
        '<visual><binding template="ToastGeneric">'
        '<text>\u{1F4CB} Tus pr\u00f3ximos recordatorios</text>'
        '<text>${_xml(lineas)}</text>'
        '</binding></visual></toast>';
    await _mostrarXmlWindows(_idResumen, xml);
  }

  static const _idResumen = 990001;

  Future<bool> _mostrarXmlWindows(int id, String xml) async {
    try {
      final win = _plugin.resolvePlatformSpecificImplementation<
          FlutterLocalNotificationsWindows>();
      if (win == null) return false;
      await win.showRawXml(id: id, xml: xml);
      return true;
    } catch (_) {
      return false; // si algo falla, se usa el aviso normal
    }
  }

  // Escapa caracteres especiales para que el XML no se rompa.
  String _xml(String t) => t
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  // Cola: si llegan dos llamadas a la vez, se ejecutan una despues de otra.
  Future<void> _cola = Future.value();

  /// Android: borra lo programado (no lo ya mostrado) y vuelve a programar.
  Future<void> programarTodos(List<Recordatorio> lista) {
    if (!Platform.isAndroid) return Future.value();
    final activos = lista.where((r) => r.activo).toList(); // copia fija
    final tarea = _cola.then((_) => _programarTodos(activos));
    _cola = tarea.catchError((_) {});
    return tarea;
  }

  Future<void> _programarTodos(List<Recordatorio> activos) async {
    // Solo los PENDIENTES: los avisos que ya estan en la barra se quedan.
    await _plugin.cancelAllPendingNotifications();

    for (final r in activos) {
      // 5 s de margen: Android rechaza fechas que ya pasaron.
      final proxima =
          r.proximaFecha(DateTime.now().add(const Duration(seconds: 5)));
      if (proxima == null) continue;

      final cuando = tz.TZDateTime.from(proxima, tz.local);
      final repetir = switch (r.repeticion) {
        Repeticion.diaria => DateTimeComponents.time,
        Repeticion.semanal => DateTimeComponents.dayOfWeekAndTime,
        Repeticion.ninguna => null,
      };

      try {
        await _programar(r, cuando, repetir, AndroidScheduleMode.exactAllowWhileIdle);
      } on PlatformException {
        // Sin permiso de "alarmas exactas": programamos aproximado.
        try {
          await _programar(r, cuando, repetir, AndroidScheduleMode.inexactAllowWhileIdle);
        } catch (_) {}
      } catch (_) {
        // Un recordatorio con error no impide programar los demas.
      }
    }
  }

  Future<void> _programar(Recordatorio r, tz.TZDateTime cuando,
      DateTimeComponents? repetir, AndroidScheduleMode modo) {
    return _plugin.zonedSchedule(
      r.idNotificacion,
      r.titulo,
      r.nota.isEmpty ? null : r.nota,
      cuando,
      _detalles,
      androidScheduleMode: modo,
      matchDateTimeComponents: repetir,
    );
  }
}
