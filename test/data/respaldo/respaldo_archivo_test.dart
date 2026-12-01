import 'dart:convert';

import 'package:app_finanzas/core/money.dart';
import 'package:app_finanzas/core/result.dart';
import 'package:app_finanzas/data/almacenamiento/archivo_texto.dart';
import 'package:app_finanzas/data/repositorios/local/almacen_local.dart';
import 'package:app_finanzas/data/respaldo/respaldo_archivo.dart';
import 'package:app_finanzas/domain/modelos/categoria.dart';
import 'package:app_finanzas/domain/modelos/cuenta.dart';
import 'package:app_finanzas/domain/modelos/estado_movimiento.dart';
import 'package:app_finanzas/domain/modelos/movimiento.dart';
import 'package:app_finanzas/domain/modelos/movimiento_cuenta.dart';
import 'package:app_finanzas/domain/modelos/perfil.dart';
import 'package:test/test.dart';

// Respaldo completo en un archivo (spec-app-finanzas-v2.md §7.4, 2026-12-01).

AlmacenLocal _vacio() => AlmacenLocal.sobre({for (final n in AlmacenLocal.nombresDeArchivo) n: ArchivoTextoMemoria()});

const _perfil = Perfil(diaCorte: 12, ingresoBaseMensual: Dinero.pesos(30000));

Movimiento _gasto(String id, {EstadoMovimiento estado = EstadoMovimiento.activo}) => Movimiento(
      clientId: id,
      fecha: DateTime(2026, 11, 20),
      cicloId: '2026-11',
      periodoNatural: '2026-11',
      monto: const Dinero.pesos(1500),
      categoriaId: 'casa',
      medio: MedioPago.tarjeta,
      descripcion: 'Pantalla',
      estado: estado,
      origenCaptura: OrigenCaptura.manual,
      cuentaId: 'platino',
      compraId: 'compra-1',
      mensualidad: 3,
      meses: 6,
      yaEnDeuda: true,
    );

Future<AlmacenLocal> _conDatos() async {
  final a = _vacio();
  await a.perfil.guardar(_perfil);
  await a.categorias.guardar(const CategoriaVariable(
    id: 'casa',
    nombre: 'Casa',
    emoji: '🏠',
    activa: true,
    esNecesaria: false,
    presupuestoMensualCentavos: Dinero.pesos(3000),
  ));
  await a.movimientos.guardar(_gasto('g1-m3'));
  await a.movimientos.guardar(_gasto('g2', estado: EstadoMovimiento.anulado));
  await a.cuentas.guardar(Cuenta(
    id: 'platino',
    nombre: 'Platino',
    emoji: '💳',
    tipo: TipoCuenta.credito,
    llevaSaldo: true,
    saldoInicial: const Dinero.pesos(-18000),
    fechaSaldoInicial: DateTime(2026, 11, 1),
    limite: const Dinero.pesos(60000),
    diaCorte: 12,
    diaPago: 1,
  ));
  await a.movimientosCuenta.guardar(MovimientoCuenta(
    clientId: 'abono-1',
    cuentaId: 'platino',
    tipo: TipoMovimientoCuenta.abono,
    entra: true,
    monto: const Dinero.pesos(5000),
    fecha: DateTime(2026, 11, 25),
  ));
  return a;
}

Future<RespaldoLeido> _leer(String texto) async => switch (await leerRespaldo(texto)) {
      Exito(:final valor) => valor,
      Falla(:final mensaje) => fail(mensaje),
    };

Future<String> _fallaDe(String texto) async => switch (await leerRespaldo(texto)) {
      Exito() => fail('debía fallar'),
      Falla(:final mensaje) => mensaje,
    };

