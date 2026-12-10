import '../../core/ciclo.dart';
import '../../core/money.dart';
import 'progreso_objetivos.dart';

/// Más allá de esto el plan deja de simular: "tardarías más de 20 años".
const topeDeCiclosDelPlan = 240;

/// Lo que recibe un objetivo en un ciclo del plan.
typedef AporteDelPlan = ({String objetivoId, Dinero monto});

/// Un ciclo del plan de ahorro (spec-app-finanzas-v2.md §7.3.3, 2026-12-10).
final class CicloDelPlan {
  final Ciclo ciclo;

  /// Lo que se aparta en él: la bolsa completa o, en el que corre, la parte
  /// de los días que le quedan contando hoy (a pesos enteros, hacia abajo).
  final Dinero bolsa;

  /// A qué objetivo va cada parte, en el orden del plan; solo los que
  /// reciben algo.
  final List<AporteDelPlan> aportes;

  const CicloDelPlan({required this.ciclo, required this.bolsa, required this.aportes});

  /// Lo que de la bolsa ya no necesita ningún objetivo.
  Dinero get sobra => bolsa - Dinero.suma(aportes.map((a) => a.monto));

  Dinero aporteA(String objetivoId) =>
      Dinero.suma([for (final a in aportes) if (a.objetivoId == objetivoId) a.monto]);
}

/// Lo que el plan dice de un objetivo.
final class PlanDeObjetivo {
  final Dinero esteCiclo;
  final Dinero siguienteCiclo;

  /// El día en que el plan lo completa; `null` si no llega dentro de
  /// [topeDeCiclosDelPlan] ciclos.
  final DateTime? llegada;

  /// Con fecha: si [llegada] es en ella o antes. `null` sin fecha.
  final bool? aTiempo;

  const PlanDeObjetivo({
    required this.esteCiclo,
    required this.siguienteCiclo,
    required this.llegada,
    required this.aTiempo,
  });
}

/// Un solo plan para todos los objetivos que faltan (spec-app-finanzas-v2.md
/// §7.3.3, 2026-12-10): lo que se aparta por ciclo es una sola bolsa.
final class PlanDeAhorro {
  final Dinero apartadoPorCiclo;

  /// Los objetivos que faltan, en el orden en que reciben dinero.
  final List<ProgresoObjetivo> orden;

  /// Desde el que corre hasta el que completa el último (o el tope).
  final List<CicloDelPlan> ciclos;
  final Map<String, PlanDeObjetivo> porObjetivo;

  /// La bolsa mínima por ciclo, redondeada hacia arriba a $100, con la que
  /// todos los que tienen fecha por venir llegan a tiempo; `null` si ya
  /// llegan con [apartadoPorCiclo].
  final Dinero? necesarioPorCiclo;

  const PlanDeAhorro({
    required this.apartadoPorCiclo,
    required this.orden,
    required this.ciclos,
    required this.porObjetivo,
    required this.necesarioPorCiclo,
  });

  CicloDelPlan get esteCiclo => ciclos.first;
  CicloDelPlan? get siguienteCiclo => ciclos.length > 1 ? ciclos[1] : null;

  /// Todos los que tienen fecha llegan a ella.
  bool get todosATiempo => porObjetivo.values.every((p) => p.aTiempo != false);

  /// El primero que no llega a su fecha, en el orden del plan.
  ProgresoObjetivo? get primeroQueSeAtrasa =>
      orden.where((p) => porObjetivo[p.objetivo.id]?.aTiempo == false).firstOrNull;
}

DateTime _dia(DateTime f) => DateTime.utc(f.year, f.month, f.day);

int _haciaArriba(int numerador, int divisor) => (numerador + divisor - 1) ~/ divisor;

/// Los que faltan, en el orden del plan: la fecha más cercana primero (las
/// que ya pasaron, antes que todas) y al final los que no tienen fecha, en
/// el orden en que llegan.
List<ProgresoObjetivo> ordenDelPlan(Iterable<ProgresoObjetivo> progreso) {
  final pendientes = [for (final p in progreso) if (p.falta.esPositivo) p];
  final posicion = {for (final (i, p) in pendientes.indexed) p: i};
  return pendientes
    ..sort((a, b) {
      final fa = a.objetivo.fechaLimite;
      final fb = b.objetivo.fechaLimite;
      if (fa != null && fb != null && _dia(fa) != _dia(fb)) return _dia(fa).compareTo(_dia(fb));
      if (fa != null && fb == null) return -1;
      if (fa == null && fb != null) return 1;
      return posicion[a]!.compareTo(posicion[b]!);
    });
}

typedef _Simulacion = ({List<CicloDelPlan> ciclos, Map<String, DateTime> llegadas});

