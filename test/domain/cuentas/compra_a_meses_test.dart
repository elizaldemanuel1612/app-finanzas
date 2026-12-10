import 'package:app_finanzas/core/ciclo.dart';
import 'package:app_finanzas/core/money.dart';
import 'package:app_finanzas/core/result.dart';
import 'package:app_finanzas/domain/analisis/gastos_recurrentes.dart';
import 'package:app_finanzas/domain/ciclo_de_vida/ciclos_para_consultar.dart';
import 'package:app_finanzas/domain/ciclo_de_vida/historial_ciclos.dart';
import 'package:app_finanzas/domain/cuentas/compra_a_meses.dart';
import 'package:app_finanzas/domain/cuentas/fechas_tarjeta.dart';
import 'package:app_finanzas/domain/cuentas/saldos.dart';
import 'package:app_finanzas/domain/exportacion/exportar_csv.dart';
import 'package:app_finanzas/domain/importacion/importar_movimientos.dart';
import 'package:app_finanzas/domain/modelos/categoria.dart';
import 'package:app_finanzas/domain/modelos/cuenta.dart';
import 'package:app_finanzas/domain/modelos/estado_movimiento.dart';
import 'package:app_finanzas/domain/modelos/movimiento.dart';
import 'package:test/test.dart';

// spec-app-finanzas-v2.md §7.3.1 (2026-11-16): compras a meses sin
// intereses.

const _calculadora = CalculadoraCiclo(1);

Cuenta _tarjeta({bool conSaldo = true}) => Cuenta(
      id: 'platino',
      nombre: 'Platino',
      emoji: '💳',
      tipo: TipoCuenta.credito,
      llevaSaldo: conSaldo,
      saldoInicial: const Dinero.cero(),
      fechaSaldoInicial: DateTime(2026, 1, 1),
      diaCorte: 5,
      diaPago: 25,
    );

List<Movimiento> _compra({
  String id = 'compra-tv-0001',
  int pesos = 12000,
  int meses = 12,
  DateTime? fecha,
  String? cuentaId = 'platino',
  int diferido = 0,
}) =>
    switch (crearCompraAMeses(
      compraId: id,
      fecha: fecha ?? DateTime(2026, 11, 10, 18, 30),
      calculadoraCiclo: _calculadora,
      total: Dinero.pesos(pesos),
      meses: meses,
      categoriaId: 'casa',
      descripcion: 'Pantalla',
      origenCaptura: OrigenCaptura.manual,
      cuentaId: cuentaId,
      diferido: diferido,
    )) {
      Exito(:final valor) => valor,
      Falla(:final mensaje) => throw StateError(mensaje),
    };

