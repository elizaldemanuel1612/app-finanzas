import 'package:app_finanzas/core/ciclo.dart';
import 'package:app_finanzas/core/money.dart';
import 'package:app_finanzas/core/result.dart';
import 'package:app_finanzas/data/almacenamiento/archivo_texto.dart';
import 'package:app_finanzas/data/repositorios/cuenta_repositorio.dart';
import 'package:app_finanzas/data/repositorios/local/movimiento_cuenta_repositorio_archivo.dart';
import 'package:app_finanzas/domain/cuentas/compra_a_meses.dart';
import 'package:app_finanzas/domain/cuentas/saldos.dart';
import 'package:app_finanzas/domain/modelos/categoria.dart';
import 'package:app_finanzas/domain/modelos/cuenta.dart';
import 'package:app_finanzas/domain/modelos/estado_movimiento.dart';
import 'package:app_finanzas/domain/modelos/movimiento.dart';
import 'package:app_finanzas/domain/modelos/perfil.dart';
import 'package:app_finanzas/ui/analisis/vista_a_meses.dart';
import 'package:app_finanzas/ui/cuentas/pantalla_detalle_cuenta.dart';
import 'package:app_finanzas/ui/cuentas/pantalla_editar_cuenta.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repos_memoria.dart';

// Compras a meses que ya se traían (spec-app-finanzas-v2.md §7.3.1,
// 2026-11-29).

final class _Cuentas implements CuentaRepositorio {
  final List<Cuenta> items;
  _Cuentas(this.items);
  @override
  Future<List<Cuenta>> listarTodas() async => items;
  @override
  Future<void> guardar(Cuenta cuenta) async {
    items.removeWhere((c) => c.id == cuenta.id);
    items.add(cuenta);
  }

  @override
  Future<void> eliminar(String id) async => items.removeWhere((c) => c.id == id);
}

const _perfil = Perfil(diaCorte: 1, ingresoBaseMensual: Dinero.pesos(20000));

Cuenta _tarjeta({bool conSaldo = true, int debe = 20000}) => Cuenta(
      id: 'bbva',
      nombre: 'BBVA',
      emoji: '💳',
      tipo: TipoCuenta.credito,
      llevaSaldo: conSaldo,
      saldoInicial: Dinero.pesos(conSaldo ? -debe : 0),
      fechaSaldoInicial: DateTime(2026, 11, 1),
      diaCorte: 5,
      diaPago: 25,
    );

CategoriaRepositorioMemoria _categorias() => CategoriaRepositorioMemoria([
      CategoriaVariable(
        id: 'casa',
        nombre: 'Casa',
        emoji: '🏠',
        activa: true,
        esNecesaria: false,
        presupuestoMensualCentavos: const Dinero.pesos(5000),
      ),
    ]);

