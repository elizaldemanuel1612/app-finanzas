import '../../core/money.dart';
import '../../core/result.dart';
import '../modelos/categoria.dart';
import 'ajuste_presupuesto_ciclo.dart';

// Mover presupuesto entre dos categorías cuando el usuario quiera
// (addendum-v3-ajuste-y-ux.md §2.5, 2026-12-10).
//
// El rebalanceo de §2.5 solo aparece cuando una categoría ya se pasó, y
// solo ofrece las 3 con más holgura proyectada. Esto es la salida libre:
// "lo de Tenis no lo usé, pásalo a Salidas" aunque Salidas no se haya
// pasado y el pronóstico crea que a Tenis no le sobra. Es el mismo ajuste
// temporal de solo este ciclo; el presupuesto base no cambia.

/// Una categoría variable del ciclo con su presupuesto efectivo (con los
/// ajustes del ciclo ya aplicados) y lo que lleva gastado.
typedef CategoriaParaMover = ({CategoriaVariable categoria, Dinero gastado});

/// Lo que se puede sacar de [c]: su presupuesto del ciclo menos lo gastado,
/// nunca menos de cero.
Dinero disponibleParaMover(CategoriaParaMover c) {
  final queda = c.categoria.presupuestoMensualCentavos - c.gastado;
  return queda.esPositivo ? queda : const Dinero.cero();
}

/// Los dos ajustes de mover [monto] de [origen] a [destino] en [cicloId]:
/// uno que le quita a [origen] y otro que le suma a [destino].
Resultado<List<AjustePresupuestoCiclo>> ajustesParaMover({
  required CategoriaParaMover origen,
  required CategoriaVariable destino,
  required Dinero monto,
  required String cicloId,
  required DateTime cuando,
  required String dispositivo,
}) {
  if (origen.categoria.id == destino.id) {
    return const Falla('Elige dos categorías distintas.');
  }
  if (!monto.esPositivo) return const Falla('Escribe cuánto quieres mover.');
  final disponible = disponibleParaMover(origen);
  if (monto > disponible) {
    return Falla(
      disponible.esPositivo
          ? 'A ${origen.categoria.nombre} solo le quedan ${disponible.formateado()} sin gastar.'
          : 'A ${origen.categoria.nombre} ya no le queda presupuesto sin gastar.',
    );
  }
  return Exito([
    AjustePresupuestoCiclo(
      cicloId: cicloId,
      categoriaId: origen.categoria.id,
      deltaCentavos: -monto,
      cuando: cuando,
      dispositivo: dispositivo,
    ),
    AjustePresupuestoCiclo(
      cicloId: cicloId,
      categoriaId: destino.id,
      deltaCentavos: monto,
      cuando: cuando,
      dispositivo: dispositivo,
    ),
  ]);
}
