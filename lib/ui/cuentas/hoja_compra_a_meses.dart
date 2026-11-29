import 'package:flutter/material.dart';

import '../../data/repositorios/anular_gasto.dart';
import '../../data/repositorios/ciclo_repositorio.dart';
import '../../data/repositorios/movimiento_repositorio.dart';
import '../../domain/cuentas/compra_a_meses.dart';
import '../comun/asegurar_ciclo_abierto.dart';
import '../comun/formato_dinero.dart';
import '../comun/formato_fecha.dart';
import '../comun/hoja.dart';
import '../comun/tema.dart';

/// "5 dic", con el año si no es el de [hoy].
String _dia(DateTime f, DateTime hoy) => f.year == hoy.year ? fechaCorta(f) : '${fechaCorta(f)} ${f.year}';

/// El detalle de una compra a meses (spec-app-finanzas-v2.md §7.3.1,
/// 2026-11-29), con **Eliminar esta compra**: las diferidas y las que ya se
/// traían pueden no tener ninguna mensualidad en el ciclo que corre, y
/// desde Gastos no se alcanzan. Regresa `true` si se eliminó.
Future<bool> mostrarHojaCompraAMeses(
  BuildContext context, {
  required CompraAMeses compra,
  required String nombreCuenta,
  required MovimientoRepositorio movimientoRepositorio,

  /// ¿La tarjeta lleva lo que se debe? Para decir qué pasa con la deuda.
  bool llevaSaldo = true,

  /// Para no tocar mensualidades de ciclos ya cerrados sin reabrirlos
  /// (regla #6).
  CicloRepositorio? cicloRepositorio,
  DateTime? hoy,
}) async {
  final eliminada = await mostrarHoja<bool>(
    context,
    builder: (_) => _HojaCompra(
      compra: compra,
      nombreCuenta: nombreCuenta,
      movimientoRepositorio: movimientoRepositorio,
      llevaSaldo: llevaSaldo,
      cicloRepositorio: cicloRepositorio,
      hoy: hoy ?? DateTime.now(),
    ),
  );
  return eliminada == true;
}

class _HojaCompra extends StatelessWidget {
  final CompraAMeses compra;
  final String nombreCuenta;
  final MovimientoRepositorio movimientoRepositorio;
  final bool llevaSaldo;
  final CicloRepositorio? cicloRepositorio;
  final DateTime hoy;

  const _HojaCompra({
    required this.compra,
    required this.nombreCuenta,
    required this.movimientoRepositorio,
    required this.llevaSaldo,
    required this.cicloRepositorio,
    required this.hoy,
  });

  Future<void> _eliminar(BuildContext context) async {
    final c = compra;
    final si = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('¿Eliminar esta compra?'),
        content: Text(
          'Se quitan todas sus mensualidades de tus gastos y de tu presupuesto'
          '${!llevaSaldo ? '.' : c.yaEnDeuda ? '. Lo que debes en $nombreCuenta no cambia: ajústalo si hace falta.' : ', y dejan de contar en lo que debes en $nombreCuenta.'}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(contexto, false), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(contexto, true),
            style: TextButton.styleFrom(foregroundColor: ColoresApp.actual.peligroTexto),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (si != true) return;
    final mensualidades = mensualidadesDe(c.compraId, await movimientoRepositorio.listarTodos());
    if (mensualidades.isEmpty || !context.mounted) return;
    final ciclos = cicloRepositorio;
    // Las mensualidades que ya pasaron pueden estar en ciclos cerrados.
    if (ciclos != null &&
        !await asegurarCiclosAbiertosDe(
          context,
          mensualidades.first,
          movimientoRepositorio: movimientoRepositorio,
          cicloRepositorio: ciclos,
        )) {
      return;
    }
    await anularGasto(movimientoRepositorio, mensualidades.first);
    if (context.mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final textos = Theme.of(context).textTheme;
    final c = compra;
    final proximo = c.proximoPago;
    final datos = <(String, String)>[
      ('Tarjeta', nombreCuenta),
      ('Compra', enPesos(c.total)),
      if (c.unSoloPago) ('Un solo pago', _dia(c.ultimoPago, hoy)) else ...[
        ('Mensualidad', enPesos(c.mensualidad)),
        ('Van', '${c.pagadas} de ${c.meses}'),
        ('Llevas pagado', enPesos(c.pagado)),
        ('Te falta', enPesos(c.falta)),
        if (proximo != null) (c.porEmpezar ? 'Primer pago' : 'Próximo pago', _dia(proximo, hoy)),
        ('Terminas de pagar', mesEnPalabras(c.ultimoPago, hoy: hoy)),
      ],
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(c.descripcion.isEmpty ? 'Compra a meses' : c.descripcion, style: textos.seccion),
          const SizedBox(height: 12),
          for (final (etiqueta, valor) in datos)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(child: Text(etiqueta, style: textos.cuerpo)),
                  Text(valor, style: textos.cuerpoFuerte),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Text(
            c.yaEnDeuda
                ? 'Ya estaba contada en lo que debes de esta tarjeta cuando la agregaste.'
                : 'Lo que te falta ya cuenta en lo que debes; cada corte solo te pide su mensualidad.',
            style: textos.etiqueta,
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () => _eliminar(context),
            style: TextButton.styleFrom(foregroundColor: ColoresApp.actual.peligroTexto),
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('Eliminar esta compra'),
          ),
        ],
      ),
    );
  }
}
