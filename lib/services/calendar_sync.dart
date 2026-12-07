// Sincroniza los recordatorios con un calendario "Recordatorios" en el
// Google Calendar del usuario.
//
//  - La app crea ese calendario aparte (permiso calendar.app.created):
//    NO puede ver ni tocar los demas calendarios del usuario.
//  - Si en la app de Alexa se elige "Recordatorios" como calendario para
//    eventos nuevos, lo que se dicte a Alexa ("Alexa, agrega ... a mi
//    calendario") llega aqui y la app lo convierte en recordatorio.
//  - Lo que se crea en la app aparece como evento en Google Calendar.
//
// Como sabe la app que evento corresponde a que recordatorio:
// cada evento lleva una propiedad privada "recordatorioId".
// Los eventos creados por Alexa no la traen: se importan con el id
// "gcal-<id del evento>" (el mismo en todos los equipos, asi no se duplican).

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:googleapis/calendar/v3.dart' as cal;
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

import '../config/google_config.dart';
import '../models/recordatorio.dart';

class CalendarSync {
  static const String nombreCalendario = 'Recordatorios';
  static const String _archivoConfig = 'calendario.json';
  static const String _claveRid = 'recordatorioId';
  static const String _claveHecho = 'completado';

  /// true cuando Google respondio que falta el permiso de Calendar
  /// (cuentas conectadas antes de la version 1.2.0) o que la API esta apagada.
  static bool faltaPermiso = false;

  /// Combina [lista] con los eventos del calendario y devuelve la lista nueva.
  /// Si algo falla con Calendar, devuelve [lista] sin cambios: Drive sigue.
  Future<List<Recordatorio>> sincronizar(http.Client cliente,
      drive.DriveApi driveApi, String carpetaId, List<Recordatorio> lista) async {
    final api = cal.CalendarApi(cliente);
    try {
      final zona = await _zonaHoraria();
      final calId = await _obtenerCalendario(api, driveApi, carpetaId, zona);
      final eventos = await _todosLosEventos(api, calId);
      final resultado = await _combinar(api, calId, zona, lista, eventos);
      faltaPermiso = false;
      return resultado;
    } on cal.DetailedApiRequestError catch (e) {
      if (e.status == 403 || e.status == 401) faltaPermiso = true;
      debugPrint('Google Calendar: ${e.status} ${e.message}');
      return lista;
    } catch (e) {
      debugPrint('Google Calendar: ${e.runtimeType}');
      return lista;
    }
  }

  // ------------------------------------------------------------- combinar
  Future<List<Recordatorio>> _combinar(cal.CalendarApi api, String calId,
      String zona, List<Recordatorio> lista, List<cal.Event> eventos) async {
    final porId = {for (final r in lista) r.id: r};

    // Eventos indexados por recordatorio (preferimos los no cancelados).
    final porRid = <String, cal.Event>{};
    for (final e in eventos) {
      final rid = e.extendedProperties?.private?[_claveRid];
      if (rid == null) continue;
      final previo = porRid[rid];
      if (previo == null || previo.status == 'cancelled') porRid[rid] = e;
    }

    // 1) Eventos nuevos que no vienen de la app (por ejemplo, de Alexa).
    for (final e in eventos) {
      if (e.extendedProperties?.private?[_claveRid] != null) continue;
      if (e.status == 'cancelled' || e.id == null) continue;
      // Una fecha cambiada de un evento que se repite: no es uno nuevo.
      if (e.recurringEventId != null) continue;
      final r = _desdeEvento('gcal-${e.id}', e);
      if (!porId.containsKey(r.id)) porId[r.id] = r;
      // Lo marcamos para reconocerlo en la siguiente vuelta.
      await api.events.patch(
        cal.Event(
            extendedProperties: cal.EventExtendedProperties(
                private: {_claveRid: r.id, _claveHecho: '0'})),
        calId,
        e.id!,
      );
      porRid[r.id] = e;
    }

    // 2) Recordatorios de la app frente a sus eventos.
    for (final r in List<Recordatorio>.of(porId.values)) {
      final e = porRid[r.id];

      if (r.borrado) {
        if (e != null && e.status != 'cancelled' && e.id != null) {
          await _borrarEvento(api, calId, e.id!);
        }
        continue;
      }

      if (e == null) {
        await api.events.insert(_aEvento(r, zona), calId);
        continue;
      }

      final cambioEnCalendario =
          e.updated != null && e.updated!.toUtc().isAfter(r.actualizado);

      if (e.status == 'cancelled') {
        if (cambioEnCalendario) {
          // Lo borraron en Google Calendar: lo borramos tambien aqui.
          porId[r.id] = _conFecha(r, borrado: true, actualizado: e.updated!);
        } else {
          await api.events.insert(_aEvento(r, zona), calId);
        }
        continue;
      }

      final desdeCalendario = _desdeEvento(r.id, e);
      if (_mismoContenido(r, desdeCalendario)) continue; // Nada que hacer

      if (cambioEnCalendario) {
        porId[r.id] = desdeCalendario; // Ganan los cambios de Calendar
      } else {
        await api.events.patch(_aEvento(r, zona), calId, e.id!);
      }
    }
    return porId.values.toList();
  }

