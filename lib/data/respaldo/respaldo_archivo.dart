import 'dart:convert';

import '../../core/result.dart';
import '../../domain/modelos/estado_movimiento.dart';
import '../../domain/sincronizacion/fusion.dart';
import '../almacenamiento/archivo_texto.dart';
import '../repositorios/local/almacen_local.dart';

/// Respaldo completo en un archivo (spec-app-finanzas-v2.md §7.4,
/// 2026-12-01): la misma copia que sube el respaldo en Drive (§4.2.1),
/// pero en un archivo que el usuario guarda donde quiera. Lleva **todos**
/// los archivos de datos tal cual ([AlmacenLocal.nombresDeArchivo]), así
/// que lo que se agregue a un modelo viaja sin tocar nada aquí. No lleva lo
/// del dispositivo: PIN, clave de IA, apariencia ni fotos de tickets.
///
/// No importa Flutter, para probarse con `dart test`.

/// Marca del archivo, para no restaurar cualquier JSON.
const marcaRespaldo = 'MAVfin respaldo';

/// Versión del formato. Uno más nuevo que esta no se restaura: podría
/// traer datos que esta versión de la app no entiende y perderlos.
const formatoRespaldo = 1;

/// Extensión del archivo: JSON, que el selector de archivos de iPhone y
/// Android ya conoce (una propia pediría declarar su tipo en cada
/// plataforma). La marca [marcaRespaldo] es la que dice que es nuestro.
const extensionRespaldo = 'json';

/// Nombre sugerido: `respaldo_mavfin_20261201.json`.
String nombreDeRespaldo(DateTime fecha) {
  String dos(int n) => n.toString().padLeft(2, '0');
  return 'respaldo_mavfin_${fecha.year}${dos(fecha.month)}${dos(fecha.day)}.$extensionRespaldo';
}

/// Arma el respaldo de todo lo que hay en [almacen].
Future<String> generarRespaldo(AlmacenLocal almacen, {required DateTime ahora}) async {
  final datos = <String, Object?>{};
  for (final nombre in AlmacenLocal.nombresDeArchivo) {
    final texto = await almacen.archivos[nombre]!.leer();
    if (texto == null || texto.trim().isEmpty) continue;
    datos[nombre] = jsonDecode(texto);
  }
  return const JsonEncoder.withIndent(' ').convert({
    'app': marcaRespaldo,
    'formato': formatoRespaldo,
    'creado': ahora.toIso8601String(),
    'datos': datos,
  });
}

/// Un respaldo ya leído y revisado, listo para [restaurarRespaldo].
final class RespaldoLeido {
  /// Cuándo se guardó; `null` si el archivo no lo dice.
  final DateTime? creado;

  /// El texto de cada archivo de datos, como se va a escribir.
  final Map<String, String> archivos;

  /// Para que el usuario sepa qué está por restaurar.
  final int gastos;
  final int categorias;
  final int cuentas;

  const RespaldoLeido({
    required this.creado,
    required this.archivos,
    required this.gastos,
    required this.categorias,
    required this.cuentas,
  });
}

/// Lee y revisa un respaldo **sin escribir nada**: cada registro se lee con
/// los mismos repositorios de la app, sobre una copia en memoria. Si algo no
/// se entiende, falla entero: restaurar a medias dejaría datos que no
/// cuadran.
Future<Resultado<RespaldoLeido>> leerRespaldo(String texto) async {
  const noEs = Falla<RespaldoLeido>('Ese archivo no es un respaldo de MAVfin.');
  final Object? raiz;
  try {
    raiz = jsonDecode(texto.startsWith('﻿') ? texto.substring(1) : texto);
  } on FormatException {
    return noEs;
  }
  if (raiz is! Map<String, dynamic> || raiz['app'] != marcaRespaldo) return noEs;
  final formato = raiz['formato'];
  if (formato is! int || formato > formatoRespaldo) {
    return const Falla('Ese respaldo es de una versión más nueva de la app. Actualízala y vuelve a intentarlo.');
  }
  final datos = raiz['datos'];
  if (datos is! Map<String, dynamic>) return noEs;
  if (datos['perfil.json'] is! Map<String, dynamic>) {
    return const Falla('Ese respaldo no trae tu plan (ciclo e ingreso): no se puede restaurar.');
  }

  final archivos = <String, String>{};
  for (final nombre in AlmacenLocal.nombresDeArchivo) {
    final valor = datos[nombre];
    if (valor == null) continue;
    final esPerfil = nombre == 'perfil.json';
    if (esPerfil ? valor is! Map : valor is! List) return const Falla('El respaldo está dañado.');
    archivos[nombre] = jsonEncode(valor);
  }

  // Una copia en memoria: si los repositorios la leen, la app también.
  final prueba = AlmacenLocal.sobre({
    for (final nombre in AlmacenLocal.nombresDeArchivo) nombre: ArchivoTextoMemoria(archivos[nombre]),
  });
  try {
    for (final nombre in archivos.keys) {
      if (nombre == 'perfil.json') continue;
      final clave = claveDeArchivo(nombre)!;
      final claves = [for (final m in (jsonDecode(archivos[nombre]!) as List<dynamic>)) clave(m as Map<String, dynamic>)];
      if (claves.toSet().length != claves.length) return const Falla('El respaldo está dañado: trae registros repetidos.');
    }
    await prueba.perfil.obtener();
    final gastos = await prueba.movimientos.listarTodos();
    final categorias = await prueba.categorias.listarTodas();
    final cuentas = await prueba.cuentas.listarTodas();
    await prueba.reglasAprendidas.listarTodas();
    await prueba.ciclos.listarTodos();
    await prueba.ingresosExtra.listarTodos();
    await prueba.movimientosCuenta.listarTodos();
    await prueba.objetivos.listarTodos();
    await prueba.categoriasIngreso.listarTodas();
    final ciclosConAjustes = {
      for (final a in (jsonDecode(archivos['ajustes_presupuesto_ciclo.json'] ?? '[]') as List<dynamic>))
        a['cicloId'] as String,
    };
    for (final ciclo in ciclosConAjustes) {
      await prueba.ajustesPresupuestoCiclo.listarPorCiclo(ciclo);
    }
    final creado = raiz['creado'];
    return Exito(RespaldoLeido(
      creado: creado is String ? DateTime.tryParse(creado) : null,
      archivos: archivos,
      gastos: gastos.where((g) => g.estado == EstadoMovimiento.activo).length,
      categorias: categorias.where((c) => c.activa).length,
      cuentas: cuentas.where((c) => c.activa).length,
    ));
  } catch (_) {
    return const Falla('El respaldo está dañado: no se puede restaurar.');
  }
}

/// Deja [almacen] igual al [respaldo]: lo que no venga en él se borra. No
/// toca el PIN, la clave de IA ni el estado del respaldo en Drive; quien
/// llama marca el reemplazo en Drive (`ServicioNube.marcarReemplazo`) para
/// que la siguiente sincronización no reviva lo que había.
Future<void> restaurarRespaldo(AlmacenLocal almacen, RespaldoLeido respaldo) async {
  for (final nombre in AlmacenLocal.nombresDeArchivo) {
    final texto = respaldo.archivos[nombre];
    final archivo = almacen.archivos[nombre]!;
    if (texto == null) {
      await archivo.borrar();
    } else {
      await archivo.escribir(texto);
    }
  }
}
