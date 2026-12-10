import 'package:app_finanzas/core/ciclo.dart';
import 'package:app_finanzas/core/money.dart';
import 'package:app_finanzas/domain/modelos/objetivo.dart';
import 'package:app_finanzas/domain/objetivos/plan_de_ahorro.dart';
import 'package:app_finanzas/domain/objetivos/progreso_objetivos.dart';
import 'package:test/test.dart';

// Un solo plan para todos los objetivos (spec-app-finanzas-v2.md §7.3.3,
// 2026-12-10): lo que se aparta por ciclo es una sola bolsa que llena
// primero al de la fecha más cercana.

Objetivo _obj(String id, int pesos, {DateTime? fecha, String? cuenta}) => Objetivo(
      id: id,
      nombre: id,
      emoji: '🎯',
      monto: Dinero.pesos(pesos),
      cuentaId: cuenta ?? id,
      creado: DateTime(2026, 11, 1),
      fechaLimite: fecha,
    );

PlanDeAhorro? _plan(
  List<Objetivo> objetivos, {
  Map<String, int> saldos = const {},
  int? apartado = 35000,
  DateTime? hoy,
  int corte = 12,
}) {
  final dia = hoy ?? DateTime(2026, 12, 10, 18);
  return calcularPlanDeAhorro(
    progreso: calcularProgresoObjetivos(
      objetivos: objetivos,
      saldoPorCuenta: {for (final e in saldos.entries) e.key: Dinero.pesos(e.value)},
      hoy: dia,
    ),
    apartadoPorCiclo: apartado == null ? null : Dinero.pesos(apartado),
    hoy: dia,
    calculadora: CalculadoraCiclo(corte),
  );
}