/// Cada ciclo la bolsa llena al primero que falta hasta completarlo y lo
/// que sobra pasa al siguiente. Dentro de un ciclo el dinero entra parejo
/// por día: el día en que se completa uno es la parte de la bolsa que ya
/// se usó, en días.
_Simulacion _simular(List<ProgresoObjetivo> orden, int apartado, DateTime hoy, CalculadoraCiclo calculadora) {
  final dia = _dia(hoy);
  final falta = [for (final p in orden) p.falta.centavos];
  final llegadas = <String, DateTime>{};
  final ciclos = <CicloDelPlan>[];
  var ciclo = calculadora.calcularPara(hoy);
  var i = 0;
  for (var n = 0; n < topeDeCiclosDelPlan && i < orden.length; n++) {
    final inicio = n == 0 ? dia : _dia(ciclo.fechaInicio);
    final dias = _dia(ciclo.fechaFin).difference(inicio).inDays + 1;
    final bolsa = n == 0 ? apartado * dias ~/ ciclo.diasDelCiclo ~/ 100 * 100 : apartado;
    final aportes = <AporteDelPlan>[];
    var usado = 0;
    while (i < orden.length && usado < bolsa) {
      final resta = bolsa - usado;
      final toma = falta[i] < resta ? falta[i] : resta;
      usado += toma;
      falta[i] -= toma;
      aportes.add((objetivoId: orden[i].objetivo.id, monto: Dinero(toma)));
      if (falta[i] == 0) {
        final d = inicio.add(Duration(days: _haciaArriba(usado * dias, bolsa) - 1));
        llegadas[orden[i].objetivo.id] = DateTime(d.year, d.month, d.day);
        i++;
      }
    }
    ciclos.add(CicloDelPlan(ciclo: ciclo, bolsa: Dinero(bolsa), aportes: aportes));
    ciclo = calculadora.calcularPara(ciclo.fechaFin.add(const Duration(days: 1)));
  }
  return (ciclos: ciclos, llegadas: llegadas);
}

bool _aTiempo(ProgresoObjetivo p, Map<String, DateTime> llegadas) {
  final llegada = llegadas[p.objetivo.id];
  return llegada != null && !_dia(llegada).isAfter(_dia(p.objetivo.fechaLimite!));
}

/// El plan de ahorro de los objetivos que faltan en [progreso], con
/// [apartadoPorCiclo] (la meta de apartado de siempre, sin extras). `null`
/// si no falta ninguno o no se aparta nada.
PlanDeAhorro? calcularPlanDeAhorro({
  required List<ProgresoObjetivo> progreso,
  required Dinero? apartadoPorCiclo,
  required DateTime hoy,
  required CalculadoraCiclo calculadora,
}) {
  final apartado = apartadoPorCiclo?.centavos ?? 0;
  final orden = ordenDelPlan(progreso);
  if (apartado <= 0 || orden.isEmpty) return null;
  final sim = _simular(orden, apartado, hoy, calculadora);

  // Los que aún pueden llegar a su fecha; los que ya la pasaron no cuentan
  // para "cuánto haría falta".
  final porVenir = [
    for (final p in orden)
      if (p.objetivo.fechaLimite != null && !_dia(p.objetivo.fechaLimite!).isBefore(_dia(hoy))) p,
  ];
  bool alcanza(int a) {
    final llegadas = _simular(orden, a, hoy, calculadora).llegadas;
    return porVenir.every((p) => _aTiempo(p, llegadas));
  }

  Dinero? necesario;
  if (!porVenir.every((p) => _aTiempo(p, sim.llegadas))) {
    // Con más bolsa nadie llega más tarde: búsqueda binaria entre lo que no
    // alcanza y lo que sí. Con la bolsa del ciclo que corre bastando para
    // todo, siempre alcanza, así que el doblar termina.
    var bajo = apartado;
    var alto = apartado * 2;
    while (!alcanza(alto)) {
      bajo = alto;
      alto *= 2;
    }
    while (alto - bajo > 1) {
      final medio = bajo + (alto - bajo) ~/ 2;
      if (alcanza(medio)) {
        alto = medio;
      } else {
        bajo = medio;
      }
    }
    necesario = Dinero(_haciaArriba(alto, 10000) * 10000);
  }

  final este = sim.ciclos.first;
  final siguiente = sim.ciclos.length > 1 ? sim.ciclos[1] : null;
  return PlanDeAhorro(
    apartadoPorCiclo: Dinero(apartado),
    orden: orden,
    ciclos: sim.ciclos,
    porObjetivo: {
      for (final p in orden)
        p.objetivo.id: PlanDeObjetivo(
          esteCiclo: este.aporteA(p.objetivo.id),
          siguienteCiclo: siguiente?.aporteA(p.objetivo.id) ?? const Dinero.cero(),
          llegada: sim.llegadas[p.objetivo.id],
          aTiempo: p.objetivo.fechaLimite == null ? null : _aTiempo(p, sim.llegadas),
        ),
    },
    necesarioPorCiclo: necesario,
  );
}
