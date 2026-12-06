import 'package:flutter/material.dart';

import '../controlador.dart';
import '../models/recordatorio.dart';

class BotonEliminarRecordatorio extends StatelessWidget {
  const BotonEliminarRecordatorio({
    super.key,
    required this.ctrl,
    required this.recordatorio,
  });

  final Controlador ctrl;
  final Recordatorio recordatorio;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Eliminar recordatorio',
    icon: const Icon(Icons.delete_outline),
    onPressed: () => eliminarRecordatorio(context, ctrl, recordatorio),
  );
}

Future<void> eliminarRecordatorio(
  BuildContext context,
  Controlador ctrl,
  Recordatorio recordatorio,
) async {
  // La fila desaparece al borrar. El Scaffold sigue mostrando «Deshacer».
  final avisos = ScaffoldMessenger.of(context);
  try {
    await ctrl.borrar(recordatorio);
  } catch (_) {
    if (avisos.mounted) {
      avisos.showSnackBar(
        const SnackBar(content: Text('No se pudo guardar el borrado.')),
      );
    }
    return;
  }
  if (!avisos.mounted) return;
  avisos.showSnackBar(
    SnackBar(
      content: Text('Eliminado: ${recordatorio.titulo}'),
      action: SnackBarAction(
        label: 'Deshacer',
        onPressed: () async {
          try {
            await ctrl.restaurar(recordatorio);
          } catch (_) {
            if (avisos.mounted) {
              avisos.showSnackBar(
                const SnackBar(
                  content: Text('No se pudo restaurar el recordatorio.'),
                ),
              );
            }
          }
        },
      ),
    ),
  );
}
