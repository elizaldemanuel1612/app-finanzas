import '../../core/money.dart';
import '../modelos/objetivo.dart';

enum EstadoObjetivo {
  /// Ya se juntó todo.
  logrado,

  /// Tiene fecha y aún hay ciclos para llegar.
  enCamino,

  /// La fecha ya pasó y no se juntó.
  vencido,

  /// Sin fecha: no hay contra qué medir el ritmo.
  sinFecha,
}

/// Cómo va un [Objetivo] (spec-app-finanzas-v2.md §7.3.3).
final class ProgresoObjetivo {
  final Objetivo objetivo;

  /// Lo que ya hay para este objetivo (nunca más que su monto).
  final Dinero llevas;
  final Dinero falta;
  final EstadoObjetivo estado;

  const ProgresoObjetivo({
    required this.objetivo,
    required this.llevas,
    required this.falta,
    required this.estado,
  });

  /// De 0 a 1.
  double get avance => objetivo.monto.esPositivo ? llevas.centavos / objetivo.monto.centavos : 0;
}

/// El avance de cada objetivo activo, en el orden de [objetivos].
///
/// - [saldoPorCuenta]: saldo de cada cuenta de ahorro. Si varios objetivos
///   comparten cuenta, el saldo los va llenando en orden: el primero se
///   completa antes de que el segundo reciba algo. Un saldo negativo cuenta
///   como cero; una cuenta que no está, también.
///
/// Cuánto apartar y cuándo se llega lo dice el plan conjunto
/// (`calcularPlanDeAhorro`, `plan_de_ahorro.dart`).
List<ProgresoObjetivo> calcularProgresoObjetivos({
  required List<Objetivo> objetivos,
  required Map<String, Dinero> saldoPorCuenta,
  required DateTime hoy,
}) {
  final dia = DateTime(hoy.year, hoy.month, hoy.day);
  final disponible = {
    for (final e in saldoPorCuenta.entries) e.key: e.value.esPositivo ? e.value.centavos : 0,
  };
  final resultado = <ProgresoObjetivo>[];
  for (final o in objetivos) {
    if (!o.activo) continue;
    final hay = disponible[o.cuentaId] ?? 0;
    final llevas = hay < o.monto.centavos ? hay : o.monto.centavos;
    disponible[o.cuentaId] = hay - llevas;
    final falta = o.monto.centavos - llevas;

    if (falta <= 0) {
      resultado.add(ProgresoObjetivo(
        objetivo: o,
        llevas: Dinero(llevas),
        falta: const Dinero.cero(),
        estado: EstadoObjetivo.logrado,
      ));
      continue;
    }
    final fecha = o.fechaLimite;
    resultado.add(ProgresoObjetivo(
      objetivo: o,
      llevas: Dinero(llevas),
      falta: Dinero(falta),
      estado: fecha == null
          ? EstadoObjetivo.sinFecha
          : DateTime(fecha.year, fecha.month, fecha.day).isBefore(dia)
              ? EstadoObjetivo.vencido
              : EstadoObjetivo.enCamino,
    ));
  }
  return resultado;
}

/// Los objetivos activos separados en los que faltan y los logrados
/// (spec-app-finanzas-v2.md §7.3.3, 2026-11-17).
///
/// Los que faltan van en el orden del plan de ahorro (2026-12-10): los que
/// ya pasaron su fecha, los demás con fecha (la más cercana primero) y al
/// final los que no tienen fecha. Los logrados conservan el orden en que
/// llegan.
({List<ProgresoObjetivo> porCumplir, List<ProgresoObjetivo> logrados}) agruparObjetivos(
  List<ProgresoObjetivo> progreso,
) {
  int prioridad(ProgresoObjetivo p) => switch (p.estado) {
        EstadoObjetivo.vencido => 0,
        EstadoObjetivo.enCamino => 1,
        EstadoObjetivo.sinFecha || EstadoObjetivo.logrado => 2,
      };
  final porCumplir = [for (final p in progreso) if (p.estado != EstadoObjetivo.logrado) p];
  final orden = {for (final (i, p) in porCumplir.indexed) p: i};
  porCumplir.sort((a, b) {
    final porEstado = prioridad(a).compareTo(prioridad(b));
    if (porEstado != 0) return porEstado;
    final fa = a.objetivo.fechaLimite;
    final fb = b.objetivo.fechaLimite;
    if (fa != null && fb != null && fa != fb) return fa.compareTo(fb);
    return orden[a]!.compareTo(orden[b]!);
  });
  return (
    porCumplir: porCumplir,
    logrados: [for (final p in progreso) if (p.estado == EstadoObjetivo.logrado) p],
  );
}
