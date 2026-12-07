// Asistente de primera vez: guia a cualquier persona para dejar la app
// lista (correo -> conectar Google -> ajustes -> listo).
// Funciona igual en Android y en Windows.

import 'dart:io';

import 'package:flutter/material.dart';

import '../controlador.dart';
import '../services/servicio_fondo.dart';

class PantallaBienvenida extends StatefulWidget {
  const PantallaBienvenida({super.key, required this.ctrl});

  final Controlador ctrl;

  @override
  State<PantallaBienvenida> createState() => _PantallaBienvenidaState();
}

class _PantallaBienvenidaState extends State<PantallaBienvenida> {
  int _paso = 0;
  late final TextEditingController _correo;
  String? _errorCorreo;
  bool _conectando = false;
  bool _permisosListos = false;

  Controlador get ctrl => widget.ctrl;
  bool get _esWindows => Platform.isWindows;

  static final _formato = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void initState() {
    super.initState();
    // Si el instalador ya pregunto el correo, viene prellenado.
    _correo = TextEditingController(text: ctrl.correoEsperado ?? '');
    ctrl.addListener(_refrescar);
  }

  @override
  void dispose() {
    ctrl.removeListener(_refrescar);
    _correo.dispose();
    super.dispose();
  }

  void _refrescar() {
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------ acciones
  Future<void> _guardarCorreo() async {
    final texto = _correo.text.trim();
    if (!_formato.hasMatch(texto)) {
      setState(() => _errorCorreo = 'Escribe un correo válido, por ejemplo nombre@gmail.com');
      return;
    }
    setState(() => _errorCorreo = null);
    await ctrl.guardarCorreo(texto);
    setState(() => _paso = 2);
  }

  Future<void> _conectar() async {
    setState(() => _conectando = true);
    await ctrl.conectarGoogle();
    if (mounted) setState(() => _conectando = false);
  }

  Future<void> _activarPermisosAndroid() async {
    try {
      await iniciarServicioFondo(pedirPermisos: true);
    } catch (_) {}
    setState(() => _permisosListos = true);
  }

  Future<void> _terminar() async {
    await ctrl.terminarBienvenida();
    if (Platform.isAndroid && !_permisosListos) {
      try {
        await iniciarServicioFondo(pedirPermisos: true);
      } catch (_) {}
    }
  }

  // ------------------------------------------------------------ pantalla
  @override
  Widget build(BuildContext context) {
    final pasos = [
      _pasoBienvenida(),
      _pasoCorreo(),
      _pasoGoogle(),
      _pasoAjustes(),
      _pasoListo(),
    ];
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _indicador(pasos.length),
                  const SizedBox(height: 24),
                  Expanded(child: SingleChildScrollView(child: pasos[_paso])),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _indicador(int total) {
    return Row(
      children: List.generate(total, (i) {
        final activo = i <= _paso;
        return Expanded(
          child: Container(
            height: 6,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              color: activo
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        );
      }),
    );
  }

  Widget _titulo(IconData icono, String texto) => Column(
        children: [
          Icon(icono, size: 64, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 12),
          Text(texto,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 16),
        ],
      );

  Widget _botones({VoidCallback? atras, required String siguiente, VoidCallback? alSiguiente}) {
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Row(
        children: [
          if (atras != null) TextButton(onPressed: atras, child: const Text('Atrás')),
          const Spacer(),
          FilledButton(onPressed: alSiguiente, child: Text(siguiente)),
        ],
      ),
    );
  }

  Widget _punto(String numero, String texto) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(radius: 12, child: Text(numero, style: const TextStyle(fontSize: 12))),
            const SizedBox(width: 10),
            Expanded(child: Text(texto)),
          ],
        ),
      );

  // Paso 0
  Widget _pasoBienvenida() => Column(children: [
        _titulo(Icons.notifications_active, 'Bienvenido a Recordatorios'),
        const Text(
          'Esta app te avisa de tus pendientes en tu computadora y en tu celular.\n\n'
          'Tus recordatorios se guardan en TU propio Google Drive, así que '
          'los ves igual en todos tus equipos. Nadie más puede verlos.\n\n'
          'Te tomará 1 minuto dejarla lista.',
          textAlign: TextAlign.center,
        ),
        _botones(siguiente: 'Empezar', alSiguiente: () => setState(() => _paso = 1)),
      ]);

  // Paso 1
  Widget _pasoCorreo() => Column(children: [
        _titulo(Icons.alternate_email, '¿Cuál es tu correo de Google?'),
        const Text(
          'Usa el MISMO correo en la computadora y en el celular para que '
          'tus recordatorios se compartan entre ambos.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _correo,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          decoration: InputDecoration(
            labelText: 'Correo (Gmail o cuenta de Google)',
            border: const OutlineInputBorder(),
            errorText: _errorCorreo,
            prefixIcon: const Icon(Icons.email_outlined),
          ),
          onSubmitted: (_) => _guardarCorreo(),
        ),
        _botones(
            atras: () => setState(() => _paso = 0),
            siguiente: 'Siguiente',
            alSiguiente: _guardarCorreo),
      ]);

  // Paso 2
  Widget _pasoGoogle() {
    final conectado = ctrl.auth.conectado;
    final hijos = <Widget>[
      _titulo(Icons.cloud_sync, 'Conecta tu Google Drive'),
    ];
    if (!conectado) {
      hijos.addAll([
        Text('Al tocar "Conectar" pasará esto:',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (_esWindows) ...[
          _punto('1', 'Se abre tu navegador con la página de Google.'),
          _punto('2', 'Elige o escribe tu cuenta: ${ctrl.correoEsperado ?? ''}'),
        ] else ...[
          _punto('1', 'Aparece la lista de cuentas de tu celular.'),
          _punto('2', 'Elige: ${ctrl.correoEsperado ?? ''} (si no está, toca "Agregar cuenta").'),
        ],
        _punto('3', 'Si sale "Google no verificó esta app": toca "Avanzado" y luego "Ir a Recordatorios". Es normal en apps familiares.'),
        _punto('4', 'Toca "Continuar" o "Permitir". Marca las dos casillas (Drive y calendarios). La app solo ve los archivos que ella crea en tu Drive y su propio calendario "Recordatorios".'),
        if (_esWindows)
          _punto('5', 'Cuando el navegador diga que ya puedes cerrarlo, regresa a esta ventana.'),
        const SizedBox(height: 16),
        if (ctrl.error != null)
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
                padding: const EdgeInsets.all(12), child: Text(ctrl.error!)),
          ),
        const SizedBox(height: 8),
        _conectando
            ? const Center(
                child: Column(children: [
                CircularProgressIndicator(),
                SizedBox(height: 8),
                Text('Esperando a Google... termina los pasos y regresa aquí.'),
              ]))
            : FilledButton.icon(
                onPressed: _conectar,
                icon: const Icon(Icons.login),
                label: const Text('Conectar con Google'),
              ),
        _botones(
            atras: _conectando ? null : () => setState(() => _paso = 1),
            siguiente: 'Omitir por ahora',
            alSiguiente: _conectando ? null : () => setState(() => _paso = 3)),
      ]);
    } else {
      hijos.addAll([
        Card(
          color: Colors.green.withValues(alpha: 0.15),
          child: ListTile(
            leading: const Icon(Icons.check_circle, color: Colors.green),
            title: const Text('¡Conectado!'),
            subtitle: Text(ctrl.auth.correo ?? ''),
          ),
        ),
        if (ctrl.correoNoCoincide)
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                  'Ojo: entraste con ${ctrl.auth.correo}, pero escribiste '
                  '${ctrl.correoEsperado}. Si quieres usar la otra cuenta, toca '
                  '"Cambiar cuenta".'),
            ),
          ),
        Row(children: [
          if (ctrl.correoNoCoincide)
            TextButton(
              onPressed: () async {
                await ctrl.auth.cerrarSesion();
                setState(() {});
              },
              child: const Text('Cambiar cuenta'),
            ),
        ]),
        _botones(
            atras: () => setState(() => _paso = 1),
            siguiente: 'Siguiente',
            alSiguiente: () => setState(() => _paso = 3)),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: hijos);
  }

  // Paso 3
  Widget _pasoAjustes() {
    if (_esWindows) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _titulo(Icons.settings, 'Ajustes de Windows'),
        SwitchListTile(
          title: const Text('Iniciar con Windows'),
          subtitle: const Text(
              'Al iniciar sesión, Recordatorios sincroniza desde el icono junto al reloj.'),
          value: ctrl.autoarranque,
          onChanged: (v) => ctrl.cambiarAutoarranque(v),
        ),
        const ListTile(
          leading: Icon(Icons.notifications),
          title: Text('Avisos'),
          subtitle: Text(
              'A la hora de cada recordatorio te sale un aviso que se queda en pantalla hasta que lo cierres.'),
        ),
        _botones(
            atras: () => setState(() => _paso = 2),
            siguiente: 'Siguiente',
            alSiguiente: () => setState(() => _paso = 4)),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _titulo(Icons.settings, 'Permisos del celular'),
      const Text(
          'Para avisarte a tiempo y actualizar el widget cada 2 minutos, la app '
          'necesita 2 permisos. Al tocar el botón te los pedirá:'),
      const SizedBox(height: 8),
      _punto('1', 'Notificaciones: toca "Permitir".'),
      _punto('2', 'Batería: toca "Permitir" para que Android no la duerma.'),
      _punto('3',
          'En celulares Honor, Huawei o Xiaomi: Ajustes > Batería > Inicio de apps > Recordatorios > "Administrar manualmente" y activa todo.'),
      const SizedBox(height: 16),
      _permisosListos
          ? const ListTile(
              leading: Icon(Icons.check_circle, color: Colors.green),
              title: Text('Permisos solicitados'))
          : FilledButton.icon(
              onPressed: _activarPermisosAndroid,
              icon: const Icon(Icons.verified_user),
              label: const Text('Dar permisos'),
            ),
      _botones(
          atras: () => setState(() => _paso = 2),
          siguiente: 'Siguiente',
          alSiguiente: () => setState(() => _paso = 4)),
    ]);
  }

  // Paso 4
  Widget _pasoListo() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _titulo(Icons.celebration, '¡Todo listo!'),
        if (_esWindows) ...[
          _punto('1', 'Crea recordatorios con el botón "+".'),
          _punto('2', 'La ventanita flotante se puede mover arrastrándola por arriba.'),
          _punto('3', 'El ícono junto al reloj de Windows tiene el menú (abrir, flotante, salir).'),
        ] else ...[
          _punto('1', 'Crea recordatorios con el botón "+".'),
          _punto('2',
              'Widget: mantén presionado un espacio vacío de tu pantalla de inicio > Widgets > Recordatorios, y arrástralo.'),
        ],
        _punto(_esWindows ? '4' : '3',
            'Instala también la app en tu ${_esWindows ? 'celular' : 'computadora'} con el mismo correo y verás lo mismo en ambos.'),
        if (!ctrl.auth.conectado)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
                'Nota: no conectaste Google. Tus recordatorios se guardan solo en este equipo; '
                'puedes conectar después desde el menú.'),
          ),
        _botones(
            atras: () => setState(() => _paso = 3),
            siguiente: 'Empezar a usar',
            alSiguiente: _terminar),
      ]);
}
