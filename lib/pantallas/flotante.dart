// Ventana flotante (solo Windows): chica, siempre encima de las demas,
// con tus proximos recordatorios. Se puede arrastrar desde la barra azul.

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:window_manager/window_manager.dart';

import '../controlador.dart';
import 'boton_eliminar.dart';

class PantallaFlotante extends StatelessWidget {
  const PantallaFlotante({super.key, required this.ctrl});

  final Controlador ctrl;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final formato = DateFormat('EEE d MMM, HH:mm', 'es_MX');

    return Scaffold(
      body: ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) {
          final ahora = DateTime.now();
          final pendientes = ctrl.visibles
              .where((r) => r.activo && r.proximaFecha(ahora) != null)
              .take(8)
              .toList();

          return Column(
            children: [
              // Barra para arrastrar la ventana
              DragToMoveArea(
                child: Container(
                  color: colores.primary,
                  padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                  child: Row(
                    children: [
                      Icon(Icons.notifications_active, color: colores.onPrimary, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('Recordatorios',
                            style: TextStyle(
                                color: colores.onPrimary,
                                fontWeight: FontWeight.bold)),
                      ),
                      IconButton(
                        tooltip: 'Abrir completa',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.open_in_full, color: colores.onPrimary, size: 18),
                        onPressed: () => ctrl.escritorio?.modoNormal(),
                      ),
                      IconButton(
                        tooltip: 'Esconder junto al reloj',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.close, color: colores.onPrimary, size: 18),
                        onPressed: () => ctrl.escritorio?.esconder(),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: pendientes.isEmpty
                    ? const Center(child: Text('Sin recordatorios pendientes'))
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        itemCount: pendientes.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final r = pendientes[i];
                          final cuando = r.proximaFecha(ahora)!;
                          final esHoy = cuando.year == ahora.year &&
                              cuando.month == ahora.month &&
                              cuando.day == ahora.day;
                          return ListTile(
                            dense: true,
                            leading: Checkbox(
                              value: false,
                              onChanged: (_) => ctrl.alternarCompletado(r),
                            ),
                            title: Text(r.titulo,
                                maxLines: 2, overflow: TextOverflow.ellipsis),
                            trailing:
                                BotonEliminarRecordatorio(ctrl: ctrl, recordatorio: r),
                            subtitle: Text(
                              formato.format(cuando),
                              style: TextStyle(
                                  color: esHoy ? colores.error : null,
                                  fontWeight: esHoy ? FontWeight.bold : null),
                            ),
                          );
                        },
                      ),
              ),
              if (ctrl.error != null)
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(ctrl.error!,
                            style: TextStyle(fontSize: 11, color: colores.error),
                            maxLines: 2),
                      ),
                      if (!ctrl.auth.conectado)
                        TextButton(
                          onPressed: ctrl.conectarGoogle,
                          child: const Text('Conectar'),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
