import 'dart:convert';

import 'package:app_finanzas/core/money.dart';
import 'package:app_finanzas/data/almacenamiento/archivo_texto.dart';
import 'package:app_finanzas/data/nube/respaldo_remoto.dart';
import 'package:app_finanzas/data/nube/servicio_nube.dart';
import 'package:app_finanzas/data/repositorios/local/almacen_local.dart';
import 'package:app_finanzas/domain/modelos/cuenta.dart';
import 'package:app_finanzas/domain/modelos/estado_movimiento.dart';
import 'package:app_finanzas/domain/modelos/movimiento.dart';
import 'package:app_finanzas/domain/modelos/perfil.dart';
import 'package:app_finanzas/domain/sincronizacion/fusion.dart';
import 'package:test/test.dart';

AlmacenLocal _dispositivo() => AlmacenLocal.sobre({
      for (final nombre in AlmacenLocal.nombresDeArchivo) nombre: ArchivoTextoMemoria(),
    });

const _perfil = Perfil(diaCorte: 1, ingresoBaseMensual: Dinero.pesos(30000));

Map<String, dynamic> _mov(String clientId, [String estado = 'activo']) =>
    {'clientId': clientId, 'estado': estado};

Map<String, dynamic> _cat(String id) => {'id': id, 'nombre': id};

Future<void> _escribir(AlmacenLocal a, String archivo, List<Map<String, dynamic>> items) =>
    a.archivos[archivo]!.escribir(jsonEncode(items));

Future<List<Map<String, dynamic>>> _leer(AlmacenLocal a, String archivo) async {
  final texto = await a.archivos[archivo]!.leer();
  return texto == null ? [] : (jsonDecode(texto) as List<dynamic>).cast<Map<String, dynamic>>();
}

