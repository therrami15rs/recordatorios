// Guarda una copia local de los recordatorios para que la app
// funcione aunque no haya internet.

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/recordatorio.dart';

class AlmacenLocal {
  Future<File> _archivo() async {
    final carpeta = await getApplicationSupportDirectory();
    return File('${carpeta.path}${Platform.pathSeparator}recordatorios.json');
  }

  Future<List<Recordatorio>> cargar() async {
    try {
      final f = await _archivo();
      if (!await f.exists()) return [];
      final datos = jsonDecode(await f.readAsString());
      if (datos is! Map<String, dynamic>) return [];
      return listaDesdeJson(datos);
    } catch (_) {
      // Archivo danado: empezamos vacio (Drive tiene la copia buena).
      return [];
    }
  }

  // Cola para que dos guardados nunca escriban al mismo tiempo.
  Future<void> _cola = Future.value();

  Future<void> guardar(List<Recordatorio> lista) {
    final json = jsonEncode(listaAJson(lista)); // foto del estado actual
    final tarea = _cola.then((_) async {
      final f = await _archivo();
      // Escribimos en un archivo temporal y luego lo renombramos:
      // asi, si se va la luz a media escritura, no se pierde el archivo.
      // Nombre temporal unico: la app y el servicio pueden escribir casi a la vez.
      final tmp = File('${f.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
      await tmp.writeAsString(json, flush: true);
      await tmp.rename(f.path);
    });
    _cola = tarea.catchError((_) {});
    return tarea;
  }
}
