// Punto de entrada de la app de Recordatorios.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'controlador.dart';
import 'pantallas/bienvenida.dart';
import 'pantallas/flotante.dart';
import 'pantallas/inicio.dart';
import 'services/escritorio.dart';
import 'services/servicio_fondo.dart';

// En Windows, "args" trae "--minimizado" cuando arranca con la PC,
// y "--correo=xxx" cuando lo abre el instalador.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es_MX');

  // ¿Ya se completo el asistente de primera vez?
  final prefs = await SharedPreferences.getInstance();
  final bienvenidaCompleta = prefs.getBool(Controlador.claveBienvenida) ?? false;
  String? correo = prefs.getString(Controlador.claveCorreo);
  for (final a in args) {
    if (a.startsWith('--correo=')) {
      final c = a.substring('--correo='.length).trim();
      if (c.isNotEmpty) {
        correo = c;
        await prefs.setString(Controlador.claveCorreo, c);
      }
    }
  }

  Escritorio? escritorio;
  if (Platform.isWindows) {
    escritorio = Escritorio();
    // Mientras no termine el asistente, se abre en ventana normal.
    await escritorio.iniciar(
        minimizado:
            bienvenidaCompleta && args.contains(Escritorio.argMinimizado));
  }

  final ctrl = Controlador(
      escritorio: escritorio,
      bienvenidaCompleta: bienvenidaCompleta,
      correoEsperado: correo);
  runApp(AppRecordatorios(ctrl: ctrl));

  // Android: servicio que sincroniza cada 2 minutos (y refresca el widget).
  // La primera vez lo arranca el asistente (porque pide permisos).
  if (bienvenidaCompleta) iniciarServicioFondo().catchError((_) {});
  ctrl.iniciar(); // Carga datos y sincroniza sin bloquear la pantalla
}

class AppRecordatorios extends StatelessWidget {
  const AppRecordatorios({super.key, required this.ctrl});

  final Controlador ctrl;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Recordatorios',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.blue, useMaterial3: true),
      darkTheme: ThemeData(
          colorSchemeSeed: Colors.blue,
          brightness: Brightness.dark,
          useMaterial3: true),
      // Calendario y textos del sistema en espanol
      locale: const Locale('es', 'MX'),
      supportedLocales: const [Locale('es', 'MX'), Locale('es')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // En Windows: ventana flotante o app completa, segun el modo.
      // Primera vez: asistente. Despues: en Windows ventana flotante o
      // app completa, segun el modo.
      home: ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) {
          if (!ctrl.bienvenidaCompleta) return PantallaBienvenida(ctrl: ctrl);
          if (ctrl.escritorio == null) return PantallaInicio(ctrl: ctrl);
          return ValueListenableBuilder<bool>(
            valueListenable: ctrl.escritorio!.flotante,
            builder: (context, flotante, _) => flotante
                ? PantallaFlotante(ctrl: ctrl)
                : PantallaInicio(ctrl: ctrl),
          );
        },
      ),
    );
  }
}
