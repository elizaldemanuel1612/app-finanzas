import 'package:app_finanzas/core/ciclo.dart';
import 'package:app_finanzas/core/money.dart';
import 'package:app_finanzas/core/result.dart';
import 'package:app_finanzas/domain/exportacion/exportar_csv.dart';
import 'package:app_finanzas/domain/importacion/importar_movimientos.dart';
import 'package:app_finanzas/domain/modelos/categoria.dart';
import 'package:app_finanzas/domain/modelos/cuenta.dart';
import 'package:app_finanzas/domain/modelos/estado_movimiento.dart';
import 'package:app_finanzas/domain/modelos/movimiento.dart';
import 'package:test/test.dart';

// Los datos de las cuentas en el CSV (spec-app-finanzas-v2.md §7.4, 2026-12-01).

const _calculadora = CalculadoraCiclo(1);
final _hoy = DateTime(2026, 12, 1);

ResultadoImportacion _importar(String csv, {List<Cuenta> cuentas = const [], DateTime? hoy}) =>
    (previsualizarImportacion(
      contenidoCsv: csv,
      calculadoraCiclo: _calculadora,
      categoriasExistentes: const [],
      cuentasExistentes: cuentas,
      hoy: hoy,
    ) as Exito<ResultadoImportacion>)
        .valor;

Cuenta _credito({bool llevaSaldo = true}) => Cuenta(
      id: 'platino',
      nombre: 'Platino',
      emoji: '💳',
      tipo: TipoCuenta.credito,
      llevaSaldo: llevaSaldo,
      saldoInicial: llevaSaldo ? const Dinero.pesos(-12000) : const Dinero.cero(),
      fechaSaldoInicial: DateTime(2026, 10, 1),
      limite: const Dinero.pesos(50000),
      diaCorte: 12,
      diaPago: 1,
    );

