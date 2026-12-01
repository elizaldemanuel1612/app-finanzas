import 'package:app_finanzas/domain/importacion/mapeo_columnas.dart';
import 'package:test/test.dart';

void main() {
  test('detecta las cinco columnas por su nombre exacto', () {
    final mapeo = detectarColumnas(
      ['Fecha', 'Categoría', 'Descripción', 'Monto', 'Medio de pago'],
    );
    expect(mapeo[CampoImportado.fecha], 0);
    expect(mapeo[CampoImportado.categoria], 1);
    expect(mapeo[CampoImportado.descripcion], 2);
    expect(mapeo[CampoImportado.monto], 3);
    expect(mapeo[CampoImportado.medio], 4);
    expect(mapeo.esImportable, isTrue);
  });

  test('detecta alias en cualquier orden, mayúsculas y acentos', () {
    final mapeo = detectarColumnas(['IMPORTE', 'fec', 'rubro', 'concepto', 'forma de pago']);
    expect(mapeo[CampoImportado.monto], 0);
    expect(mapeo[CampoImportado.fecha], 1);
    expect(mapeo[CampoImportado.categoria], 2);
    expect(mapeo[CampoImportado.descripcion], 3);
    expect(mapeo[CampoImportado.medio], 4);
  });

  test('sin columna de fecha, no es importable aunque haya monto', () {
    final mapeo = detectarColumnas(['total', 'concepto']);
    expect(mapeo[CampoImportado.fecha], isNull);
    expect(mapeo.esImportable, isFalse);
  });

  test('sin columna de monto, no es importable aunque haya fecha', () {
    final mapeo = detectarColumnas(['fecha', 'concepto']);
    expect(mapeo[CampoImportado.monto], isNull);
    expect(mapeo.esImportable, isFalse);
  });

  test('categoría, descripción y medio son opcionales', () {
    final mapeo = detectarColumnas(['fecha', 'total']);
    expect(mapeo.esImportable, isTrue);
    expect(mapeo[CampoImportado.categoria], isNull);
    expect(mapeo[CampoImportado.descripcion], isNull);
    expect(mapeo[CampoImportado.medio], isNull);
  });

  test('encabezados sin ningún alias no matchean nada', () {
    final mapeo = detectarColumnas(['columna x', 'columna y']);
    expect(mapeo.indicePorCampo, isEmpty);
  });

  test('si dos columnas calzan con el mismo campo, gana la primera', () {
    final mapeo = detectarColumnas(['fecha', 'date']);
    expect(mapeo[CampoImportado.fecha], 0);
  });

  test('detecta las columnas de la exportación completa', () {
    final mapeo = detectarColumnas([
      'Fecha', 'Monto', 'Categoría', 'Emoji', 'Presupuesto', 'Tipo', 'Día de cobro',
      'Necesaria', 'Activa', 'Descripción', 'Medio de pago', 'Cuenta', 'Estado', 'Cómo se registró', 'ID', 'Meses',
      'Tipo de cuenta', 'Saldo inicial', 'Saldo desde', 'Límite de crédito', 'Día de corte', 'Día de pago',
      'Cuenta activa',
    ]);
    expect(mapeo.indicePorCampo, {
      CampoImportado.fecha: 0,
      CampoImportado.monto: 1,
      CampoImportado.categoria: 2,
      CampoImportado.emoji: 3,
      CampoImportado.presupuesto: 4,
      CampoImportado.tipo: 5,
      CampoImportado.diaDeCobro: 6,
      CampoImportado.necesaria: 7,
      CampoImportado.activa: 8,
      CampoImportado.descripcion: 9,
      CampoImportado.medio: 10,
      CampoImportado.cuenta: 11,
      CampoImportado.estado: 12,
      CampoImportado.origen: 13,
      CampoImportado.id: 14,
      CampoImportado.meses: 15,
      CampoImportado.tipoCuenta: 16,
      CampoImportado.saldoInicial: 17,
      CampoImportado.saldoDesde: 18,
      CampoImportado.limite: 19,
      CampoImportado.diaDeCorte: 20,
      CampoImportado.diaDePago: 21,
      CampoImportado.cuentaActiva: 22,
    });
  });

  test('"id" solo cuenta como encabezado completo', () {
    expect(detectarColumnas(['Fecha', 'Monto', 'Válido'])[CampoImportado.id], isNull);
    expect(detectarColumnas(['ClientId'])[CampoImportado.id], 0);
  });

  test('una columna no se usa para dos campos', () {
    final mapeo = detectarColumnas(['Emoji de categoría', 'Categoría']);
    expect(mapeo[CampoImportado.emoji], 0);
    expect(mapeo[CampoImportado.categoria], 1);
  });

  test('"Origen de captura" de exportaciones anteriores se reconoce', () {
    expect(detectarColumnas(['Origen de captura'])[CampoImportado.origen], 0);
  });
}
