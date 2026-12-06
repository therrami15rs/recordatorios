// Solo Windows: ventana, ventana flotante, icono junto al reloj y
// arranque automatico.

import 'dart:io';

import 'package:flutter/material.dart' show Alignment, Size, ValueNotifier;
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

class Escritorio with TrayListener, WindowListener {
  /// Argumento con el que Windows abre la app al encender la PC.
  static const argMinimizado = '--minimizado';

  /// true = ventana flotante chica, siempre encima de las demas.
  final flotante = ValueNotifier<bool>(false);

  Future<void> iniciar({required bool minimizado}) async {
    // --- Ventana ---
    await windowManager.ensureInitialized();
    const opciones = WindowOptions(
      size: Size(480, 720),
      minimumSize: Size(380, 500),
      center: true,
      title: 'Recordatorios',
    );
    windowManager.waitUntilReadyToShow(opciones, () async {
      if (minimizado) {
        // El icono de bandeja permite abrir la app cuando se necesite.
        await windowManager.hide();
      } else {
        await windowManager.show();
        await windowManager.focus();
      }
    });
    // Al dar clic en la X no se cierra: se esconde y sigue avisando.
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);

    // --- Icono junto al reloj (bandeja del sistema) ---
    await trayManager.setIcon('assets/icono.ico');
    await trayManager.setToolTip('Recordatorios');
    await trayManager.setContextMenu(Menu(items: [
      MenuItem(key: 'flotante', label: 'Ventana flotante'),
      MenuItem(key: 'abrir', label: 'Abrir completa'),
      MenuItem.separator(),
      MenuItem(key: 'salir', label: 'Salir'),
    ]));
    trayManager.addListener(this);

    // --- Arranque automatico con Windows ---
    launchAtStartup.setup(
      appName: 'Recordatorios',
      appPath: Platform.resolvedExecutable,
      args: [argMinimizado],
    );
  }

  /// Ventana chica, sin bordes, en la esquina superior derecha y
  /// siempre por encima de las demas ventanas.
  Future<void> modoFlotante() async {
    flotante.value = true;
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden,
        windowButtonVisibility: false);
    await windowManager.setMinimumSize(const Size(260, 220));
    await windowManager.setSize(const Size(330, 430));
    await windowManager.setAlwaysOnTop(true);
    await windowManager.setAlignment(Alignment.topRight);
    await windowManager.show();
  }

  /// Ventana normal con toda la app.
  Future<void> modoNormal() async {
    flotante.value = false;
    await windowManager.setAlwaysOnTop(false);
    await windowManager.setTitleBarStyle(TitleBarStyle.normal);
    await windowManager.setMinimumSize(const Size(380, 500));
    await windowManager.setSize(const Size(480, 720));
    await windowManager.center();
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> esconder() => windowManager.hide();

  Future<bool> autoarranqueActivo() => launchAtStartup.isEnabled();

  Future<void> cambiarAutoarranque(bool activar) async {
    activar ? await launchAtStartup.enable() : await launchAtStartup.disable();
  }

  Future<void> salir() async {
    await trayManager.destroy();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  // ---- Eventos ----
  @override
  void onWindowClose() => windowManager.hide();

  @override
  void onTrayIconMouseDown() => modoFlotante();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (menuItem.key == 'flotante') modoFlotante();
    if (menuItem.key == 'abrir') modoNormal();
    if (menuItem.key == 'salir') salir();
  }
}
