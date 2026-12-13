import '../../core/ciclo.dart';
import '../../core/result.dart';
import '../modelos/movimiento.dart';

/// Un gasto no puede ocurrir en el futuro. Compara por día calendario, no
/// por instante: capturar hoy a las 23:00 cuando "ahora" son las 10:00 es
/// válido. El calendario de captura ya vuelve esto inalcanzable
/// (`lastDate: hoy`); esta función es el respaldo comprobable.
Resultado<void> validarFechaCaptura(DateTime fecha, {required DateTime ahora}) {
  final dia = DateTime(fecha.year, fecha.month, fecha.day);
  final hoy = DateTime(ahora.year, ahora.month, ahora.day);
  if (dia.isAfter(hoy)) {
    return const Falla('La fecha de un gasto no puede ser futura.');
  }
  return const Exito(null);
}

/// Regla no negociable #5 aplicada a la edición: cambiar la fecha de un
/// movimiento sigue siendo una edición mientras no salte de ciclo. Si
/// [nuevaFecha] cae en otro ciclo, no es una edición sino otro movimiento y
/// se rechaza. En el caso válido recalcula [Movimiento.periodoNatural]
/// (regla #7: los dos ejes) y conserva el `cicloId` intacto — dentro de un
/// mismo ciclo el periodo natural sí puede cambiar (ej. ciclo 12 jul–11 ago:
/// mover un gasto del 20 jul al 5 ago mantiene `cicloId` "2026-07" pero pasa
/// de periodoNatural "2026-07" a "2026-08").
Resultado<Movimiento> editarFechaMovimiento({
  required Movimiento movimiento,
  required DateTime nuevaFecha,
  required CalculadoraCiclo calculadoraCiclo,
}) {
  final cicloPropuesto = calculadoraCiclo.calcularPara(nuevaFecha).id;
  if (cicloPropuesto != movimiento.cicloId) {
    return Falla(
      'Esa fecha pertenece al ciclo $cicloPropuesto, pero este movimiento es '
      'del ciclo ${movimiento.cicloId}. Bórralo y vuelve a capturarlo con la '
      'fecha correcta.',
    );
  }
  return Exito(movimiento.copyWith(
    fecha: nuevaFecha,
    periodoNatural: periodoNatural(nuevaFecha),
  ));
}

/// Cambiar un gasto a una fecha de **otro ciclo** (2026-12-13): como la
/// regla #5 no deja recalcular el `cicloId`, no es una edición sino otro
/// movimiento — el que da esta función, con [nuevoClientId], el ciclo y el
/// periodo natural de [nuevaFecha] y todo lo demás igual. Quien lo usa
/// anula el original (regla #3) y guarda este; así el usuario solo cambia
/// la fecha. Una mensualidad de compra a meses no se mueve sola (su fecha
/// la fija la compra), y la fecha no puede ser futura.
Resultado<Movimiento> moverAOtroCiclo({
  required Movimiento movimiento,
  required DateTime nuevaFecha,
  required CalculadoraCiclo calculadoraCiclo,
  required String nuevoClientId,
  required DateTime ahora,
}) {
  if (movimiento.esAMeses) {
    return const Falla('La fecha de una mensualidad la fija su compra a meses.');
  }
  final futura = validarFechaCaptura(nuevaFecha, ahora: ahora);
  if (futura case Falla(:final mensaje)) return Falla(mensaje);
  final m = movimiento;
  return Exito(Movimiento(
    clientId: nuevoClientId,
    fecha: nuevaFecha,
    cicloId: calculadoraCiclo.calcularPara(nuevaFecha).id,
    periodoNatural: periodoNatural(nuevaFecha),
    monto: m.monto,
    categoriaId: m.categoriaId,
    medio: m.medio,
    descripcion: m.descripcion,
    estado: m.estado,
    origenCaptura: m.origenCaptura,
    ticketId: m.ticketId,
    fotoUrl: m.fotoUrl,
    clasificadoPorIA: m.clasificadoPorIA,
    confianzaIA: m.confianzaIA,
    granularidad: m.granularidad,
    idOrigen: m.idOrigen,
    cuentaId: m.cuentaId,
    yaEnDeuda: m.yaEnDeuda,
  ));
}