  // ------------------------------------------------------------- conversiones
  Recordatorio _desdeEvento(String id, cal.Event e) {
    final inicio = e.start;
    DateTime fecha;
    if (inicio?.dateTime != null) {
      fecha = inicio!.dateTime!.toLocal();
    } else if (inicio?.date != null) {
      // Evento de todo el dia: avisamos a las 9:00.
      final d = inicio!.date!;
      fecha = DateTime(d.year, d.month, d.day, 9);
    } else {
      fecha = DateTime.now();
    }
    final reglas = (e.recurrence ?? const []).join(';').toUpperCase();
    final repeticion = reglas.contains('FREQ=DAILY')
        ? Repeticion.diaria
        : reglas.contains('FREQ=WEEKLY')
            ? Repeticion.semanal
            : Repeticion.ninguna;
    return Recordatorio(
      id: id,
      titulo: (e.summary ?? '').trim().isEmpty ? '(Sin titulo)' : e.summary!.trim(),
      nota: e.description ?? '',
      fecha: fecha,
      repeticion: repeticion,
      completado: e.extendedProperties?.private?[_claveHecho] == '1',
      actualizado: (e.updated ?? DateTime.now()).toUtc(),
    );
  }

  cal.Event _aEvento(Recordatorio r, String zona) {
    final inicio = r.fecha;
    final fin = inicio.add(const Duration(minutes: 30));
    return cal.Event(
      summary: r.titulo,
      // Vacios (no null) para que un cambio en la app tambien los borre en Calendar.
      description: r.nota,
      start: cal.EventDateTime(dateTime: inicio, timeZone: zona),
      end: cal.EventDateTime(dateTime: fin, timeZone: zona),
      recurrence: switch (r.repeticion) {
        Repeticion.diaria => ['RRULE:FREQ=DAILY'],
        Repeticion.semanal => ['RRULE:FREQ=WEEKLY'],
        Repeticion.ninguna => const <String>[],
      },
      extendedProperties: cal.EventExtendedProperties(private: {
        _claveRid: r.id,
        _claveHecho: r.completado ? '1' : '0',
      }),
    );
  }

  bool _mismoContenido(Recordatorio a, Recordatorio b) =>
      a.titulo == b.titulo &&
      a.nota == b.nota &&
      a.repeticion == b.repeticion &&
      a.completado == b.completado &&
      a.fecha.difference(b.fecha).inMinutes.abs() < 1;

  Recordatorio _conFecha(Recordatorio r,
          {required bool borrado, required DateTime actualizado}) =>
      Recordatorio(
        id: r.id,
        titulo: r.titulo,
        nota: r.nota,
        fecha: r.fecha,
        repeticion: r.repeticion,
        completado: r.completado,
        borrado: borrado,
        actualizado: actualizado.toUtc(),
      );

  // ------------------------------------------------------------- Google
  Future<List<cal.Event>> _todosLosEventos(
      cal.CalendarApi api, String calId) async {
    final todos = <cal.Event>[];
    String? pagina;
    do {
      final r = await api.events.list(calId,
          showDeleted: true, maxResults: 2500, pageToken: pagina);
      todos.addAll(r.items ?? const []);
      pagina = r.nextPageToken;
    } while (pagina != null);
    return todos;
  }

  Future<void> _borrarEvento(
      cal.CalendarApi api, String calId, String eventoId) async {
    try {
      await api.events.delete(calId, eventoId);
    } on cal.DetailedApiRequestError catch (e) {
      if (e.status != 404 && e.status != 410) rethrow; // Ya no existia
    }
  }

  /// El id del calendario se guarda en Drive (calendario.json) para que
  /// todos los equipos de la misma cuenta usen el mismo calendario.
  Future<String> _obtenerCalendario(cal.CalendarApi api, drive.DriveApi driveApi,
      String carpetaId, String zona) async {
    final guardado = await _leerConfig(driveApi, carpetaId);
    if (guardado != null) {
      try {
        await api.calendars.get(guardado);
        return guardado;
      } on cal.DetailedApiRequestError catch (e) {
        if (e.status != 404) rethrow; // Lo borraron: creamos otro
      }
    }
    final nuevo = await api.calendars.insert(
        cal.Calendar(summary: nombreCalendario, timeZone: zona));
    await _guardarConfig(driveApi, carpetaId, nuevo.id!);
    return nuevo.id!;
  }

  Future<String?> _leerConfig(drive.DriveApi api, String carpetaId) async {
    final r = await api.files.list(
      q: "name = '$_archivoConfig' and '$carpetaId' in parents and trashed = false",
      spaces: 'drive',
      orderBy: 'createdTime',
      $fields: 'files(id)',
    );
    final archivos = r.files ?? const <drive.File>[];
    final id = archivos.isEmpty ? null : archivos.first.id;
    if (id == null) return null;
    final media = await api.files.get(id,
        downloadOptions: drive.DownloadOptions.fullMedia) as drive.Media;
    final bytes = <int>[];
    await for (final t in media.stream) {
      bytes.addAll(t);
    }
    try {
      final datos = jsonDecode(utf8.decode(bytes));
      return datos is Map ? datos['calendarId'] as String? : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _guardarConfig(
      drive.DriveApi api, String carpetaId, String calId) async {
    final bytes = utf8.encode(jsonEncode({'calendarId': calId}));
    final media = drive.Media(Stream.value(bytes), bytes.length,
        contentType: 'application/json');
    final r = await api.files.list(
      q: "name = '$_archivoConfig' and '$carpetaId' in parents and trashed = false",
      spaces: 'drive',
      $fields: 'files(id)',
    );
    final archivos = r.files ?? const <drive.File>[];
    final id = archivos.isEmpty ? null : archivos.first.id;
    if (id == null) {
      await api.files.create(
          drive.File()
            ..name = _archivoConfig
            ..mimeType = 'application/json'
            ..parents = [carpetaId],
          uploadMedia: media);
    } else {
      await api.files.update(drive.File(), id, uploadMedia: media);
    }
  }

  Future<String> _zonaHoraria() async {
    try {
      final dynamic r = await FlutterTimezone.getLocalTimezone();
      return r is String ? r : r.identifier as String;
    } catch (_) {
      return GoogleConfig.zonaHoraria;
    }
  }
}
