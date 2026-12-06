import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:recordatorios/controlador.dart';
import 'package:recordatorios/models/recordatorio.dart';
import 'package:recordatorios/pantallas/boton_eliminar.dart';

class ControladorDePrueba extends Controlador {
  bool borrado = false;

  @override
  Future<void> borrar(Recordatorio r) async {
    borrado = true;
    notifyListeners();
  }

  @override
  Future<void> restaurar(Recordatorio r) async {
    borrado = false;
    notifyListeners();
  }
}

void main() {
  testWidgets('Eliminar quita la fila y Deshacer la restaura', (tester) async {
    final ctrl = ControladorDePrueba();
    final r = Recordatorio(
      id: 'prueba',
      titulo: 'Pagar internet',
      nota: '',
      fecha: DateTime(2030),
      repeticion: Repeticion.ninguna,
      actualizado: DateTime(2030),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListenableBuilder(
          listenable: ctrl,
          builder: (_, _) => ctrl.borrado
              ? const SizedBox.shrink()
              : ListTile(
                  title: Text(r.titulo),
                  trailing: BotonEliminarRecordatorio(ctrl: ctrl, recordatorio: r),
                ),
        ),
      ),
    ));

    await tester.tap(find.byTooltip('Eliminar recordatorio'));
    await tester.pumpAndSettle();
    expect(find.text('Pagar internet'), findsNothing);
    expect(find.text('Eliminado: Pagar internet'), findsOneWidget);

    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(find.text('Pagar internet'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    ctrl.dispose();
  });
}