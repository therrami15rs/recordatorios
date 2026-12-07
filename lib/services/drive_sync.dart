// Sincroniza los recordatorios con un archivo JSON en tu Google Drive.
//
// Ubicacion en Drive:  Mi unidad / Recordatorios App / recordatorios.json
//
// Se usa el permiso "drive.file": la app SOLO puede ver los archivos que
// ella misma creo. No puede leer ni borrar nada mas de tu Drive.

import 'dart:convert';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

import '../models/recordatorio.dart';
import 'calendar_sync.dart';

class DriveSync {
  static const String nombreCarpeta = 'Recordatorios App';
  static const String nombreArchivo = 'recordatorios.json';
  static const String _tipoCarpeta = 'application/vnd.google-apps.folder';

  /// Descarga lo que hay en Drive, lo combina con [locales],
  /// sube el resultado y lo devuelve.
  Future<List<Recordatorio>> sincronizar(
      http.Client cliente, List<Recordatorio> locales) async {
    final api = drive.DriveApi(cliente);

    final carpetaId = await _obtenerOCrearCarpeta(api);
    final archivo = await _buscarArchivo(api, carpetaId);

    var remotos = <Recordatorio>[];
    if (archivo?.id != null) {
      remotos = await _descargar(api, archivo!.id!);
    }

    var combinados = combinar(locales, remotos);
    // Google Calendar (calendario "Recordatorios", donde escribe Alexa).
    // Si falla, Drive sigue funcionando igual.
    combinados =
        await CalendarSync().sincronizar(cliente, api, carpetaId, combinados);
    await _subir(api, carpetaId, archivo?.id, combinados);
    return combinados;
  }

  Future<String> _obtenerOCrearCarpeta(drive.DriveApi api) async {
    final resultado = await api.files.list(
      q: "mimeType = '$_tipoCarpeta' and name = '$nombreCarpeta' "
          "and trashed = false",
      spaces: 'drive',
      orderBy: 'createdTime', // Si hubiera duplicados, todos usan el mas antiguo
      $fields: 'files(id, name)',
    );
    final existentes = resultado.files ?? const [];
    if (existentes.isNotEmpty && existentes.first.id != null) {
      return existentes.first.id!;
    }
    final nueva = drive.File()
      ..name = nombreCarpeta
      ..mimeType = _tipoCarpeta;
    final creada = await api.files.create(nueva, $fields: 'id');
    return creada.id!;
  }

  Future<drive.File?> _buscarArchivo(
      drive.DriveApi api, String carpetaId) async {
    final resultado = await api.files.list(
      q: "name = '$nombreArchivo' and '$carpetaId' in parents "
          "and trashed = false",
      spaces: 'drive',
      orderBy: 'createdTime', // Si hubiera duplicados, todos usan el mas antiguo
      $fields: 'files(id, name, modifiedTime)',
    );
    final archivos = resultado.files ?? const [];
    return archivos.isEmpty ? null : archivos.first;
  }

  Future<List<Recordatorio>> _descargar(
      drive.DriveApi api, String archivoId) async {
    final media = await api.files.get(
      archivoId,
      downloadOptions: drive.DownloadOptions.fullMedia,
    ) as drive.Media;

    final bytes = <int>[];
    await for (final trozo in media.stream) {
      bytes.addAll(trozo);
    }
    try {
      final datos = jsonDecode(utf8.decode(bytes));
      if (datos is Map<String, dynamic>) return listaDesdeJson(datos);
    } catch (_) {
      // Si alguien edito el archivo a mano y lo dano, lo reescribimos.
    }
    return [];
  }

  Future<void> _subir(drive.DriveApi api, String carpetaId, String? archivoId,
      List<Recordatorio> lista) async {
    final bytes = utf8.encode(
        const JsonEncoder.withIndent('  ').convert(listaAJson(lista)));
    final media = drive.Media(Stream.value(bytes), bytes.length,
        contentType: 'application/json');

    if (archivoId == null) {
      final nuevo = drive.File()
        ..name = nombreArchivo
        ..mimeType = 'application/json'
        ..parents = [carpetaId];
      await api.files.create(nuevo, uploadMedia: media, $fields: 'id');
    } else {
      await api.files.update(drive.File(), archivoId, uploadMedia: media);
    }
  }
}