void main() {
  late RespaldoEnMemoria drive;

  setUp(() => drive = RespaldoEnMemoria());

  test('activar sube todo lo del dispositivo cuando no había respaldo', () async {
    final a = _dispositivo();
    await a.perfil.guardar(_perfil);
    final nube = ServicioNube(almacen: a, remoto: drive);

    final estado = await nube.estadoInicial();
    expect(estado.hayDatosLocales, isTrue);
    expect(estado.hayDatosEnNube, isFalse);
    expect(estado.hayQueElegir, isFalse);

    // Registro mínimo: la fusión solo mira la clave y el estado.
    await _escribir(a, 'movimientos.json', [_mov('m1')]);

    await nube.activar(ModoFusion.usarDispositivo);
    expect(await nube.estaActiva(), isTrue);
    expect(await nube.ultimaSincronizacion(), isNotNull);
    expect(drive.copia!['movimientos.json']!.single['clientId'], 'm1');
    expect(drive.copia!['perfil.json'], hasLength(1));
  });

  test('dispositivo nuevo: detecta el respaldo y lo restaura', () async {
    final a = _dispositivo();
    await a.perfil.guardar(_perfil);
    await _escribir(a, 'categorias.json', [_cat('c1')]);
    await ServicioNube(almacen: a, remoto: drive).activar(ModoFusion.usarDispositivo);

    final b = _dispositivo();
    final nubeB = ServicioNube(almacen: b, remoto: drive);
    expect(await nubeB.hayRespaldoEnNube(), isTrue);
    await nubeB.activar(ModoFusion.usarNube);
    expect(await b.perfil.obtener(), _perfil);
    expect((await _leer(b, 'categorias.json')).single['id'], 'c1');
  });

  // La red de seguridad de "¿esto ya va en el respaldo?": recorre
  // `AlmacenLocal.nombresDeArchivo`, así que un archivo de datos nuevo entra
  // solo — y si alguien lo agrega sin decirle a la fusión cuál es su clave,
  // esta prueba truena.
  test('cada archivo de datos de la app se respalda y se restaura idéntico', () async {
    final a = _dispositivo();
    final sembrado = <String, Object>{};
    for (final nombre in AlmacenLocal.nombresDeArchivo) {
      expect(claveDeArchivo(nombre), isNotNull, reason: '$nombre no tiene clave: no se sincronizaría');
      final registro = {
        'id': 'id-$nombre',
        'clientId': 'cid-$nombre',
        'patron': 'patron-$nombre',
        'cicloId': '2026-11',
        'categoriaId': 'c1',
        'cuando': '2026-11-01T10:00:00.000',
        'estado': 'activo',
        // Campos que la fusión no conoce: opcionales, anidados y nulos.
        'campoNuevo': {'a': 1, 'lista': [1, 'dos', null]},
        'yaEnDeuda': true,
      };
      sembrado[nombre] = nombre == 'perfil.json' ? registro : [registro];
      await a.archivos[nombre]!.escribir(jsonEncode(sembrado[nombre]));
    }
    await ServicioNube(almacen: a, remoto: drive).activar(ModoFusion.usarDispositivo);

    final b = _dispositivo();
    await ServicioNube(almacen: b, remoto: drive).activar(ModoFusion.usarNube);
    for (final nombre in AlmacenLocal.nombresDeArchivo) {
      expect(jsonDecode((await b.archivos[nombre]!.leer())!), sembrado[nombre], reason: nombre);
    }
  });

  test('lo más nuevo viaja completo: compras a meses y los datos de una tarjeta', () async {
    final a = _dispositivo();
    await a.perfil.guardar(_perfil);
    final mensualidad = Movimiento(
      clientId: 'compra-1-m4',
      fecha: DateTime(2026, 12, 12),
      cicloId: '2026-12',
      periodoNatural: '2026-12',
      monto: const Dinero.pesos(1500),
      categoriaId: 'casa',
      medio: MedioPago.tarjeta,
      descripcion: 'Pantalla',
      estado: EstadoMovimiento.activo,
      origenCaptura: OrigenCaptura.manual,
      cuentaId: 'platino',
      compraId: 'compra-1',
      mensualidad: 4,
      meses: 12,
      diferido: 2,
      yaEnDeuda: true,
    );
    final tarjeta = Cuenta(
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
    );
    await a.movimientos.guardar(mensualidad);
    await a.cuentas.guardar(tarjeta);
    await ServicioNube(almacen: a, remoto: drive).activar(ModoFusion.usarDispositivo);

    final b = _dispositivo();
    await ServicioNube(almacen: b, remoto: drive).activar(ModoFusion.usarNube);
    final restaurado = (await b.movimientos.listarTodos()).single;
    expect(restaurado.toJson(), (await a.movimientos.listarTodos()).single.toJson());
    expect((restaurado.compraId, restaurado.mensualidad, restaurado.meses, restaurado.diferido, restaurado.yaEnDeuda),
        ('compra-1', 4, 12, 2, true));
    final cuenta = (await b.cuentas.listarTodas()).firstWhere((c) => c.id == 'platino');
    expect(cuenta.toJson(), tarjeta.toJson());
  });

  test('sin permiso concedido no ofrece restaurar ni pregunta', () async {
    drive
      ..copia = {
        'perfil.json': [_perfil.toJson()],
      }
      ..acceso = false;
    final nube = ServicioNube(almacen: _dispositivo(), remoto: drive);
    expect(await nube.hayRespaldoEnNube(), isFalse);
    expect(() => nube.activar(ModoFusion.usarNube), throwsStateError);
  });

  test('con datos en ambos lados hay que elegir cómo combinar', () async {
    drive.copia = {
      'perfil.json': [_perfil.toJson()],
    };
    final a = _dispositivo();
    await a.perfil.guardar(_perfil);
    final estado = await ServicioNube(almacen: a, remoto: drive).estadoInicial();
    expect(estado.hayQueElegir, isTrue);
  });

  test('una anulación y un borrado viajan al otro dispositivo sin revivir', () async {
    final a = _dispositivo();
    await _escribir(a, 'movimientos.json', [_mov('m1'), _mov('m2')]);
    await _escribir(a, 'categorias.json', [_cat('c1'), _cat('c2')]);
    final nubeA = ServicioNube(almacen: a, remoto: drive);
    await nubeA.activar(ModoFusion.usarDispositivo);

    final b = _dispositivo();
    final nubeB = ServicioNube(almacen: b, remoto: drive);
    await nubeB.activar(ModoFusion.usarNube);

    // En A: se anula m1 y se borra la categoría c2.
    await _escribir(a, 'movimientos.json', [_mov('m1', 'anulado'), _mov('m2')]);
    await _escribir(a, 'categorias.json', [_cat('c1')]);
    // A solo sube: en A no cambia nada, no hay que volver a pintar.
    expect(await nubeA.sincronizarSiActiva(), isFalse);

    await nubeB.sincronizarAhora();
    final movsB = await _leer(b, 'movimientos.json');
    expect(movsB.firstWhere((m) => m['clientId'] == 'm1')['estado'], 'anulado');
    expect((await _leer(b, 'categorias.json')).map((c) => c['id']), ['c1']);

    // B vuelve a sincronizar: c2 no revive en la copia.
    await nubeB.sincronizarAhora();
    expect(drive.copia!['categorias.json']!.map((c) => c['id']), ['c1']);
  });

  test('sin cambios no vuelve a subir la copia', () async {
    final a = _dispositivo();
    await _escribir(a, 'movimientos.json', [_mov('m1')]);
    final nube = ServicioNube(almacen: a, remoto: drive);
    await nube.activar(ModoFusion.usarDispositivo);
    final subidas = drive.subidas;
    await nube.sincronizarAhora();
    expect(drive.subidas, subidas);
  });

  test('avisa que hay que volver a pintar solo si llegó algo de la copia', () async {
    final a = _dispositivo();
    await _escribir(a, 'movimientos.json', [_mov('m1')]);
    final nubeA = ServicioNube(almacen: a, remoto: drive);
    await nubeA.activar(ModoFusion.usarDispositivo);
    final b = _dispositivo();
    final nubeB = ServicioNube(almacen: b, remoto: drive);
    await nubeB.activar(ModoFusion.usarNube);

    expect(await nubeB.sincronizarSiActiva(), isFalse);
    await _escribir(a, 'movimientos.json', [_mov('m1'), _mov('m2')]);
    expect(await nubeA.sincronizarSiActiva(), isFalse);
    expect(await nubeB.sincronizarSiActiva(), isTrue);
    expect((await _leer(b, 'movimientos.json')).map((m) => m['clientId']), unorderedEquals(['m1', 'm2']));
    expect(await nubeB.sincronizarSiActiva(), isFalse);
  });

  test('la sincronización de rutina no hace nada si está inactiva o sin permiso, y nunca lanza', () async {
    final a = _dispositivo();
    final nube = ServicioNube(almacen: a, remoto: drive);
    expect(await nube.sincronizarSiActiva(), isFalse);

    await nube.activar(ModoFusion.usarDispositivo);
    drive.acceso = false;
    expect(await nube.sincronizarSiActiva(), isFalse);

    await a.estadoNube.escribir('no es json');
    expect(await nube.sincronizarSiActiva(), isFalse);
  });

  test('pausar conserva la copia; borrarla la quita y desactiva', () async {
    final a = _dispositivo();
    await _escribir(a, 'movimientos.json', [_mov('m1')]);
    final nube = ServicioNube(almacen: a, remoto: drive);
    await nube.activar(ModoFusion.usarDispositivo);

    await nube.desactivar();
    expect(await nube.estaActiva(), isFalse);
    expect(drive.copia, isNotNull);

    await nube.activar(ModoFusion.combinar);
    await nube.borrarCopiaEnNube();
    expect(drive.copia, isNull);
    expect(await nube.estaActiva(), isFalse);
    expect(await nube.ultimaSincronizacion(), isNull);
  });

  test('tras marcarReemplazo, lo eliminado no revive y la copia queda igual al dispositivo', () async {
    final a = _dispositivo();
    await _escribir(a, 'movimientos.json', [_mov('m1'), _mov('m2')]);
    await _escribir(a, 'categorias.json', [_cat('c1'), _cat('c2')]);
    final nube = ServicioNube(almacen: a, remoto: drive);
    await nube.activar(ModoFusion.usarDispositivo);

    expect(await nube.pedirAcceso(), isTrue);
    await nube.marcarReemplazo();
    await _escribir(a, 'movimientos.json', [_mov('m2')]);
    await _escribir(a, 'categorias.json', [_cat('c2')]);
    expect(await nube.sincronizarSiActiva(), isFalse);

    expect(drive.copia!['movimientos.json'], [_mov('m2')]);
    expect(drive.copia!['categorias.json'], [_cat('c2')]);

    // La sincronización normal siguiente tampoco los trae de vuelta.
    await nube.sincronizarSiActiva();
    expect(await _leer(a, 'movimientos.json'), [_mov('m2')]);
    expect(await _leer(a, 'categorias.json'), [_cat('c2')]);
    expect(drive.copia!['movimientos.json'], [_mov('m2')]);
  });

  test('sin red, el reemplazo queda pendiente para la siguiente sincronización', () async {
    final a = _dispositivo();
    await _escribir(a, 'movimientos.json', [_mov('m1'), _mov('m2')]);
    final nube = ServicioNube(almacen: a, remoto: drive);
    await nube.activar(ModoFusion.usarDispositivo);

    await nube.marcarReemplazo();
    await _escribir(a, 'movimientos.json', [_mov('m2')]);
    drive.acceso = false;
    expect(await nube.sincronizarSiActiva(), isFalse);

    drive.acceso = true;
    expect(await nube.sincronizarSiActiva(), isFalse);
    expect(await _leer(a, 'movimientos.json'), [_mov('m2')]);
    expect(drive.copia!['movimientos.json'], [_mov('m2')]);
  });

  test('desactivar olvida un reemplazo pendiente', () async {
    final a = _dispositivo();
    await _escribir(a, 'movimientos.json', [_mov('m1')]);
    final nube = ServicioNube(almacen: a, remoto: drive);
    await nube.activar(ModoFusion.usarDispositivo);
    await nube.marcarReemplazo();
    await nube.desactivar();
    await _escribir(a, 'movimientos.json', const []);
    await nube.activar(ModoFusion.combinar);
    expect(await _leer(a, 'movimientos.json'), [_mov('m1')]);
  });
}