void main() {
  test('guardar y restaurar deja cada archivo de datos idéntico', () async {
    final origen = await _conDatos();
    final texto = await generarRespaldo(origen, ahora: DateTime(2026, 12, 1, 9));
    final leido = await _leer(texto);
    expect((leido.creado, leido.gastos, leido.categorias, leido.cuentas), (DateTime(2026, 12, 1, 9), 1, 1, 3), reason: "Platino y las dos base");

    // En un dispositivo con otros datos: quedan solo los del respaldo.
    final destino = _vacio();
    await destino.archivos['objetivos.json']!.escribir('[{"basura": true}]');
    await destino.candado.escribir('pin');
    await restaurarRespaldo(destino, leido);
    for (final nombre in AlmacenLocal.nombresDeArchivo) {
      final esperado = await origen.archivos[nombre]!.leer();
      final restaurado = await destino.archivos[nombre]!.leer();
      expect(restaurado == null ? null : jsonDecode(restaurado), esperado == null ? null : jsonDecode(esperado),
          reason: nombre);
    }
    expect(await destino.candado.leer(), 'pin', reason: 'el PIN es del dispositivo');
    expect((await destino.movimientos.listarTodos()).first.yaEnDeuda, isTrue);
  });

  test('el nombre lleva la fecha y la extensión propia', () {
    expect(nombreDeRespaldo(DateTime(2026, 3, 9)), 'respaldo_mavfin_20260309.json');
  });

  test('acepta el BOM y un respaldo sin fecha', () async {
    final texto = await generarRespaldo(await _conDatos(), ahora: DateTime(2026, 12, 1));
    final sinFecha = jsonDecode(texto) as Map<String, dynamic>..remove('creado');
    expect((await _leer('﻿${jsonEncode(sinFecha)}')).creado, isNull);
  });

  test('rechaza lo que no es un respaldo, uno más nuevo o uno dañado', () async {
    final bueno = jsonDecode(await generarRespaldo(await _conDatos(), ahora: DateTime(2026, 12, 1))) as Map<String, dynamic>;
    String con(void Function(Map<String, dynamic>) cambio) {
      final copia = jsonDecode(jsonEncode(bueno)) as Map<String, dynamic>;
      cambio(copia);
      return jsonEncode(copia);
    }

    List<dynamic> gastos(Map<String, dynamic> m) => m['datos']['movimientos.json'] as List<dynamic>;

    expect(await _fallaDe('no es json'), contains('no es un respaldo'));
    expect(await _fallaDe('[]'), contains('no es un respaldo'));
    expect(await _fallaDe('Fecha,Monto\n'), contains('no es un respaldo'));
    expect(await _fallaDe(con((m) => m['app'] = 'otra')), contains('no es un respaldo'));
    expect(await _fallaDe(con((m) => m['datos'] = [])), contains('no es un respaldo'));
    expect(await _fallaDe(con((m) => m['formato'] = 2)), contains('versión más nueva'));
    expect(await _fallaDe(con((m) => m['formato'] = '1')), contains('versión más nueva'));
    expect(await _fallaDe(con((m) => (m['datos'] as Map).remove('perfil.json'))), contains('no trae tu plan'));
    expect(await _fallaDe(con((m) => m['datos']['cuentas.json'] = {'id': 'x'})), contains('dañado'));
    expect(await _fallaDe(con((m) => m['datos']['perfil.json'] = {'diaCorte': 'doce'})), contains('dañado'));
    expect(await _fallaDe(con((m) => gastos(m).first['montoCentavos'] = 'mucho')), contains('dañado'));
    expect(await _fallaDe(con((m) => gastos(m).add(gastos(m).first))), contains('repetidos'));
    expect(
      await _fallaDe(con((m) => m['datos']['ajustes_presupuesto_ciclo.json'] = [
            {'cicloId': '2026-11', 'categoriaId': 'casa', 'cuando': 'nunca'},
          ])),
      contains('dañado'),
    );
  });

  test('un archivo de datos que no viene se borra al restaurar; uno desconocido se ignora', () async {
    final texto = jsonDecode(await generarRespaldo(await _conDatos(), ahora: DateTime(2026, 12, 1))) as Map<String, dynamic>;
    (texto['datos'] as Map<String, dynamic>)
      ..remove('cuentas.json')
      ..['otro.json'] = [1, 2];
    final destino = await _conDatos();
    await restaurarRespaldo(destino, await _leer(jsonEncode(texto)));
    expect(await destino.archivos['cuentas.json']!.leer(), isNull);
    expect(destino.archivos.containsKey('otro.json'), isFalse);
  });
}
