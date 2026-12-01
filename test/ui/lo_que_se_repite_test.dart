import 'package:app_finanzas/core/ciclo.dart';
import 'package:app_finanzas/core/money.dart';
import 'package:app_finanzas/domain/modelos/categoria.dart';
import 'package:app_finanzas/domain/modelos/estado_movimiento.dart';
import 'package:app_finanzas/domain/modelos/movimiento.dart';
import 'package:app_finanzas/domain/modelos/perfil.dart';
import 'package:app_finanzas/ui/analisis/pantalla_analisis.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repos_memoria.dart';

// Análisis → Detalle → "Lo que se repite": todos los fijos del plan y,
// aparte, lo detectado fuera de ellos (spec-app-finanzas-v2.md §5.7).

const _perfil = Perfil(diaCorte: 1, ingresoBaseMensual: Dinero.pesos(40000));

var _n = 0;
Movimiento _g(String categoria, DateTime fecha, int pesos, {String? descripcion}) => conId(Movimiento(
      clientId: 'movimiento-${_n++}',
      fecha: fecha,
      cicloId: _perfil.calculadoraCiclo.calcularPara(fecha).id,
      periodoNatural: periodoNatural(fecha),
      monto: Dinero.pesos(pesos),
      categoriaId: categoria,
      medio: MedioPago.tarjeta,
      descripcion: descripcion ?? categoria,
      estado: EstadoMovimiento.activo,
      origenCaptura: OrigenCaptura.manual,
    ));

void main() {
  testWidgets('la renta sale aunque se pague en partes; Netflix va aparte', (tester) async {
    final hoy = DateTime.now();
    final ciclo = _perfil.calculadoraCiclo.calcularPara(hoy);
    DateTime haceMeses(int n) => DateTime(hoy.year, hoy.month - n, 3);
    const categorias = <Categoria>[
      CategoriaFija(
        id: 'Vivienda',
        nombre: 'Vivienda',
        emoji: '🏠',
        activa: true,
        esNecesaria: true,
        montoFijoCentavos: Dinero.pesos(9910),
        diaDelCiclo: 1,
      ),
      CategoriaVariable(
        id: 'Salidas',
        nombre: 'Salidas',
        emoji: '🍿',
        activa: true,
        esNecesaria: false,
        presupuestoMensualCentavos: Dinero.pesos(3000),
      ),
    ];
    final movimientos = [
      _g('Vivienda', ciclo.fechaInicio, 2000),
      for (final n in [3, 2, 1, 0]) _g('Salidas', haceMeses(n), 219, descripcion: 'Netflix'),
    ];

    await tester.pumpWidget(MaterialApp(
      home: PantallaAnalisis(
        perfil: _perfil,
        ciclo: ciclo,
        categoriaRepositorio: CategoriaRepositorioMemoria(categorias),
        movimientoRepositorio: MovimientoRepositorioMemoria(movimientos),
        ajustePresupuestoCicloRepositorio: AjustePresupuestoCicloRepositorioMemoria(),
        ingresoExtraRepositorio: IngresoExtraRepositorioMemoria(const []),
        alVerCategoria: (_) {},
        alVerGastos: () {},
        alVerMeta: () {},
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Detalle'));
    await tester.pumpAndSettle();
    final otros = find.text('Otros pagos que se repiten');
    await tester.scrollUntilVisible(otros, 300, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();

    expect(find.text(r'Suma $121,548 al año'), findsOneWidget, reason: r'9,910 × 12 + 219 × 12');
    expect(find.text(r'$118,920 al año'), findsOneWidget);
    expect(find.textContaining(r'Cada mes · faltan $7,910 · '), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
    expect(tester.getTopLeft(otros).dy, lessThan(tester.getTopLeft(find.text('Netflix')).dy));
  });
}
