// Widget de pantalla de inicio (solo Android).
// La app le pasa al widget la lista de recordatorios activos en JSON.
// El codigo nativo (Kotlin) calcula solo cuales siguen vigentes y se
// refresca a la hora de cada recordatorio, aunque la app este cerrada.

import 'dart:convert';
import 'dart:io';

import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';

import '../models/recordatorio.dart';

class WidgetAndroid {
  static const _proveedor =
      'com.ramiro.recordatorios.RecordatoriosWidgetProvider';

  Future<void> actualizar(List<Recordatorio> lista) async {
    if (!Platform.isAndroid) return;
    try {
      // Datos crudos para que Kotlin calcule las proximas fechas.
      final activos = lista
          .where((r) => r.activo)
          .map((r) => {
                't': r.titulo,
                'f': r.fecha.millisecondsSinceEpoch,
                'r': r.repeticion.name,
              })
          .toList();
      await HomeWidget.saveWidgetData<String>('json', jsonEncode(activos));
      await HomeWidget.saveWidgetData<String>('actualizado',
          'Sincronizado ${DateFormat('HH:mm').format(DateTime.now())}');
      await HomeWidget.updateWidget(qualifiedAndroidName: _proveedor);
    } catch (_) {
      // Si el widget no esta puesto en la pantalla, no pasa nada.
    }
  }
}
