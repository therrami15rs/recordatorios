// Pantalla para crear o editar un recordatorio.

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../controlador.dart';
import '../models/recordatorio.dart';

class PantallaEditar extends StatefulWidget {
  const PantallaEditar({super.key, required this.ctrl, this.original});

  final Controlador ctrl;
  final Recordatorio? original; // null = nuevo

  @override
  State<PantallaEditar> createState() => _PantallaEditarState();
}

class _PantallaEditarState extends State<PantallaEditar> {
  final _formulario = GlobalKey<FormState>();
  late final TextEditingController _titulo;
  late final TextEditingController _nota;
  late DateTime _fecha;
  late Repeticion _repeticion;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    final o = widget.original;
    _titulo = TextEditingController(text: o?.titulo ?? '');
    _nota = TextEditingController(text: o?.nota ?? '');
    // Por defecto: dentro de una hora, en punto.
    final enUnaHora = DateTime.now().add(const Duration(hours: 1));
    _fecha = o?.fecha ??
        DateTime(enUnaHora.year, enUnaHora.month, enUnaHora.day, enUnaHora.hour);
    _repeticion = o?.repeticion ?? Repeticion.ninguna;
  }

  @override
  void dispose() {
    _titulo.dispose();
    _nota.dispose();
    super.dispose();
  }

  Future<void> _elegirFecha() async {
    final hoy = DateTime.now();
    final minimo = hoy.subtract(const Duration(days: 365));
    final maximo = hoy.add(const Duration(days: 365 * 5));
    final dia = await showDatePicker(
      context: context,
      initialDate: _fecha,
      // Ajuste por si el recordatorio es muy viejo (evita que truene).
      firstDate: _fecha.isBefore(minimo) ? _fecha : minimo,
      lastDate: _fecha.isAfter(maximo) ? _fecha : maximo,
    );
    if (dia == null || !mounted) return;
    final hora = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_fecha),
    );
    if (hora == null || !mounted) return;
    setState(() {
      _fecha = DateTime(dia.year, dia.month, dia.day, hora.hour, hora.minute);
    });
  }

  Future<void> _guardar() async {
    if (!_formulario.currentState!.validate()) return;
    setState(() => _guardando = true);
    try {
      await widget.ctrl.guardar(
        id: widget.original?.id,
        titulo: _titulo.text.trim(),
        nota: _nota.text.trim(),
        fecha: _fecha,
        repeticion: _repeticion,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final formato = DateFormat("EEEE d 'de' MMMM yyyy, HH:mm", 'es_MX');
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.original == null ? 'Nuevo recordatorio' : 'Editar'),
      ),
      body: Form(
        key: _formulario,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _titulo,
              autofocus: widget.original == null,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: 'Que te recuerdo?',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Escribe un titulo' : null,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _nota,
              maxLines: 3,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'Nota (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: const Text('Fecha y hora'),
              subtitle: Text(formato.format(_fecha)),
              trailing: const Icon(Icons.edit_calendar),
              onTap: _elegirFecha,
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<Repeticion>(
              value: _repeticion,
              decoration: const InputDecoration(
                labelText: 'Repetir',
                border: OutlineInputBorder(),
              ),
              items: Repeticion.values
                  .map((r) => DropdownMenuItem(value: r, child: Text(r.texto)))
                  .toList(),
              onChanged: (r) => setState(() => _repeticion = r ?? _repeticion),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _guardando ? null : _guardar,
              icon: const Icon(Icons.save),
              label: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
  }
}