void main() {
  test('exportar e importar en limpio conserva cada cuenta, con o sin gastos', () {
    final cuentas = [
      _credito(),
      Cuenta(
        id: 'nomina',
        nombre: 'Nómina',
        emoji: '🏦',
        tipo: TipoCuenta.debito,
        llevaSaldo: true,
        saldoInicial: const Dinero(1234567),
        fechaSaldoInicial: DateTime(2026, 9, 15),
      ),
      Cuenta(
        id: 'vieja',
        nombre: 'Tarjeta vieja',
        emoji: '💳',
        tipo: TipoCuenta.credito,
        llevaSaldo: false,
        saldoInicial: const Dinero.cero(),
        // Sin saldo llevado la fecha no se exporta: no significa nada.
        fechaSaldoInicial: _hoy,
        activa: false,
      ),
      Cuenta(
        id: 'viaje',
        nombre: 'Viaje',
        emoji: '✈️',
        tipo: TipoCuenta.ahorro,
        llevaSaldo: true,
        saldoInicial: const Dinero.pesos(900),
        fechaSaldoInicial: DateTime(2026, 9, 15),
        cuentaPadreId: 'nomina',
      ),
    ];
    final gasto = Movimiento(
      clientId: 'g1',
      fecha: DateTime(2026, 11, 5),
      cicloId: '2026-11',
      periodoNatural: '2026-11',
      monto: const Dinero.pesos(300),
      categoriaId: 'super',
      medio: MedioPago.tarjeta,
      descripcion: 'Súper',
      estado: EstadoMovimiento.activo,
      origenCaptura: OrigenCaptura.manual,
      cuentaId: 'platino',
    );
    const categorias = <Categoria>[
      CategoriaVariable(
        id: 'super',
        nombre: 'Súper',
        emoji: '🛒',
        activa: true,
        esNecesaria: true,
        presupuestoMensualCentavos: Dinero.pesos(6000),
      ),
    ];
    final csv = exportarMovimientosCsv(movimientos: [gasto], categorias: categorias, cuentas: cuentas);
    final lineas = csv.trim().split('\n');
    expect(lineas[1], endsWith(',g1,,Crédito,12000.00,2026-10-01,50000.00,12,1,Sí'));
    expect(lineas[2], ',,,,,,,,,,,Nómina,,,,,Débito,12345.67,2026-09-15,,,,Sí');
    expect(lineas[3], ',,,,,,,,,,,Tarjeta vieja,,,,,Crédito,,,,,,No');
    expect(lineas, hasLength(4), reason: 'un apartado no va: su dinero son transferencias');

    // En una cuenta nueva: se crean iguales (salvo el id y el emoji).
    final nuevo = _importar(csv, hoy: _hoy);
    expect(nuevo.renglonesConProblema, isEmpty);
    expect(nuevo.movimientos.single.cuentaId, nuevo.cuentasPorCrear.first.id);
    expect(
      [
        for (final c in nuevo.cuentasPorCrear)
          (c.nombre, c.tipo, c.llevaSaldo, c.saldoInicial, c.fechaSaldoInicial, c.limite, c.diaCorte, c.diaPago, c.activa),
      ],
      [
        for (final c in cuentas.take(3))
          (c.nombre, c.tipo, c.llevaSaldo, c.saldoInicial, c.fechaSaldoInicial, c.limite, c.diaCorte, c.diaPago, c.activa),
      ],
    );

    // En la misma cuenta: no cambia nada.
    final mismo = _importar(csv, cuentas: cuentas, hoy: _hoy);
    expect(mismo.cuentasPorCrear, isEmpty);
    expect(mismo.cuentasPorActualizar, isEmpty);
    expect(mismo.avisos, isEmpty);
  });

  test('una cuenta que ya existe toma lo que diga el archivo y conserva lo demás', () {
    const csv = 'Fecha,Monto,Categoría,Cuenta,Tipo de cuenta,Saldo inicial,Saldo desde,Límite de crédito,Día de corte,Día de pago,Cuenta activa\n'
        '2026-11-05,100,Súper,Platino,,15000,,,15,,\n'
        ',,,Efectivo,,800,2026-11-20,,,,No\n';
    final efectivo = cuentasBase(DateTime(2026, 1, 1)).last;
    final r = _importar(csv, cuentas: [_credito(), efectivo], hoy: _hoy);
    final [platino, caja] = r.cuentasPorActualizar;
    // Saldo nuevo sin fecha: cuenta desde hoy. El límite y el día de pago siguen.
    expect((platino.id, platino.saldoInicial, platino.fechaSaldoInicial), ('platino', const Dinero.pesos(-15000), _hoy));
    expect((platino.limite, platino.diaCorte, platino.diaPago), (const Dinero.pesos(50000), 15, 1));
    expect((caja.id, caja.llevaSaldo, caja.saldoInicial, caja.fechaSaldoInicial, caja.activa),
        (idCuentaEfectivo, true, const Dinero.pesos(800), DateTime(2026, 11, 20), false));
    expect(r.cuentasPorCrear, isEmpty);
    expect(r.movimientos.single.cuentaId, 'platino');
  });

  test('el mismo saldo sin fecha no mueve la fecha de una cuenta que ya lo llevaba', () {
    const csv = 'Fecha,Monto,Cuenta,Saldo inicial\n2026-11-05,100,Platino,12000\n';
    expect(_importar(csv, cuentas: [_credito()], hoy: _hoy).cuentasPorActualizar, isEmpty);
  });

  test('cuenta nueva: el tipo se deduce si no viene; sin hoy, el saldo cuenta desde su primer gasto', () {
    const csv = 'Fecha,Monto,Medio de pago,Cuenta,Tipo de cuenta,Saldo inicial\n'
        '2026-11-05,100,Efectivo,Cartera,,500\n'
        '2026-11-06,100,,Santander TDD,,\n'
        '2026-11-07,100,,Oro,,-200\n'
        ',,,Cetes,Inversión,1000\n'
        ',,,Guardadito,ahorro,\n';
    final [cartera, tdd, oro, cetes, guardadito] = _importar(csv).cuentasPorCrear;
    expect((cartera.tipo, cartera.emoji, cartera.saldoInicial, cartera.fechaSaldoInicial),
        (TipoCuenta.efectivo, '💵', const Dinero.pesos(500), DateTime(2026, 11, 5)));
    expect((tdd.tipo, tdd.llevaSaldo), (TipoCuenta.debito, false));
    // Negativo en crédito: saldo a favor.
    expect((oro.tipo, oro.saldoInicial), (TipoCuenta.credito, const Dinero.pesos(200)));
    expect((cetes.tipo, cetes.emoji, cetes.fechaSaldoInicial), (TipoCuenta.ahorro, '🏦', DateTime(2000)));
    expect((guardadito.tipo, guardadito.llevaSaldo), (TipoCuenta.ahorro, false));
  });

  test('gana lo primero que se lee; lo que no se entiende se ignora con aviso', () {
    const csv = 'Fecha,Monto,Cuenta,Tipo de cuenta,Saldo inicial,Saldo desde,Límite de crédito,Día de corte,Día de pago,Cuenta activa\n'
        '2026-11-05,100,Débito uno,Débito,100,2026-11-01,5000,12,1,Sí\n'
        '2026-11-06,100,Débito uno,Crédito,999,2026-11-02,,,,No\n'
        '2026-11-07,100,Rara,cripto,mucho,ayer,cero,40,0,quizá\n'
        '2026-11-08,100,Fechada,Crédito,,2026-11-01,-5,,,true\n'
        '2026-11-09,100,Apagada,Crédito,,,,,,false\n';
    final r = _importar(csv, hoy: _hoy);
    final [uno, rara, fechada, apagada] = r.cuentasPorCrear;
    expect((uno.tipo, uno.saldoInicial, uno.fechaSaldoInicial, uno.limite, uno.diaCorte, uno.activa),
        (TipoCuenta.debito, const Dinero.pesos(100), DateTime(2026, 11, 1), null, null, true));
    expect((rara.tipo, rara.llevaSaldo, rara.diaCorte, rara.diaPago, rara.activa), (TipoCuenta.credito, false, null, null, true));
    expect((fechada.llevaSaldo, fechada.limite, fechada.activa, apagada.activa), (false, null, true, false));
    final motivos = [for (final a in r.avisos) a.motivo].join('\n');
    for (final esperado in [
      'solo aplican a tarjetas de crédito',
      'Tipo de cuenta "cripto"',
      'Saldo inicial "mucho"',
      'Saldo desde "ayer"',
      'Límite de crédito "cero"',
      'Día de corte "40"',
      'Día de pago "0"',
      'Cuenta activa "quiza"',
      'trae Saldo desde pero no Saldo inicial',
      'Límite de crédito "-5"',
    ]) {
      expect(motivos, contains(esperado));
    }
  });

  group('compras a meses sin ID: las que ya se traían', () {
    test('"3 de 6" crea la 3 y las que faltan; antes del saldo de la tarjeta, ya en la deuda', () {
      const csv = 'Fecha,Monto,Categoría,Descripción,Cuenta,Estado,Meses\n'
          '2026-12-12,1500,Casa,Pantalla,Platino,,3 de 6\n'
          '2026-12-20,200,Casa,Lámpara,Platino,,"1 de 3, diferido 2"\n'
          '2026-12-12,500,Casa,Silla,Efectivo,,2 de 3\n'
          '2026-12-12,700,Casa,Mesa,Platino,Anulado,"2 de 3, ya en la deuda"\n';
      final r = _importar(csv, cuentas: [_credito(), cuentasBase(DateTime(2026, 1, 1)).last], hoy: _hoy);
      final pantalla = r.movimientos.where((m) => m.descripcion == 'Pantalla').toList();
      expect([for (final m in pantalla) (m.mensualidad, m.fecha, m.cicloId)], [
        (3, DateTime(2026, 12, 12), '2026-12'),
        (4, DateTime(2027, 1, 12), '2027-01'),
        (5, DateTime(2027, 2, 12), '2027-02'),
        (6, DateTime(2027, 3, 12), '2027-03'),
      ]);
      // Se compró en octubre, después de que la tarjeta llevara su deuda
      // (1 oct): suma. No es de antes.
      expect(pantalla.every((m) => !m.yaEnDeuda && m.meses == 6 && m.compraId == pantalla.first.compraId), isTrue);
      expect(pantalla.first.clientId, '${pantalla.first.compraId}-m3');

      final lampara = r.movimientos.where((m) => m.descripcion == 'Lámpara').toList();
      expect([for (final m in lampara) (m.mensualidad, m.diferido)], [(1, 2), (2, 2), (3, 2)]);
      // Diferida 2 meses: se compró el 20 de oct.
      expect(lampara.every((m) => !m.yaEnDeuda), isTrue);

      // Fuera de una tarjeta que lleve deuda, nunca "ya en la deuda".
      final silla = r.movimientos.where((m) => m.descripcion == 'Silla').toList();
      expect((silla.length, silla.every((m) => !m.yaEnDeuda)), (2, true));

      // Lo que diga el texto manda; el estado va en todas.
      final mesa = r.movimientos.where((m) => m.descripcion == 'Mesa').toList();
      expect((mesa.length, mesa.every((m) => m.yaEnDeuda && m.estado == EstadoMovimiento.anulado)), (2, true));
      expect(r.totalesPorCiclo['2027-03'], const Dinero.pesos(1500));
      expect(r.avisos, isEmpty);
    });

    test('comprada antes de que la tarjeta llevara su deuda: no vuelve a sumar', () {
      const csv = 'Fecha,Monto,Cuenta,Saldo inicial,Meses\n2026-12-12,1500,Nueva,18000,3 de 6\n';
      final r = _importar(csv, hoy: _hoy);
      expect(r.cuentasPorCrear.single.saldoInicial, const Dinero.pesos(-18000));
      expect((r.movimientos.length, r.movimientos.every((m) => m.yaEnDeuda)), (4, true));
      expect(r.sinCategoria, 1, reason: 'la compra cuenta una vez, no una por mensualidad');
    });

    test('reimportar el mismo archivo no duplica', () {
      const csv = 'Fecha,Monto,Categoría,Meses\n2026-12-12,1500,Casa,5 de 6\n';
      final primero = _importar(csv, hoy: _hoy);
      final segundo = (previsualizarImportacion(
        contenidoCsv: csv,
        calculadoraCiclo: _calculadora,
        categoriasExistentes: primero.categoriasFinales,
        movimientosExistentes: primero.movimientos,
        hoy: _hoy,
      ) as Exito<ResultadoImportacion>)
          .valor;
      expect([for (final m in segundo.movimientos) m.clientId], [for (final m in primero.movimientos) m.clientId]);
      expect(segundo.movimientosPorEliminar, 0);
      expect(segundo.movimientos.every((m) => m.esAMeses), isTrue);
    });
  });
}
