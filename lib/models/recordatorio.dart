// Modelo de un recordatorio y funciones para combinar listas.

enum Repeticion { ninguna, diaria, semanal }

extension RepeticionTexto on Repeticion {
  String get texto => switch (this) {
        Repeticion.ninguna => 'Una vez',
        Repeticion.diaria => 'Cada dia',
        Repeticion.semanal => 'Cada semana',
      };
}

class Recordatorio {
  final String id; // Identificador unico (uuid)
  final String titulo;
  final String nota;
  final DateTime fecha; // Primera (o unica) fecha y hora del aviso
  final Repeticion repeticion;
  final bool completado;
  final bool borrado; // "Lapida": marca de borrado para que se sincronice
  final DateTime actualizado; // Ultima modificacion (gana la mas reciente)

  const Recordatorio({
    required this.id,
    required this.titulo,
    this.nota = '',
    required this.fecha,
    this.repeticion = Repeticion.ninguna,
    this.completado = false,
    this.borrado = false,
    required this.actualizado,
  });

  Recordatorio copiarCon({
    String? titulo,
    String? nota,
    DateTime? fecha,
    Repeticion? repeticion,
    bool? completado,
    bool? borrado,
  }) {
    return Recordatorio(
      id: id,
      titulo: titulo ?? this.titulo,
      nota: nota ?? this.nota,
      fecha: fecha ?? this.fecha,
      repeticion: repeticion ?? this.repeticion,
      completado: completado ?? this.completado,
      borrado: borrado ?? this.borrado,
      actualizado: DateTime.now().toUtc(),
    );
  }

  /// Esta activo = debe avisar.
  bool get activo => !borrado && !completado;

  /// Proxima vez que toca avisar, igual o despues de [desde].
  /// Devuelve null si ya paso y no se repite.
  DateTime? proximaFecha(DateTime desde) {
    if (!fecha.isBefore(desde)) return fecha;
    if (repeticion == Repeticion.ninguna) return null;

    final paso = repeticion == Repeticion.diaria ? 1 : 7;
    // Saltamos casi todos los dias de golpe y luego ajustamos.
    final diasPasados = desde.difference(fecha).inDays;
    var n = (diasPasados ~/ paso) * paso;
    var candidato = _sumarDias(n);
    while (candidato.isBefore(desde)) {
      n += paso;
      candidato = _sumarDias(n);
    }
    return candidato;
  }

  // Usamos el constructor de DateTime para respetar la hora local.
  DateTime _sumarDias(int dias) => DateTime(
      fecha.year, fecha.month, fecha.day + dias, fecha.hour, fecha.minute);

  /// Numero entero estable para identificar la notificacion (hash FNV-1a).
  int get idNotificacion {
    var h = 0x811c9dc5;
    for (final c in id.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0x7fffffff;
    }
    return h;
  }

  Map<String, dynamic> aJson() => {
        'id': id,
        'titulo': titulo,
        'nota': nota,
        'fecha': fecha.toIso8601String(), // hora local del usuario
        'repeticion': repeticion.name,
        'completado': completado,
        'borrado': borrado,
        'actualizado': actualizado.toUtc().toIso8601String(),
      };

  static Recordatorio? desdeJson(Map<String, dynamic> j) {
    // Si un registro viene danado lo ignoramos en lugar de tronar la app.
    try {
      return Recordatorio(
        id: j['id'] as String,
        titulo: (j['titulo'] ?? '') as String,
        nota: (j['nota'] ?? '') as String,
        fecha: DateTime.parse(j['fecha'] as String),
        repeticion: Repeticion.values.firstWhere(
          (r) => r.name == j['repeticion'],
          orElse: () => Repeticion.ninguna,
        ),
        completado: j['completado'] == true,
        borrado: j['borrado'] == true,
        actualizado: DateTime.parse(j['actualizado'] as String).toUtc(),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Convierte el JSON guardado (local o en Drive) en lista.
List<Recordatorio> listaDesdeJson(Map<String, dynamic> datos) {
  final crudos = (datos['recordatorios'] as List?) ?? const [];
  return crudos
      .whereType<Map<String, dynamic>>()
      .map(Recordatorio.desdeJson)
      .whereType<Recordatorio>()
      .toList();
}

Map<String, dynamic> listaAJson(List<Recordatorio> lista) => {
      'version': 1,
      'recordatorios': lista.map((r) => r.aJson()).toList(),
    };

/// Junta dos listas: por cada id se queda la version modificada mas reciente.
/// Las marcas de borrado de mas de 60 dias se eliminan para no crecer siempre.
List<Recordatorio> combinar(List<Recordatorio> a, List<Recordatorio> b) {
  final porId = <String, Recordatorio>{};
  for (final r in [...a, ...b]) {
    final actual = porId[r.id];
    if (actual == null || r.actualizado.isAfter(actual.actualizado)) {
      porId[r.id] = r;
    }
  }
  final limite = DateTime.now().toUtc().subtract(const Duration(days: 60));
  return porId.values
      .where((r) => !(r.borrado && r.actualizado.isBefore(limite)))
      .toList();
}