void main() {
  test(r'el caso que lo motivó: tres objetivos que juntos no caben en $35,000', () {
    // Corte el 12, hoy 10 dic: a este ciclo le quedan 2 de sus 30 días.
    final plan = _plan(
      [
        _obj('negocio', 150000, fecha: DateTime(2027, 2, 15)),
        _obj('ojos', 40000, fecha: DateTime(2027, 1, 15)),
        _obj('depa', 684480, fecha: DateTime(2027, 1, 18)),
      ],
      saldos: {'depa': 645000},
    )!;
    expect([for (final p in plan.orden) p.objetivo.id], ['ojos', 'depa', 'negocio']);
    expect(plan.esteCiclo.bolsa, const Dinero.pesos(2333), reason: r'$35,000 × 2 / 30, a pesos');
    expect(plan.esteCiclo.aportes, [(objetivoId: 'ojos', monto: const Dinero.pesos(2333))]);
    expect(plan.siguienteCiclo!.aportes, [(objetivoId: 'ojos', monto: const Dinero.pesos(35000))]);
    expect(plan.ciclos[2].aportes, [
      (objetivoId: 'ojos', monto: const Dinero.pesos(2667)),
      (objetivoId: 'depa', monto: const Dinero.pesos(32333)),
    ]);
    expect(plan.ciclos[3].aportes.map((a) => a.objetivoId), ['depa', 'negocio']);
    expect(plan.ciclos.last.sobra.esPositivo, isTrue);

    final ojos = plan.porObjetivo['ojos']!;
    expect(ojos.esteCiclo, const Dinero.pesos(2333));
    expect(ojos.siguienteCiclo, const Dinero.pesos(35000));
    expect(ojos.llegada, DateTime(2027, 1, 14));
    expect(ojos.aTiempo, isTrue);

    final depa = plan.porObjetivo['depa']!;
    expect(depa.esteCiclo, const Dinero.cero());
    expect(depa.siguienteCiclo, const Dinero.cero());
    expect(depa.llegada, DateTime(2027, 2, 17));
    expect(depa.aTiempo, isFalse);

    expect(plan.porObjetivo['negocio']!.llegada!.month, 6);
    expect(plan.todosATiempo, isFalse);
    expect(plan.primeroQueSeAtrasa!.objetivo.id, 'depa');

    // Con lo necesario sí llegan todos; con $100 menos, no.
    final necesario = plan.necesarioPorCiclo!;
    expect(necesario.centavos % 10000, 0);
    final conLoNecesario = _plan(
      [
        _obj('negocio', 150000, fecha: DateTime(2027, 2, 15)),
        _obj('ojos', 40000, fecha: DateTime(2027, 1, 15)),
        _obj('depa', 684480, fecha: DateTime(2027, 1, 18)),
      ],
      saldos: {'depa': 645000},
      apartado: necesario.centavos ~/ 100,
    )!;
    expect(conLoNecesario.todosATiempo, isTrue);
    expect(conLoNecesario.necesarioPorCiclo, isNull);
    expect(
      _plan(
        [
          _obj('negocio', 150000, fecha: DateTime(2027, 2, 15)),
          _obj('ojos', 40000, fecha: DateTime(2027, 1, 15)),
          _obj('depa', 684480, fecha: DateTime(2027, 1, 18)),
        ],
        saldos: {'depa': 645000},
        apartado: necesario.centavos ~/ 100 - 100,
      )!.todosATiempo,
      isFalse,
    );
  });

  test('si alcanza, todos a tiempo y lo que sobra no va a ningún lado', () {
    final plan = _plan(
      [_obj('viaje', 10000, fecha: DateTime(2027, 3, 1)), _obj('fondo', 5000)],
      hoy: DateTime(2026, 12, 12),
    )!;
    expect(plan.esteCiclo.bolsa, const Dinero.pesos(35000), reason: 'el día del corte el ciclo está entero');
    expect(plan.esteCiclo.aportes, [
      (objetivoId: 'viaje', monto: const Dinero.pesos(10000)),
      (objetivoId: 'fondo', monto: const Dinero.pesos(5000)),
    ]);
    expect(plan.esteCiclo.sobra, const Dinero.pesos(20000));
    expect(plan.ciclos, hasLength(1));
    expect(plan.siguienteCiclo, isNull);
    expect(plan.porObjetivo['viaje']!.siguienteCiclo, const Dinero.cero());
    // 10,000 de 35,000 en 31 días: ⌈31 × 10/35⌉ = 9 días → 20 dic.
    expect(plan.porObjetivo['viaje']!.llegada, DateTime(2026, 12, 20));
    // 15,000 de 35,000: ⌈31 × 15/35⌉ = 14 días → 25 dic.
    expect(plan.porObjetivo['fondo']!.llegada, DateTime(2026, 12, 25));
    expect(plan.porObjetivo['fondo']!.aTiempo, isNull, reason: 'sin fecha');
    expect(plan.todosATiempo, isTrue);
    expect(plan.primeroQueSeAtrasa, isNull);
    expect(plan.necesarioPorCiclo, isNull);
  });

  test('orden: vencidos, fecha más cercana, y al final sin fecha en su orden', () {
    final plan = _plan([
      _obj('sin-1', 100),
      _obj('lejos', 100, fecha: DateTime(2027, 6, 1)),
      _obj('sin-2', 100),
      _obj('vencido', 100, fecha: DateTime(2026, 11, 1)),
      _obj('cerca', 100, fecha: DateTime(2027, 1, 1)),
      _obj('cerca-mismo-dia', 100, fecha: DateTime(2027, 1, 1, 20)),
      _obj('listo', 100),
    ], saldos: {'listo': 100})!;
    expect([for (final p in plan.orden) p.objetivo.id],
        ['vencido', 'cerca', 'cerca-mismo-dia', 'lejos', 'sin-1', 'sin-2']);
    expect(plan.porObjetivo.containsKey('listo'), isFalse);
    expect(plan.porObjetivo['vencido']!.aTiempo, isFalse, reason: 'la fecha ya pasó');
  });

  test('un vencido no cuenta para lo necesario: si los demás llegan, no se pide más', () {
    final plan = _plan([
      _obj('vencido', 1000, fecha: DateTime(2026, 11, 1)),
      _obj('viaje', 1000, fecha: DateTime(2027, 3, 1)),
    ])!;
    expect(plan.todosATiempo, isFalse);
    expect(plan.porObjetivo['viaje']!.aTiempo, isTrue);
    expect(plan.necesarioPorCiclo, isNull);
  });

  test('una fecha de hoy pide toda la bolsa en el día que queda', () {
    // Hoy 11 dic es el último día del ciclo (corte 12): 1 de 30 días.
    final plan = _plan([_obj('hoy', 3000, fecha: DateTime(2026, 12, 11))], hoy: DateTime(2026, 12, 11))!;
    expect(plan.esteCiclo.bolsa, const Dinero.pesos(1166));
    expect(plan.porObjetivo['hoy']!.aTiempo, isFalse);
    expect(plan.necesarioPorCiclo, const Dinero.pesos(90000), reason: r'3,000 × 30 días');
  });

  test('sin bolsa o sin pendientes no hay plan; al tope, sin llegada', () {
    expect(_plan([_obj('a', 100)], apartado: null), isNull);
    expect(_plan([_obj('a', 100)], apartado: 0), isNull);
    expect(_plan([_obj('a', 100)], saldos: {'a': 100}), isNull);
    expect(_plan(const []), isNull);

    final lejos = _plan([_obj('casa', 3000000, fecha: DateTime(2028, 1, 1))], apartado: 1000)!;
    expect(lejos.ciclos, hasLength(topeDeCiclosDelPlan));
    expect(lejos.porObjetivo['casa']!.llegada, isNull);
    expect(lejos.porObjetivo['casa']!.aTiempo, isFalse);
    expect(lejos.necesarioPorCiclo!.esPositivo, isTrue);
  });

  test('aporteA suma lo de un objetivo en el ciclo; cero si no recibe', () {
    final plan = _plan([_obj('a', 100), _obj('b', 100)], hoy: DateTime(2026, 12, 12))!;
    expect(plan.esteCiclo.aporteA('a'), const Dinero.pesos(100));
    expect(plan.esteCiclo.aporteA('z'), const Dinero.cero());
  });
}
