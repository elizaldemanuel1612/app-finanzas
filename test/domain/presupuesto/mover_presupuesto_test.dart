import 'package:app_finanzas/core/money.dart';
import 'package:app_finanzas/core/result.dart';
import 'package:app_finanzas/domain/modelos/categoria.dart';
import 'package:app_finanzas/domain/presupuesto/ajuste_presupuesto_ciclo.dart';
import 'package:app_finanzas/domain/presupuesto/mover_presupuesto.dart';
import 'package:test/test.dart';

CategoriaVariable _cat(String id, String nombre, int pesos) => CategoriaVariable(
      id: id,
      nombre: nombre,
      emoji: '🏷️',
      activa: true,
      esNecesaria: false,
      presupuestoMensualCentavos: Dinero.pesos(pesos),
    );

void main() {
  final tenis = _cat('tenis', 'Tenis', 200);
  final salidas = _cat('salidas', 'Salidas', 1500);
  final cuando = DateTime(2026, 12, 10);

  Resultado<List<AjustePresupuestoCiclo>> mover(CategoriaParaMover origen, CategoriaVariable destino, int pesos) =>
      ajustesParaMover(
        origen: origen,
        destino: destino,
        monto: Dinero.pesos(pesos),
        cicloId: '2026-12',
        cuando: cuando,
        dispositivo: 'app',
      );

  test('lo que no se usó de Tenis pasa a Salidas aunque Salidas no se haya pasado', () {
    final r = mover((categoria: tenis, gastado: const Dinero.cero()), salidas, 200);
    final ajustes = (r as Exito<List<AjustePresupuestoCiclo>>).valor;
    expect([for (final a in ajustes) (a.cicloId, a.categoriaId, a.deltaCentavos, a.cuando, a.dispositivo)], [
      ('2026-12', 'tenis', const Dinero.pesos(-200), cuando, 'app'),
      ('2026-12', 'salidas', const Dinero.pesos(200), cuando, 'app'),
    ]);
  });

  test('disponible: presupuesto del ciclo menos lo gastado, nunca negativo', () {
    expect(disponibleParaMover((categoria: tenis, gastado: const Dinero.pesos(50))), const Dinero.pesos(150));
    expect(disponibleParaMover((categoria: tenis, gastado: const Dinero.pesos(300))), const Dinero.cero());
  });

  test('no deja mover más de lo que queda, ni cero, ni a la misma categoría', () {
    final gastoAlgo = (categoria: tenis, gastado: const Dinero.pesos(50));
    expect((mover(gastoAlgo, salidas, 151) as Falla).mensaje, contains(r'solo le quedan $150.00'));
    expect(
      (mover((categoria: tenis, gastado: const Dinero.pesos(200)), salidas, 1) as Falla).mensaje,
      contains('ya no le queda'),
    );
    expect((mover(gastoAlgo, salidas, 0) as Falla).mensaje, contains('cuánto'));
    expect((mover(gastoAlgo, tenis, 10) as Falla).mensaje, contains('distintas'));
    expect(mover(gastoAlgo, salidas, 150), isA<Exito<List<AjustePresupuestoCiclo>>>());
  });
}
