import '../../core/ciclo.dart';
import '../../core/money.dart';
import '../modelos/categoria.dart';
import '../modelos/estado_movimiento.dart';
import '../modelos/movimiento.dart';
import '../presupuesto/estado_fija.dart';
import 'gastos_recurrentes.dart';

// "Lo que se repite" en Análisis → Detalle (spec-app-finanzas-v2.md §5.7,
// 2026-12-01): primero los fijos del plan —el usuario ya los declaró, así
// que no dependen de cómo se registró cada pago— y después lo que se
// detecta en el historial y no es una categoría fija (una suscripción que
// se cuela en otra categoría). Solo informa.

/// Un pago que se repite, sea un fijo del plan o uno detectado.
final class PagoQueSeRepite {
  final String nombre;
  final String categoriaId;

  /// "Cada mes", "Cada quincena"…
  final String frecuencia;
  final Dinero monto;
  final Dinero alAnio;

  /// Cuándo toca el próximo pago. Si ya pasó y no se ha registrado, es el
  /// que [vencido] marca.
  final DateTime proximo;
  final bool vencido;

  /// Solo un fijo pagado en partes en el ciclo: lo que le falta.
  final Dinero? falta;

  const PagoQueSeRepite({
    required this.nombre,
    required this.categoriaId,
    required this.frecuencia,
    required this.monto,
    required this.alAnio,
    required this.proximo,
    required this.vencido,
    this.falta,
  });
}

final class LoQueSeRepite {
  /// Las categorías fijas activas, de la más cara a la más barata.
  final List<PagoQueSeRepite> fijos;

  /// Lo detectado en el historial que no es una categoría fija.
  final List<PagoQueSeRepite> otros;

  const LoQueSeRepite({required this.fijos, required this.otros});

  bool get estaVacio => fijos.isEmpty && otros.isEmpty;

  /// Cuánto suman al año los dos grupos. Nada cuenta dos veces: lo
  /// detectado en una categoría fija no entra en [otros].
  Dinero get alAnio => Dinero.suma([for (final p in [...fijos, ...otros]) p.alAnio]);
}

DateTime _dia(DateTime f) => DateTime(f.year, f.month, f.day);

/// El día de cobro de [fija] dentro de [ciclo] (el mismo cálculo que el
/// renglón Fijos de Inicio).
DateTime fechaDeCobroEnCiclo(CategoriaFija fija, Ciclo ciclo) {
  final inicio = ciclo.fechaInicio;
  return DateTime(inicio.year, inicio.month, inicio.day + (fija.diaDelCiclo - 1).clamp(0, ciclo.diasDelCiclo - 1));
}

LoQueSeRepite calcularLoQueSeRepite({
  required List<Categoria> categorias,
  required List<Movimiento> movimientos,
  required CalculadoraCiclo calculadora,
  required DateTime hoy,
}) {
  final dia = _dia(hoy);
  final ciclo = calculadora.calcularPara(dia);
  final siguiente = calculadora.calcularPara(ciclo.fechaFin.add(const Duration(days: 1)));

  final fijos = <PagoQueSeRepite>[];
  for (final c in categorias) {
    if (c is! CategoriaFija || !c.activa) continue;
    final estado = EstadoFija(
      monto: c.montoFijoCentavos,
      pagado: Dinero.suma([
        for (final m in movimientos)
          if (m.categoriaId == c.id && m.cicloId == ciclo.id && m.estado == EstadoMovimiento.activo) m.monto,
      ]),
    );
    // Ya cubierto en este ciclo: el próximo es el del siguiente.
    final proximo = fechaDeCobroEnCiclo(c, estado.completo ? siguiente : ciclo);
    fijos.add(PagoQueSeRepite(
      nombre: c.nombre,
      categoriaId: c.id,
      frecuencia: FrecuenciaRecurrente.mensual.etiqueta,
      monto: c.montoFijoCentavos,
      alAnio: Dinero(c.montoFijoCentavos.centavos * 12),
      proximo: proximo,
      vencido: proximo.isBefore(dia),
      falta: estado.pago == PagoFija.enParte ? estado.falta : null,
    ));
  }
  fijos.sort((a, b) => b.monto.compareTo(a.monto));

  final idsFijas = {for (final c in categorias) if (c is CategoriaFija) c.id};
  final otros = [
    for (final g in detectarRecurrentes(movimientos, hoy: dia))
      if (!idsFijas.contains(g.categoriaId))
        PagoQueSeRepite(
          nombre: g.nombre,
          categoriaId: g.categoriaId,
          frecuencia: g.frecuencia.etiqueta,
          monto: g.monto,
          alAnio: g.alAnio,
          proximo: g.proximo,
          vencido: g.proximo.isBefore(dia),
        ),
  ];
  return LoQueSeRepite(fijos: fijos, otros: otros);
}