void main() {
  group('reparto', () {
    test('el total entre los meses; los centavos que sobran, en la primera', () {
      expect(repartirEnMensualidades(const Dinero.pesos(12000), 12), List.filled(12, const Dinero.pesos(1000)));
      final raro = repartirEnMensualidades(const Dinero(100000), 3);
      expect(raro, const [Dinero(33334), Dinero(33333), Dinero(33333)]);
      expect(Dinero.suma(raro), const Dinero(100000));
    });

    test('un mes después cada una, mismo día y hora; en meses cortos, el último día', () {
      final compra = DateTime(2026, 1, 31, 9, 15);
      expect(fechaDeMensualidad(compra, 1), compra);
      expect(fechaDeMensualidad(compra, 2), DateTime(2026, 2, 28, 9, 15));
      expect(fechaDeMensualidad(compra, 3), DateTime(2026, 3, 31, 9, 15));
      expect(fechaDeMensualidad(DateTime(2026, 11, 10), 3), DateTime(2027, 1, 10));
    });
  });

  group('crear', () {
    test('una mensualidad por ciclo, ligadas, con clientId estable', () {
      final lista = _compra();
      expect(lista, hasLength(12));
      expect({for (final m in lista) m.cicloId}, hasLength(12));
      expect(lista.first.cicloId, '2026-11');
      expect(lista.last.cicloId, '2027-10');
      expect(lista.map((m) => m.clientId).take(2), ['compra-tv-0001-m1', 'compra-tv-0001-m2']);
      expect(lista.every((m) => m.compraId == 'compra-tv-0001' && m.meses == 12 && m.cuentaId == 'platino'), isTrue);
      expect(lista.every((m) => m.medio == MedioPago.tarjeta && m.estado == EstadoMovimiento.activo), isTrue);
      expect([for (final m in lista) m.mensualidad], List.generate(12, (i) => i + 1));
      expect(lista.first.esAMeses, isTrue);
    });

    test('se ida y vuelta por JSON con sus campos', () {
      final m = _compra().first;
      expect(Movimiento.fromJson(m.toJson()), m);
      expect(m.toJson(), containsPair('compraId', 'compra-tv-0001'));
      final contado = m.copyWith();
      expect(contado.hashCode, m.hashCode);
    });

    test('no acepta plazos fuera de rango, montos muy chicos ni un monto inválido', () {
      Resultado<List<Movimiento>> con({int meses = 3, Dinero total = const Dinero.pesos(300), String id = 'compra-larga-0001'}) =>
          crearCompraAMeses(
            compraId: id,
            fecha: DateTime(2026, 11, 10),
            calculadoraCiclo: _calculadora,
            total: total,
            meses: meses,
            categoriaId: 'c',
            descripcion: 'd',
            origenCaptura: OrigenCaptura.manual,
            cuentaId: null,
          );
      expect(con(meses: 1), isA<Falla<List<Movimiento>>>());
      expect(con(meses: maxMeses + 1), isA<Falla<List<Movimiento>>>());
      expect(con(total: const Dinero(2)), isA<Falla<List<Movimiento>>>());
      // Un clientId vacío no pasa las reglas de creación.
      expect(con(id: ''), isA<Falla<List<Movimiento>>>());
    });

    test('mensualidadesDe las regresa en orden', () {
      final lista = _compra(meses: 3).reversed.toList();
      expect([for (final m in mensualidadesDe('compra-tv-0001', lista)) m.mensualidad], [1, 2, 3]);
    });
  });

  group('la tarjeta', () {
    test('se debe el total, pero cada corte pide solo su mensualidad', () {
      final gastos = _compra();
      final tarjeta = _tarjeta();
      expect(deudaDe(tarjeta, gastos, const []), const Dinero.pesos(12000));

      // Corte del 5 de diciembre: entra la primera (10 nov).
      final dic = pagoDeTarjeta(tarjeta, gastos, const [], hoy: DateTime(2026, 12, 6))!;
      expect(dic.monto, const Dinero.pesos(1000));
      // Corte del 5 de enero: la de diciembre (sin pagar la primera, se suman).
      final ene = pagoDeTarjeta(tarjeta, gastos, const [], hoy: DateTime(2027, 1, 6))!;
      expect(ene.monto, const Dinero.pesos(2000));

      // Sin saldo: lo del periodo, una mensualidad.
      final referencia = pagoDeTarjeta(_tarjeta(conSaldo: false), gastos, const [], hoy: DateTime(2027, 1, 6))!;
      expect(referencia.monto, const Dinero.pesos(1000));
    });

    test('cuánto falta a meses y qué compras siguen vigentes', () {
      final gastos = [..._compra(), ..._compra(id: 'compra-cel-0001', pesos: 900, meses: 3, fecha: DateTime(2026, 6, 1))];
      final tarjeta = _tarjeta();
      final hoy = DateTime(2026, 11, 10, 20);
      expect(porPagarAMeses(tarjeta, gastos, hoy: hoy), const Dinero.pesos(11000));
      final compras = comprasAMesesDe(tarjeta, gastos, hoy: hoy);
      expect(compras, hasLength(1));
      final tv = compras.single;
      expect((tv.descripcion, tv.total, tv.mensualidad, tv.meses, tv.pagadas, tv.falta, tv.terminada),
          ('Pantalla', const Dinero.pesos(12000), const Dinero.pesos(1000), 12, 1, const Dinero.pesos(11000), false));

      final dos = comprasAMesesDe(tarjeta, [..._compra(id: 'compra-aaa-0001', fecha: DateTime(2026, 10, 1)), ..._compra(id: 'compra-bbb-0001')], hoy: hoy);
      expect([for (final c in dos) c.compraId], ['compra-bbb-0001', 'compra-aaa-0001']);

      final otraCuenta = comprasAMesesDe(tarjeta, _compra(cuentaId: 'otra'), hoy: hoy);
      expect(otraCuenta, isEmpty);
    });
  });

  group('las mensualidades futuras', () {
    final enCurso = _calculadora.calcularPara(DateTime(2026, 11, 15));

    test('no son ciclos para consultar ni ciclos anteriores', () {
      final gastos = _compra(fecha: DateTime(2026, 10, 10));
      final consultables = ciclosParaConsultar(
        enCurso: enCurso,
        movimientos: gastos,
        guardados: const [],
        calculadora: _calculadora,
      );
      expect([for (final c in consultables) c.ciclo.id], ['2026-11', '2026-10']);

      final historial = calcularHistorialCiclos(
        ciclosGuardados: const [],
        todosLosMovimientos: gastos,
        todosLosIngresosExtra: const [],
        calculadoraCiclo: _calculadora,
        cicloActualId: enCurso.id,
      );
      expect([for (final c in historial) c.ciclo.id], ['2026-10']);
    });

    test('no cuentan como gasto que se repite', () {
      final gastos = _compra(fecha: DateTime(2026, 1, 10));
      expect(detectarRecurrentes(gastos, hoy: DateTime(2026, 11, 15)), isEmpty);
    });
  });

  group('CSV', () {
    test('la columna Meses va y vuelve: la compra se vuelve a ligar', () {
      const casa = CategoriaVariable(
        id: 'casa',
        nombre: 'Casa',
        emoji: '🏠',
        activa: true,
        esNecesaria: true,
        presupuestoMensualCentavos: Dinero.pesos(3000),
      );
      final gastos = _compra(meses: 3, pesos: 900);
      final csv = exportarMovimientosCsv(movimientos: gastos, categorias: const [casa], cuentas: [_tarjeta()]);
      expect(csv.split('\n')[1], contains(',compra-tv-0001-m1,1 de 3,'));
      final r = previsualizarImportacion(
        contenidoCsv: csv,
        calculadoraCiclo: _calculadora,
        categoriasExistentes: const [casa],
        cuentasExistentes: [_tarjeta()],
      );
      final leidos = (r as Exito<ResultadoImportacion>).valor.movimientos;
      expect([for (final m in leidos) (m.compraId, m.mensualidad, m.meses)], [
        ('compra-tv-0001', 1, 3),
        ('compra-tv-0001', 2, 3),
        ('compra-tv-0001', 3, 3),
      ]);
    });

    test('lee "2 de 12" y "2/12"; sin ID de mensualidad es una compra que ya se traía', () {
      expect(leerMensualidad('2 de 12'), (2, 12, 0));
      expect(leerMensualidad(' 3/6 '), (3, 6, 0));
      for (final malo in ['13 de 12', '0 de 3', '1 de 1', '1 de 60', 'dos de doce', '1 de 1, diferido 13']) {
        expect(leerMensualidad(malo), isNull, reason: malo);
      }
      const csv = 'Fecha,Monto,Categoría,ID,Meses\n'
          '2026-11-10,100.00,Casa,gasto-suelto-01,1 de 3\n'
          '2026-11-10,100.00,Casa,compra-x-0001-m2,1 de 3\n'
          '2026-11-10,100.00,Casa,,basura\n';
      final r = previsualizarImportacion(contenidoCsv: csv, calculadoraCiclo: _calculadora, categoriasExistentes: const []);
      final valor = (r as Exito<ResultadoImportacion>).valor;
      // El primero crea sus 3 mensualidades y el segundo (su ID dice m2 y
      // el texto 1) las suyas; solo "basura" entra de contado, con aviso.
      expect([for (final m in valor.movimientos) m.clientId], [
        'gasto-suelto-01-m1', 'gasto-suelto-01-m2', 'gasto-suelto-01-m3', //
        'compra-x-0001-m2-m1', 'compra-x-0001-m2-m2', 'compra-x-0001-m2-m3',
        valor.movimientos.last.clientId,
      ]);
      expect(valor.movimientos.last.esAMeses, isFalse);
      expect(valor.avisos.where((a) => a.motivo.contains('de contado')), hasLength(1));
    });
  });

  group('empieza a pagar en N meses (2026-11-27)', () {
    test('la primera mensualidad llega N meses después y cada una en su ciclo', () {
      final lista = _compra(meses: 3, pesos: 3000, diferido: 3);
      expect([for (final m in lista) m.fecha], [
        DateTime(2027, 2, 10, 18, 30),
        DateTime(2027, 3, 10, 18, 30),
        DateTime(2027, 4, 10, 18, 30),
      ]);
      expect([for (final m in lista) m.cicloId], ['2027-02', '2027-03', '2027-04']);
      expect(lista.every((m) => m.diferido == 3), isTrue);
      expect(_compra(meses: 3).every((m) => m.diferido == null), isTrue);
    });

    test('diferida puede ser de un solo pago; sin diferir, no', () {
      final unPago = _compra(meses: 1, pesos: 5000, diferido: 2);
      expect(unPago.single.fecha, DateTime(2027, 1, 10, 18, 30));
      expect(unPago.single.monto, const Dinero.pesos(5000));
      final vista = comprasAMesesDe(_tarjeta(), unPago, hoy: DateTime(2026, 11, 27)).single;
      expect((vista.unSoloPago, vista.porEmpezar), (true, true));
      expect(comprasAMesesDe(_tarjeta(), _compra(), hoy: DateTime(2026, 11, 27)).single.unSoloPago, isFalse);
      expect(() => _compra(meses: 1), throwsStateError);
      expect(() => _compra(diferido: maxDiferido + 1), throwsStateError);
      expect(() => _compra(diferido: -1), throwsStateError);
    });

    test('ya se debe todo, pero ningún corte la pide hasta que empieza', () {
      final gastos = _compra(meses: 3, pesos: 3000, diferido: 3);
      final tarjeta = _tarjeta();
      expect(deudaDe(tarjeta, gastos, const []), const Dinero.pesos(3000));
      expect(pagoDeTarjeta(tarjeta, gastos, const [], hoy: DateTime(2026, 12, 6))!.monto, const Dinero.cero());
      final compra = comprasAMesesDe(tarjeta, gastos, hoy: DateTime(2026, 12, 6)).single;
      expect((compra.pagadas, compra.porEmpezar, compra.diferido, compra.proximoPago, compra.pagado),
          (0, true, 3, DateTime(2027, 2, 10, 18, 30), const Dinero.cero()));
    });

    test('la columna Meses lo lleva y la importación lo recupera', () {
      expect(textoDeMensualidad(1, 3, diferido: 3), '1 de 3, diferido 3');
      expect(textoDeMensualidad(1, 3), '1 de 3');
      expect(leerMensualidad('1 de 1, diferido 2'), (1, 1, 2));
      expect(leerMensualidad('2 de 3, Diferido 4 meses'), (2, 3, 4));
      final lista = _compra(meses: 3, pesos: 3000, diferido: 3);
      final csv = exportarMovimientosCsv(
        movimientos: lista,
        categorias: [CategoriaVariable(id: 'casa', nombre: 'Casa', emoji: '🏠', activa: true, esNecesaria: false, presupuestoMensualCentavos: const Dinero.pesos(100))],
        cuentas: [_tarjeta()],
      );
      final r = previsualizarImportacion(
        contenidoCsv: csv,
        calculadoraCiclo: _calculadora,
        categoriasExistentes: const [],
        cuentasExistentes: [_tarjeta()],
      );
      final leidos = (r as Exito<ResultadoImportacion>).valor.movimientos;
      expect([for (final m in leidos) (m.mensualidad, m.meses, m.diferido)], [(1, 3, 3), (2, 3, 3), (3, 3, 3)]);
    });
  });

  group('una compra que ya traías (2026-11-29)', () {
    List<Movimiento> enCurso({
      int pesos = 1000,
      int meses = 12,
      int pagadas = 4,
      DateTime? proximoPago,
      bool yaEnDeuda = false,
      String id = 'compra-ya-0001',
    }) =>
        switch (crearCompraEnCurso(
          compraId: id,
          proximoPago: proximoPago ?? DateTime(2026, 12, 5),
          calculadoraCiclo: _calculadora,
          mensualidad: Dinero.pesos(pesos),
          meses: meses,
          pagadas: pagadas,
          categoriaId: 'casa',
          descripcion: 'Refri',
          cuentaId: 'platino',
          yaEnDeuda: yaEnDeuda,
        )) {
          Exito(:final valor) => valor,
          Falla(:final mensaje) => throw StateError(mensaje),
        };

    test('crea solo las que faltan, desde el próximo pago, una por mes', () {
      final lista = enCurso();
      expect(lista, hasLength(8));
      expect([for (final m in lista) m.mensualidad], [5, 6, 7, 8, 9, 10, 11, 12]);
      expect(lista.every((m) => m.meses == 12 && m.compraId == 'compra-ya-0001' && m.cuentaId == 'platino'), isTrue);
      expect(lista.every((m) => m.monto == const Dinero.pesos(1000) && !m.yaEnDeuda), isTrue);
      expect(lista.first.fecha, DateTime(2026, 12, 5));
      expect(lista.first.clientId, 'compra-ya-0001-m5');
      expect(lista.last.fecha, DateTime(2027, 7, 5));
      // Cada una en el ciclo de su fecha: nada cae en ciclos pasados.
      expect(lista.first.cicloId, _calculadora.calcularPara(DateTime(2026, 12, 5)).id);
      expect(lista[1].cicloId, _calculadora.calcularPara(DateTime(2027, 1, 5)).id);
    });

    test('lo ya pagado cuadra desde el primer día: van 4 de 12', () {
      final compra = comprasAMesesDe(_tarjeta(), enCurso(), hoy: DateTime(2026, 11, 29)).single;
      expect((compra.pagadas, compra.meses, compra.porEmpezar), (4, 12, false));
      expect(compra.pagado, const Dinero.pesos(4000));
      expect(compra.falta, const Dinero.pesos(8000));
      expect(compra.total, const Dinero.pesos(12000));
      expect(compra.proximoPago, DateTime(2026, 12, 5));
      expect(compra.ultimoPago, DateTime(2027, 7, 5));
      // Al pasar el próximo pago: van 5.
      final despues = comprasAMesesDe(_tarjeta(), enCurso(), hoy: DateTime(2026, 12, 5)).single;
      expect((despues.pagadas, despues.pagado, despues.falta),
          (5, const Dinero.pesos(5000), const Dinero.pesos(7000)));
    });

    test('sin pagar ninguna todavía es una compra por empezar; también de un solo pago', () {
      final compra = comprasAMesesDe(_tarjeta(), enCurso(pagadas: 0, meses: 6), hoy: DateTime(2026, 11, 29)).single;
      expect((compra.porEmpezar, compra.pagado, compra.total), (true, const Dinero.cero(), const Dinero.pesos(6000)));
      final unPago = comprasAMesesDe(_tarjeta(), enCurso(pagadas: 0, meses: 1), hoy: DateTime(2026, 11, 29)).single;
      expect((unPago.unSoloPago, unPago.falta), (true, const Dinero.pesos(1000)));
    });

    test('no acepta plazos ni pagadas sin sentido', () {
      Resultado<List<Movimiento>> crear({int meses = 12, int pagadas = 0, int pesos = 1000}) => crearCompraEnCurso(
            compraId: 'compra-ya-0001',
            proximoPago: DateTime(2026, 12, 5),
            calculadoraCiclo: _calculadora,
            mensualidad: Dinero.pesos(pesos),
            meses: meses,
            pagadas: pagadas,
            categoriaId: 'casa',
            descripcion: 'Refri',
            cuentaId: 'platino',
          );
      expect(crear(meses: 0), isA<Falla<List<Movimiento>>>());
      expect(crear(meses: 49), isA<Falla<List<Movimiento>>>());
      expect(crear(pagadas: -1), isA<Falla<List<Movimiento>>>());
      expect((crear(pagadas: 12) as Falla).mensaje, contains('no debes nada'));
      expect((crear(meses: 1, pagadas: 1) as Falla).mensaje, contains('un solo pago'));
      // El monto pasa por las reglas de cualquier gasto.
      expect(crear(pesos: 0), isA<Falla<List<Movimiento>>>());
    });

    test('si no estaba contada, la deuda sube por lo que falta', () {
      final tarjeta = _tarjeta();
      expect(deudaDe(tarjeta, enCurso(), const []), const Dinero.pesos(8000));
    });

    test('si ya estaba contada en lo que debes, no vuelve a sumar', () {
      final tarjeta = Cuenta(
        id: 'platino',
        nombre: 'Platino',
        emoji: '💳',
        tipo: TipoCuenta.credito,
        llevaSaldo: true,
        saldoInicial: const Dinero.pesos(-20000),
        fechaSaldoInicial: DateTime(2026, 11, 20),
        diaCorte: 5,
        diaPago: 25,
      );
      final gastos = enCurso(yaEnDeuda: true);
      expect(gastos.every((m) => m.yaEnDeuda), isTrue);
      expect(deudaDe(tarjeta, gastos, const []), const Dinero.pesos(20000));
      final compra = comprasAMesesDe(tarjeta, gastos, hoy: DateTime(2026, 11, 29)).single;
      expect((compra.yaEnDeuda, compra.falta), (true, const Dinero.pesos(8000)));
      expect(porPagarAMeses(tarjeta, gastos, hoy: DateTime(2026, 11, 29)), const Dinero.pesos(8000));
      // El corte del 5 de noviembre no pide lo que vence después: de los
      // 20,000, 8,000 son mensualidades por venir (antes de su fecha de pago:
      // después, ese corte ya se cerró).
      expect(pagoDeTarjeta(tarjeta, gastos, const [], hoy: DateTime(2026, 11, 24))!.monto, const Dinero.pesos(12000));
      // Tras el corte del 5 de diciembre, su mensualidad ya entra al pago.
      expect(pagoDeTarjeta(tarjeta, gastos, const [], hoy: DateTime(2026, 12, 6))!.monto, const Dinero.pesos(13000));
    });

    test('al empezar a llevar la deuda, las mensualidades por venir no cuentan doble', () {
      final tarjeta = _tarjeta();
      final desde = DateTime(2026, 11, 29, 10);
      final gastos = [
        ..._compra(), // 12 de 1,000 desde el 10 de noviembre: la primera ya pasó.
        ...enCurso(yaEnDeuda: true, id: 'compra-ya-0002'),
        _compra(id: 'compra-otra-0001', cuentaId: 'otra').last,
        _compra(id: 'compra-anulada-0001').last.copyWith(estado: EstadoMovimiento.anulado),
      ];
      expect(mensualidadesQueSuman(tarjeta, gastos, desde: desde), const Dinero.pesos(11000));
      // Escribió que debe 15,000 en total: el saldo inicial se guarda sin
      // esas mensualidades y la deuda queda en lo que escribió.
      final conSaldo = tarjeta.copyWith(saldoInicial: const Dinero.pesos(-(15000 - 11000)), fechaSaldoInicial: desde);
      expect(deudaDe(conSaldo, gastos, const []), const Dinero.pesos(15000));
    });

    test('la columna Meses dice si ya estaba en la deuda y la importación lo recupera', () {
      expect(textoDeMensualidad(5, 12, yaEnDeuda: true), '5 de 12, ya en la deuda');
      expect(textoDeMensualidad(1, 3, diferido: 2, yaEnDeuda: true), '1 de 3, diferido 2, ya en la deuda');
      expect(leerMensualidad('5 de 12, Ya en la deuda'), (5, 12, 0));
      expect(leerMensualidad('1 de 3, diferido 2, ya en la deuda'), (1, 3, 2));
      expect(mensualidadYaEnDeuda('5 de 12'), isFalse);
      final csv = exportarMovimientosCsv(
        movimientos: enCurso(meses: 6, pagadas: 4, yaEnDeuda: true),
        categorias: [CategoriaVariable(id: 'casa', nombre: 'Casa', emoji: '🏠', activa: true, esNecesaria: false, presupuestoMensualCentavos: const Dinero.pesos(100))],
        cuentas: [_tarjeta()],
      );
      final r = previsualizarImportacion(
        contenidoCsv: csv,
        calculadoraCiclo: _calculadora,
        categoriasExistentes: const [],
        cuentasExistentes: [_tarjeta()],
      );
      final leidos = (r as Exito<ResultadoImportacion>).valor.movimientos;
      expect([for (final m in leidos) (m.mensualidad, m.meses, m.yaEnDeuda)], [(5, 6, true), (6, 6, true)]);
      final json = Movimiento.fromJson(leidos.first.toJson());
      expect(json, leidos.first);
      expect(json.hashCode, leidos.first.hashCode);
      expect(json == json.copyWith(yaEnDeuda: false), isFalse);
    });
  });

  group('una compra de antes de llevar la deuda (2026-11-29)', () {
    test('ya iba dentro de lo que se debía: ninguna de sus mensualidades vuelve a sumar', () {
      final tarjeta = Cuenta(
        id: 'platino',
        nombre: 'Platino',
        emoji: '💳',
        tipo: TipoCuenta.credito,
        llevaSaldo: true,
        saldoInicial: const Dinero.pesos(-20000),
        fechaSaldoInicial: DateTime(2026, 11, 20),
      );
      final ayer = DateTime(2026, 11, 19, 12);
      expect(compraAnteriorAlSaldo(tarjeta, ayer), isTrue);
      expect(compraAnteriorAlSaldo(tarjeta, DateTime(2026, 11, 21)), isFalse);
      expect(compraAnteriorAlSaldo(tarjeta.copyWith(llevaSaldo: false), ayer), isFalse);
      expect(compraAnteriorAlSaldo(tarjeta.copyWith(tipo: TipoCuenta.debito), ayer), isFalse);
      expect(compraAnteriorAlSaldo(null, ayer), isFalse);
      final compra = switch (crearCompraAMeses(
        compraId: 'compra-ayer-0001',
        fecha: ayer,
        calculadoraCiclo: _calculadora,
        total: const Dinero.pesos(12000),
        meses: 12,
        categoriaId: 'casa',
        descripcion: 'Pantalla',
        origenCaptura: OrigenCaptura.manual,
        cuentaId: 'platino',
        yaEnDeuda: compraAnteriorAlSaldo(tarjeta, ayer),
      )) {
        Exito(:final valor) => valor,
        Falla(:final mensaje) => throw StateError(mensaje),
      };
      // Como un gasto de contado de ayer: la deuda es la que se escribió.
      expect(deudaDe(tarjeta, compra, const []), const Dinero.pesos(20000));
    });
  });

  group('la deuda en el tiempo (2026-11-29)', () {
    test('una compra a meses se debe entera desde el día de la compra', () {
      final tarjeta = _tarjeta();
      final gastos = _compra(); // 12,000 a 12 meses el 10 de noviembre, 18:30.
      expect(fechaDeCompra(gastos.first), DateTime(2026, 11, 10, 18, 30));
      expect(fechaDeCompra(gastos[5]), DateTime(2026, 11, 10, 18, 30));
      final hoy = DateTime(2026, 11, 29);
      // El saldo de hoy y el de "hasta hoy" dicen lo mismo.
      expect(deudaDe(tarjeta, gastos, const [], hasta: hoy), deudaDe(tarjeta, gastos, const []));
      expect(deudaDe(tarjeta, gastos, const [], hasta: hoy), const Dinero.pesos(12000));
      // Antes de la compra no se debía nada.
      expect(deudaDe(tarjeta, gastos, const [], hasta: DateTime(2026, 11, 10, 12)), const Dinero.cero());
    });

    test('diferida: se debe desde la compra, no desde el primer pago', () {
      final gastos = _compra(meses: 3, pesos: 3000, diferido: 3);
      expect(fechaDeCompra(gastos.first), DateTime(2026, 11, 10, 18, 30));
      expect(fechaDeCompra(gastos.last), DateTime(2026, 11, 10, 18, 30));
      expect(deudaDe(_tarjeta(), gastos, const [], hasta: DateTime(2026, 11, 29)), const Dinero.pesos(3000));
    });

    test('un gasto de contado cuenta desde su fecha', () {
      final contado = _compra().first.copyWith(clientId: 'gasto-contado-0001');
      final suelto = Movimiento(
        clientId: contado.clientId,
        fecha: contado.fecha,
        cicloId: contado.cicloId,
        periodoNatural: contado.periodoNatural,
        monto: contado.monto,
        categoriaId: contado.categoriaId,
        medio: contado.medio,
        descripcion: contado.descripcion,
        estado: contado.estado,
        origenCaptura: contado.origenCaptura,
        cuentaId: 'platino',
      );
      expect(fechaDeCompra(suelto), suelto.fecha);
      expect(deudaDe(_tarjeta(), [suelto], const [], hasta: DateTime(2026, 11, 9)), const Dinero.cero());
      expect(deudaDe(_tarjeta(), [suelto], const [], hasta: DateTime(2026, 11, 11)), const Dinero.pesos(1000));
    });
  });
}
