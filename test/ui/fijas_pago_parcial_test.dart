import 'package:app_finanzas/core/ciclo.dart';
import 'package:app_finanzas/core/money.dart';
import 'package:app_finanzas/data/almacenamiento/archivo_texto.dart';
import 'package:app_finanzas/data/firebase/servicio_auth.dart';
import 'package:app_finanzas/data/repositorios/local/almacen_local.dart';
import 'package:app_finanzas/domain/modelos/categoria.dart';
import 'package:app_finanzas/domain/modelos/estado_movimiento.dart';
import 'package:app_finanzas/domain/modelos/movimiento.dart';
import 'package:app_finanzas/domain/modelos/perfil.dart';
import 'package:app_finanzas/ui/inicio/pantalla_inicio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repos_memoria.dart';

// Una fija pagada en partes no está "Pagado" (spec-app-finanzas-v2.md §1.5).

const _perfil = Perfil(diaCorte: 1, ingresoBaseMensual: Dinero.pesos(20000));

CategoriaVariable _var(String id, int presupuesto) => CategoriaVariable(
      id: id,
      nombre: id,
      emoji: '🛒',
      activa: true,
      esNecesaria: false,
      presupuestoMensualCentavos: Dinero.pesos(presupuesto),
    );

Movimiento _gasto(String categoria, int pesos) {
  final hoy = DateTime.now();
  return conId(Movimiento(
    clientId: 'movimiento-$categoria',
    fecha: hoy,
    cicloId: CalculadoraCiclo(_perfil.diaCorte).calcularPara(hoy).id,
    periodoNatural: periodoNatural(hoy),
    monto: Dinero.pesos(pesos),
    categoriaId: categoria,
    medio: MedioPago.tarjeta,
    descripcion: categoria,
    estado: EstadoMovimiento.activo,
    origenCaptura: OrigenCaptura.manual,
  ));
}

Future<void> _montar(WidgetTester tester, List<Categoria> categorias, List<Movimiento> gastos) async {
  await tester.pumpWidget(MaterialApp(
    home: PantallaInicio(
      perfil: _perfil,
      categoriaRepositorio: CategoriaRepositorioMemoria(categorias),
      movimientoRepositorio: MovimientoRepositorioMemoria(gastos),
      reglasAprendidasRepositorio: ReglasAprendidasRepositorioMemoria(),
      cicloRepositorio: CicloRepositorioMemoria(),
      ingresoExtraRepositorio: IngresoExtraRepositorioMemoria(const []),
      ajustePresupuestoCicloRepositorio: AjustePresupuestoCicloRepositorioMemoria(),
      perfilRepositorio: PerfilRepositorioMemoria(_perfil),
      servicioAuth: ServicioAuth(),
      almacenLocal: AlmacenLocal.sobre({for (final n in AlmacenLocal.nombresDeArchivo) n: ArchivoTextoMemoria()}),
    ),
  ));
  await tester.pumpAndSettle();
}

const _renta = CategoriaFija(
  id: 'Vivienda',
  nombre: 'Vivienda',
  emoji: '🏠',
  activa: true,
  esNecesaria: true,
  montoFijoCentavos: Dinero.pesos(9910),
  diaDelCiclo: 28,
);

const _celular = CategoriaFija(
  id: 'Celular',
  nombre: 'Plan celular',
  emoji: '📱',
  activa: true,
  esNecesaria: true,
  montoFijoCentavos: Dinero.pesos(319),
  diaDelCiclo: 2,
);

void main() {
  testWidgets('pago parcial: por pagar, cuánto pagaste y cuánto falta', (tester) async {
    await _montar(tester, [_var('Súper', 1000), _renta, _celular], [_gasto('Vivienda', 2000), _gasto('Celular', 319)]);

    await tester.scrollUntilVisible(find.text('Fijos'), 200);
    expect(find.text('Por pagar'), findsOneWidget);
    expect(find.text('Al día'), findsNothing);
    expect(find.textContaining(r'Vivienda · faltan $7,910'), findsOneWidget);

    await tester.dragUntilVisible(find.text('Fijos'), find.byType(Scrollable).first, const Offset(0, -150));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fijos'));
    await tester.pumpAndSettle();
    expect(find.text(r'Pagaste $2,000 · faltan $7,910'), findsOneWidget);
    expect(find.text('Pagado'), findsOneWidget, reason: 'solo el celular, que ya se cubrió completo');
  });

  testWidgets('al completar el monto, al día', (tester) async {
    await _montar(tester, [_var('Súper', 1000), _renta], [_gasto('Vivienda', 9910)]);

    await tester.scrollUntilVisible(find.text('Fijos'), 200);
    expect(find.text('Al día'), findsOneWidget);
  });
}
