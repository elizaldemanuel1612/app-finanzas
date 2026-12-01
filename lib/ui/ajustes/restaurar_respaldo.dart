import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/result.dart';
import '../../data/nube/errores_respaldo.dart';
import '../../data/nube/servicio_nube.dart';
import '../../data/repositorios/local/almacen_local.dart';
import '../../data/respaldo/respaldo_archivo.dart';
import '../../plataforma/elegir_archivo.dart';
import '../comun/formato_fecha.dart';
import '../comun/tema.dart';

/// "Restaurar desde un archivo" (spec-app-finanzas-v2.md §7.4,
/// 2026-12-01), igual desde Ajustes que al entrar por primera vez: elige
/// el archivo, dice qué trae, pide confirmación y deja el dispositivo igual
/// al respaldo. Regresa `true` si se restauró.
///
/// Con el respaldo en Drive activo, el permiso se pide **desde el toque de
/// confirmar** (en la web la ventana de Google solo se abre así) y la copia
/// de Drive se reemplaza: si no, la siguiente sincronización reviviría lo
/// que se quitó. Sin permiso no se toca nada.
Future<bool> restaurarDesdeArchivo(
  BuildContext context, {
  required AlmacenLocal almacen,
  ServicioNube? nube,

  /// Al entrar por primera vez no hay nada que perder: el aviso cambia.
  bool dispositivoVacio = false,
}) async {
  final mensajero = ScaffoldMessenger.of(context);
  void avisar(String texto) =>
      mensajero.showSnackBar(SnackBar(content: Text(texto), duration: const Duration(seconds: 8)));

  final archivo = await elegirArchivo(extensiones: [extensionRespaldo]);
  if (archivo == null) return false;
  final String texto;
  try {
    texto = utf8.decode(archivo.bytes);
  } catch (_) {
    avisar('No pude leer ese archivo.');
    return false;
  }
  final respaldo = switch (await leerRespaldo(texto)) {
    Exito(:final valor) => valor,
    Falla(:final mensaje) => () {
        avisar(mensaje);
        return null;
      }(),
  };
  if (respaldo == null || !context.mounted) return false;

  final nubeActiva = nube != null && await nube.estaActiva();
  if (!context.mounted) return false;
  Future<Object?> acceso = Future.value();
  final creado = respaldo.creado;
  final confirmado = await showDialog<bool>(
    context: context,
    builder: (contexto) => AlertDialog(
      title: const Text('¿Restaurar este respaldo?'),
      content: Text(
        '${creado == null ? 'Este respaldo' : 'El respaldo del ${fechaCorta(creado)} ${creado.year}'} trae '
        '${respaldo.gastos} ${respaldo.gastos == 1 ? 'gasto' : 'gastos'}, '
        '${respaldo.categorias} ${respaldo.categorias == 1 ? 'categoría' : 'categorías'} y '
        '${respaldo.cuentas} ${respaldo.cuentas == 1 ? 'cuenta' : 'cuentas'}, con tus ingresos, '
        'objetivos y ciclos.'
        '${dispositivoVacio ? '' : ' Todo lo que tienes ahora en este dispositivo se reemplaza por él'
            '${nubeActiva ? ', también tu copia en Google Drive' : ''}. Esto no se puede deshacer.'}',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(contexto, false), child: const Text('Cancelar')),
        TextButton(
          style: dispositivoVacio ? null : TextButton.styleFrom(foregroundColor: ColoresApp.actual.peligroTexto),
          onPressed: () {
            if (nubeActiva) {
              acceso = nube.pedirAcceso().then<Object?>(
                    (concedido) => concedido ? null : StateError('Sin permiso para el respaldo.'),
                    onError: (Object e) => e,
                  );
            }
            Navigator.pop(contexto, true);
          },
          child: Text(dispositivoVacio ? 'Restaurar' : 'Sí, reemplazar'),
        ),
      ],
    ),
  );
  if (confirmado != true) return false;

  try {
    final error = await acceso;
    if (error != null) throw error;
    if (nubeActiva) await nube.marcarReemplazo();
    await restaurarRespaldo(almacen, respaldo);
  } catch (e) {
    avisar('No se restauró nada. ${describirErrorRespaldo(e)}');
    return false;
  }
  // Sin red, el reemplazo queda pendiente para la siguiente.
  if (nubeActiva) await nube.sincronizarSiActiva();
  avisar('Listo: tus datos quedaron como en el respaldo.');
  return true;
}
