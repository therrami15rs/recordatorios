// Pantalla principal: lista de recordatorios.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/calendar_sync.dart';
import '../controlador.dart';
import '../models/recordatorio.dart';
import 'boton_eliminar.dart';
import 'editar.dart';

class PantallaInicio extends StatelessWidget {
  const PantallaInicio({super.key, required this.ctrl});

  final Controlador ctrl;

  void _abrirEditor(BuildContext context, [Recordatorio? r]) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PantallaEditar(ctrl: ctrl, original: r)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        final lista = ctrl.visibles;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Recordatorios'),
            actions: [
              if (ctrl.sincronizando)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: SizedBox(
                      width: 20, height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2)),
                )
              else
                IconButton(
                  tooltip: 'Sincronizar con Drive',
                  icon: const Icon(Icons.sync),
                  onPressed: ctrl.auth.conectado ? ctrl.sincronizar : null,
                ),
            ],
          ),
          drawer: _Menu(ctrl: ctrl),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _abrirEditor(context),
            icon: const Icon(Icons.add),
            label: const Text('Nuevo'),
          ),
          body: Column(
            children: [
              if (!Platform.isAndroid && !ctrl.auth.conectado && ctrl.error == null)
                _BannerConectar(ctrl: ctrl),
              if (ctrl.error != null)
                MaterialBanner(
                  content: Text(ctrl.error!),
                  leading: const Icon(Icons.warning_amber),
                  actions: [
                    if (ctrl.auth.conectado && CalendarSync.faltaPermiso)
                      TextButton(
                        onPressed: ctrl.conectarGoogle,
                        child: const Text('Dar permiso'),
                      )
                    else if (ctrl.auth.conectado)
                      TextButton(
                        onPressed: ctrl.sincronizar,
                        child: const Text('Reintentar'),
                      )
                    else
                      TextButton(
                        onPressed: ctrl.conectarGoogle,
                        child: const Text('Conectar'),
                      ),
                  ],
                ),
              Expanded(
                child: lista.isEmpty
                    ? const Center(
                        child: Text('No tienes recordatorios.\nToca "Nuevo".',
                            textAlign: TextAlign.center))
                    : RefreshIndicator(
                        onRefresh: ctrl.sincronizar,
                        child: ListView.builder(
                          padding: const EdgeInsets.only(bottom: 88),
                          itemCount: lista.length,
                          itemBuilder: (context, i) => _Fila(
                            r: lista[i],
                            ctrl: ctrl,
                            alTocar: () => _abrirEditor(context, lista[i]),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila({required this.r, required this.ctrl, required this.alTocar});

  final Recordatorio r;
  final Controlador ctrl;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final formato = DateFormat('EEE d MMM, HH:mm', 'es_MX');
    final proxima = r.proximaFecha(DateTime.now());
    final vencido = r.activo && proxima == null;
    final texto = proxima != null ? formato.format(proxima) : formato.format(r.fecha);

    return Dismissible(
      key: ValueKey(r.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: Colors.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (_) => eliminarRecordatorio(context, ctrl, r),
      child: ListTile(
        leading: Checkbox(
          value: r.completado,
          onChanged: (_) => ctrl.alternarCompletado(r),
        ),
        title: Text(
          r.titulo,
          style: r.completado
              ? const TextStyle(decoration: TextDecoration.lineThrough)
              : null,
        ),
        subtitle: Text(
          '$texto · ${r.repeticion.texto}${vencido ? ' · ya paso' : ''}'
          '${r.nota.isNotEmpty ? '\n${r.nota}' : ''}',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: BotonEliminarRecordatorio(ctrl: ctrl, recordatorio: r),
        isThreeLine: r.nota.isNotEmpty,
        onTap: alTocar,
      ),
    );
  }
}

class _BannerConectar extends StatelessWidget {
  const _BannerConectar({required this.ctrl});
  final Controlador ctrl;

  @override
  Widget build(BuildContext context) {
    return MaterialBanner(
      leading: const Icon(Icons.cloud_off),
      content: const Text(
          'Conecta tu Google Drive para ver tus recordatorios en todos tus equipos.'),
      actions: [
        FilledButton(
          onPressed: ctrl.conectarGoogle,
          child: const Text('Conectar'),
        ),
      ],
    );
  }
}

class _Menu extends StatelessWidget {
  const _Menu({required this.ctrl});
  final Controlador ctrl;

  @override
  Widget build(BuildContext context) {
    final formato = DateFormat('HH:mm', 'es_MX');
    return Drawer(
      child: ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) => ListView(
          children: [
            DrawerHeader(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  const Icon(Icons.notifications_active, size: 40),
                  const SizedBox(height: 8),
                  Text(ctrl.auth.correo ??
                      (ctrl.auth.conectado ? 'Cuenta conectada' : 'Sin cuenta')),
                  if (ctrl.ultimaSincronizacion != null)
                    Text('Ultima sincronizacion: '
                        '${formato.format(ctrl.ultimaSincronizacion!)}'),
                ],
              ),
            ),
            if (ctrl.auth.conectado)
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Desconectar Google Drive'),
                onTap: ctrl.desconectarGoogle,
              )
            else
              ListTile(
                leading: const Icon(Icons.login),
                title: const Text('Conectar Google Drive'),
                onTap: ctrl.conectarGoogle,
              ),
            if (Platform.isWindows) ...[
              const Divider(),
              ListTile(
                leading: const Icon(Icons.picture_in_picture_alt),
                title: const Text('Ventana flotante'),
                subtitle: const Text('Chica y siempre encima de las demas'),
                onTap: () {
                  Navigator.pop(context);
                  ctrl.escritorio?.modoFlotante();
                },
              ),
              SwitchListTile(
                secondary: const Icon(Icons.power_settings_new),
                title: const Text('Iniciar con Windows'),
                subtitle: const Text('Sincroniza desde la bandeja al iniciar sesión'),
                value: ctrl.autoarranque,
                onChanged: ctrl.cambiarAutoarranque,
              ),
              ListTile(
                leading: const Icon(Icons.close),
                title: const Text('Salir por completo'),
                subtitle: const Text('Dejaras de recibir avisos en esta PC'),
                onTap: () => ctrl.escritorio?.salir(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
