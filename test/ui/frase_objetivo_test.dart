import 'package:app_finanzas/core/ciclo.dart';
import 'package:app_finanzas/core/money.dart';
import 'package:app_finanzas/domain/modelos/objetivo.dart';
import 'package:app_finanzas/domain/objetivos/plan_de_ahorro.dart';
import 'package:app_finanzas/domain/objetivos/progreso_objetivos.dart';
import 'package:app_finanzas/ui/objetivos/pantalla_objetivos.dart';
import 'package:flutter_test/flutter_test.dart';

// La frase de cada objetivo sale del plan conjunto (spec-app-finanzas-v2.md
// §7.3.3, 2026-12-10): cuánto le toca de lo que apartas este ciclo y el
// siguiente, y cuándo llega contando a los demás.

final _hoy = DateTime(2026, 12, 10, 18);

Objetivo _obj(String id, String nombre, int pesos, {DateTime? fecha}) => Objetivo(
      id: id,
      nombre: nombre,
      emoji: '🎯',
      monto: Dinero.pesos(pesos),
      cuentaId: id,
      creado: DateTime(2026, 11, 1),
      fechaLimite: fecha,
    );

Map<String, String> _frases(List<Objetivo> objetivos, {int? apartado = 35000, Map<String, int> saldos = const {}}) {
  final progreso = calcularProgresoObjetivos(
    objetivos: objetivos,
    saldoPorCuenta: {for (final e in saldos.entries) e.key: Dinero.pesos(e.value)},
    hoy: _hoy,
  );
  final plan = calcularPlanDeAhorro(
    progreso: progreso,
    apartadoPorCiclo: apartado == null ? null : Dinero.pesos(apartado),
    hoy: _hoy,
    calculadora: const CalculadoraCiclo(12),
  );
  return {for (final p in progreso) p.objetivo.id: fraseDeObjetivo(p, plan: plan, hoy: _hoy)};
}

void main() {
  test('el caso que lo motivó: cada uno dice lo que le toca y cuándo llega', () {
    final f = _frases(
      [
        _obj('negocio', 'Negocio Quishi', 150000, fecha: DateTime(2027, 2, 15)),
        _obj('ojos', 'Operación Quishi ojos', 40000, fecha: DateTime(2027, 1, 15)),
        _obj('depa', 'Depa', 684480, fecha: DateTime(2027, 1, 18)),
      ],
      saldos: {'depa': 645000},
    );
    expect(f['ojos'], r'Este ciclo: $2,333 aquí; el siguiente, $35,000. Llegas el 14 ene 2027, a tiempo.');
    expect(f['depa'],
        'Este ciclo y el siguiente nada todavía (primero va Operación Quishi ojos). '
        'Llegarías el 17 feb 2027; tu fecha es el 18 ene 2027.');
    expect(f['negocio'], startsWith('Este ciclo y el siguiente nada todavía (primero va Operación Quishi ojos). Llegarías el '));
  });

  test('solo este ciclo, o solo el siguiente', () {
    final f = _frases([
      _obj('viaje', 'Viaje', 2000, fecha: DateTime(2026, 12, 11)),
      _obj('fondo', 'Fondo', 10000),
    ]);
    expect(f['viaje'], r'Este ciclo: $2,000 aquí. Llegas el 11 dic, a tiempo.');
    expect(f['fondo'], r'Te faltan $10,000. Este ciclo: $333 aquí; el siguiente, $9,667. Llegarías el 20 dic.');

    final g = _frases([
      _obj('viaje', 'Viaje', 2333, fecha: DateTime(2026, 12, 11)),
      _obj('fondo', 'Fondo', 10000),
    ]);
    expect(g['fondo'], r'Te faltan $10,000. Este ciclo nada todavía (primero va Viaje); el siguiente, $10,000. Llegarías el 20 dic.');
  });

  test('vencido y lo que tardaría más de 20 años', () {
    final f = _frases([
      _obj('viejo', 'Viejo', 1000, fecha: DateTime(2026, 11, 1)),
      _obj('casa', 'Casa', 9000000, fecha: DateTime(2028, 1, 1)),
      _obj('sueño', 'Sueño', 9000000),
    ], apartado: 1000);
    expect(f['viejo'], r'La fecha ya pasó y faltan $1,000. Este ciclo: $66 aquí; el siguiente, $934. '
        'Con tu plan llegarías el 9 ene 2027; ponle una fecha nueva.');
    expect(f['casa'], endsWith('A este ritmo tardarías más de 20 años; tu fecha es el 1 ene 2028.'));
    expect(f['sueño'], endsWith('A este ritmo tardarías más de 20 años.'));
  });

  test('sin meta de apartado no hay plan; lo logrado se festeja', () {
    final f = _frases([
      _obj('viejo', 'Viejo', 1000, fecha: DateTime(2026, 11, 1)),
      _obj('viaje', 'Viaje', 1000, fecha: DateTime(2027, 1, 5)),
      _obj('fondo', 'Fondo', 1000),
      _obj('listo', 'Listo', 1000),
    ], apartado: null, saldos: {'listo': 1000});
    expect(f['viejo'], r'La fecha ya pasó y faltan $1,000. Ponle una fecha nueva.');
    expect(f['viaje'], r'Para el 5 ene 2027 te faltan $1,000.');
    expect(f['fondo'], r'Te faltan $1,000.');
    expect(f['listo'], '¡Lo lograste! Ya está completo.');
  });
}