void _pantallaAlta(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _montarVista(WidgetTester tester, _Cuentas cuentas, MovimientoRepositorioMemoria gastos) async {
  _pantallaAlta(tester);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: VistaAMeses(
        cuentaRepositorio: cuentas,
        movimientoRepositorio: gastos,
        ingreso: const Dinero.pesos(20000),
        perfil: _perfil,
        categoriaRepositorio: _categorias(),
        hoy: DateTime(2026, 11, 27),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _llenar(WidgetTester tester, {String mensualidad = '1000', String meses = '12', String pagadas = '4'}) async {
  await tester.enterText(find.widgetWithText(TextField, '¿Qué compraste?'), 'Refri');
  await tester.enterText(find.widgetWithText(TextField, 'Mensualidad'), mensualidad);
  await tester.enterText(find.widgetWithText(TextField, '¿A cuántos meses?'), meses);
  await tester.enterText(find.widgetWithText(TextField, '¿Cuántas llevas pagadas?'), pagadas);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('agregar una compra que ya estaba contada: cuadra lo pagado, lo que falta y la deuda', (tester) async {
    final tarjeta = _tarjeta();
    final gastos = MovimientoRepositorioMemoria([]);
    await _montarVista(tester, _Cuentas([tarjeta]), gastos);
    expect(find.text('No debes nada a meses'), findsOneWidget);

    await tester.tap(find.text('Agregar una compra que ya traías'));
    await tester.pumpAndSettle();
    await _llenar(tester);
    // El próximo corte de la tarjeta (día 5) es el próximo pago.
    expect(find.text('Próximo pago: 5 dic'), findsOneWidget);
    expect(find.text(r'Te faltan 8 pagos de $1,000: $8,000. Terminas en julio de 2027.'), findsOneWidget);
    await tester.tap(find.text('🏠 Casa'));

    // Sin decir si ya estaba contada no guarda: de eso depende la deuda.
    await tester.tap(find.text('Agregar compra'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dinos si lo que debes en BBVA'), findsOneWidget);
    expect(gastos.items, isEmpty);

    await tester.tap(find.text('Sí, ya está contada'));
    await tester.tap(find.text('Agregar compra'));
    await tester.pumpAndSettle();

    expect(gastos.items, hasLength(8));
    expect(gastos.items.every((m) => m.yaEnDeuda && m.cuentaId == 'bbva' && m.categoriaId == 'casa'), isTrue);
    expect([gastos.items.first.mensualidad, gastos.items.last.mensualidad], [5, 12]);
    // La deuda sigue siendo la que el usuario escribió.
    expect(deudaDe(tarjeta, gastos.items, const []), const Dinero.pesos(20000));

    // De vuelta en A meses: debe 8,000, lleva pagado 4,000, van 4 de 12.
    expect(find.text(r'$8,000'), findsWidgets);
    expect(find.text(r'$4,000'), findsOneWidget);
    expect(find.textContaining('van 4 de 12'), findsOneWidget);
    expect(find.textContaining('terminas de pagar en julio de 2027'), findsOneWidget);

    // Su detalle, y eliminarla desde ahí.
    await tester.tap(find.text('Refri'));
    await tester.pumpAndSettle();
    expect(find.text('Próximo pago'), findsOneWidget);
    expect(find.textContaining('Ya estaba contada'), findsOneWidget);
    await tester.tap(find.text('Eliminar esta compra'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(gastos.items.every((m) => m.estado == EstadoMovimiento.anulado), isTrue);
    expect(find.text('No debes nada a meses'), findsOneWidget);
  });

  testWidgets('si no estaba contada, la deuda sube por lo que falta; los datos sin sentido se avisan', (tester) async {
    final tarjeta = _tarjeta();
    final gastos = MovimientoRepositorioMemoria([]);
    await _montarVista(tester, _Cuentas([tarjeta]), gastos);
    await tester.tap(find.text('Agregar una compra que ya traías'));
    await tester.pumpAndSettle();

    await _llenar(tester, pagadas: '12');
    await tester.tap(find.text('🏠 Casa'));
    await tester.tap(find.text('No, súmala'));
    await tester.tap(find.text('Agregar compra'));
    await tester.pumpAndSettle();
    expect(find.textContaining('no debes nada de esta compra'), findsOneWidget);
    expect(gastos.items, isEmpty);

    await tester.enterText(find.widgetWithText(TextField, '¿Cuántas llevas pagadas?'), '10');
    await tester.tap(find.text('Agregar compra'));
    await tester.pumpAndSettle();
    expect(gastos.items, hasLength(2));
    expect(gastos.items.any((m) => m.yaEnDeuda), isFalse);
    expect(deudaDe(tarjeta, gastos.items, const []), const Dinero.pesos(22000));
  });

  testWidgets('en la tarjeta se ofrece agregarla, y sin llevar la deuda no se pregunta si ya estaba contada',
      (tester) async {
    _pantallaAlta(tester);
    final tarjeta = _tarjeta(conSaldo: false);
    final gastos = MovimientoRepositorioMemoria([]);
    await tester.pumpWidget(MaterialApp(
      home: PantallaDetalleCuenta(
        cuenta: tarjeta,
        perfil: _perfil,
        cuentaRepositorio: _Cuentas([tarjeta]),
        movimientoRepositorio: gastos,
        movimientoCuentaRepositorio: MovimientoCuentaRepositorioArchivo.sobre(ArchivoTextoMemoria()),
        ingresoExtraRepositorio: IngresoExtraRepositorioMemoria([]),
        categoriaRepositorio: _categorias(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('A meses sin intereses'), findsOneWidget);

    await tester.tap(find.text('Agregar una compra que ya traías'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ya cuenta esta compra'), findsNothing);
    await _llenar(tester, meses: '6', pagadas: '');
    await tester.tap(find.text('🏠 Casa'));
    await tester.tap(find.text('Agregar compra'));
    await tester.pumpAndSettle();

    expect(gastos.items, hasLength(6));
    expect(find.textContaining('Empiezas en'), findsOneWidget);
    expect(find.text(r'Faltan $6,000'), findsOneWidget);
  });

  testWidgets('al empezar a llevar la deuda, las mensualidades por venir no cuentan doble', (tester) async {
    _pantallaAlta(tester);
    final tarjeta = _tarjeta(conSaldo: false);
    final cuentas = _Cuentas([tarjeta]);
    final ahora = DateTime.now();
    // 12,000 a 12 meses comprados hoy: faltan 11 de 1,000 después de hoy.
    final compra = switch (crearCompraAMeses(
      compraId: 'compra-tv-0001',
      fecha: ahora.subtract(const Duration(minutes: 5)),
      calculadoraCiclo: const CalculadoraCiclo(1),
      total: const Dinero.pesos(12000),
      meses: 12,
      categoriaId: 'casa',
      descripcion: 'Pantalla',
      origenCaptura: OrigenCaptura.manual,
      cuentaId: 'bbva',
    )) {
      Exito(:final valor) => valor,
      Falla(:final mensaje) => throw StateError(mensaje),
    };
    final gastos = MovimientoRepositorioMemoria([...compra]);
    await tester.pumpWidget(MaterialApp(
      home: PantallaEditarCuenta(cuentaRepositorio: cuentas, existente: tarjeta, movimientoRepositorio: gastos),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Llevar lo que debes'));
    await tester.pumpAndSettle();
    expect(find.textContaining(r'contando los $11,000.00 que te faltan'), findsOneWidget);

    // Menos de lo que falta a meses no puede ser todo lo que debe.
    await tester.enterText(find.widgetWithText(TextField, '¿Cuánto debes hoy?'), '5000');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Solo de tus compras a meses te faltan'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, '¿Cuánto debes hoy?'), '15000');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    final guardada = cuentas.items.single;
    expect(guardada.llevaSaldo, isTrue);
    // Debe justo lo que escribió, no 15,000 + 11,000.
    expect(deudaDe(guardada, gastos.items, const []), const Dinero.pesos(15000));
  });

  testWidgets('archivar una tarjeta en la que todavía se debe pide confirmar', (tester) async {
    _pantallaAlta(tester);
    final tarjeta = _tarjeta();
    final cuentas = _Cuentas([tarjeta]);
    await tester.pumpWidget(MaterialApp(
      home: PantallaDetalleCuenta(
        cuenta: tarjeta,
        perfil: _perfil,
        cuentaRepositorio: cuentas,
        movimientoRepositorio: MovimientoRepositorioMemoria([]),
        movimientoCuentaRepositorio: MovimientoCuentaRepositorioArchivo.sobre(ArchivoTextoMemoria()),
        ingresoExtraRepositorio: IngresoExtraRepositorioMemoria([]),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Archivar'));
    await tester.pumpAndSettle();
    expect(find.text('¿Archivar BBVA?'), findsOneWidget);
    expect(find.textContaining(r'Todavía debes $20,000.00'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(cuentas.items.single.activa, isTrue);

    await tester.tap(find.byTooltip('Archivar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Archivar'));
    await tester.pumpAndSettle();
    expect(cuentas.items.single.activa, isFalse);
  });
}
