import '../../core/ciclo.dart';
import '../../core/money.dart';
import '../../core/result.dart';
import '../modelos/cuenta.dart';
import '../modelos/estado_movimiento.dart';
import '../modelos/movimiento.dart';
import '../reglas/creacion_movimiento.dart';

// Compras a meses sin intereses (spec-app-finanzas-v2.md §7.3.1,
// 2026-11-16): una compra a N meses son N gastos, uno por mensualidad, cada
// uno en el ciclo de su fecha. Así el presupuesto de cada ciclo y el pago
// de cada corte de la tarjeta cargan solo su mensualidad.

/// Los plazos que se ofrecen al registrar.
const plazosAMeses = [3, 6, 9, 12, 18, 24];

/// Lo más que se acepta (también al importar).
const maxMeses = 48;

/// "Compra hoy y empieza a pagar en N meses" (2026-11-27): las
/// promociones de pago diferido de las tarjetas y tiendas departamentales.
/// La primera mensualidad (o el único pago) llega N meses después de la
/// compra; mientras, no se paga nada de ella, pero ya es deuda.
const plazosDiferidos = [2, 3, 4, 6];

/// Lo más que se acepta diferir.
const maxDiferido = 12;

/// El total entre [meses]: al centavo hacia abajo, y lo que sobra en la
/// primera. Siempre suma el total exacto.
List<Dinero> repartirEnMensualidades(Dinero total, int meses) {
  final base = total.centavos ~/ meses;
  final resto = total.centavos - base * meses;
  return [for (var i = 0; i < meses; i++) Dinero(i == 0 ? base + resto : base)];
}

/// La fecha de la mensualidad [numero] (1 = el día de la compra): un mes
/// después por cada una, mismo día y hora; en meses más cortos, el último.
DateTime fechaDeMensualidad(DateTime compra, int numero) {
  final mes = compra.month + numero - 1;
  final ultimo = DateTime(compra.year, mes + 1, 0).day;
  return DateTime(
    compra.year,
    mes,
    compra.day < ultimo ? compra.day : ultimo,
    compra.hour,
    compra.minute,
    compra.second,
  );
}

/// El `clientId` de la mensualidad [numero]: estable, para que reimportar
/// o reintentar no duplique (regla #2).
String clientIdDeMensualidad(String compraId, int numero) => '$compraId-m$numero';

/// Las [meses] mensualidades de una compra de [total], listas para guardar.
/// Cada una pasa por `crearMovimiento` (reglas #1, #2, #5, #18).
///
/// [yaEnDeuda]: la compra es de antes de que la tarjeta empezara a llevar
/// lo que se debe, así que ya iba dentro de ese saldo (ver
/// [compraAnteriorAlSaldo]).
///
/// Con [diferido] (> 0) la primera llega [diferido] meses después de
/// [fecha], y cada mensualidad cuenta en el ciclo en que se paga. Diferida,
/// puede ser de un solo pago ([meses] = 1): "paga en 3 meses".
Resultado<List<Movimiento>> crearCompraAMeses({
  required String compraId,
  required DateTime fecha,
  required CalculadoraCiclo calculadoraCiclo,
  required Dinero total,
  required int meses,
  required String categoriaId,
  required String descripcion,
  required OrigenCaptura origenCaptura,
  required String? cuentaId,
  int diferido = 0,
  bool yaEnDeuda = false,
}) {
  if (diferido < 0 || diferido > maxDiferido) return Falla('El primer pago se puede diferir hasta $maxDiferido meses.');
  final minimo = diferido > 0 ? 1 : 2;
  if (meses < minimo || meses > maxMeses) return Falla('Una compra a meses va de $minimo a $maxMeses meses.');
  if (total.centavos < meses) return Falla('El monto es muy chico para dividirlo en $meses meses.');
  final montos = repartirEnMensualidades(total, meses);
  final lista = <Movimiento>[];
  for (var n = 1; n <= meses; n++) {
    final creado = crearMovimiento(
      clientId: clientIdDeMensualidad(compraId, n),
      fecha: fechaDeMensualidad(fecha, diferido + n),
      calculadoraCiclo: calculadoraCiclo,
      monto: montos[n - 1],
      categoriaId: categoriaId,
      medio: MedioPago.tarjeta,
      descripcion: descripcion,
      origenCaptura: origenCaptura,
    );
    switch (creado) {
      case Falla(:final mensaje):
        return Falla(mensaje);
      case Exito(:final valor):
        lista.add(valor.copyWith(
          cuentaId: cuentaId,
          compraId: compraId,
          mensualidad: n,
          meses: meses,
          diferido: diferido > 0 ? diferido : null,
          yaEnDeuda: yaEnDeuda,
        ));
    }
  }
  return Exito(lista);
}

/// Una compra a meses **que ya se traía** (spec §7.3.1, 2026-11-29): quien
/// empieza a usar la app ya va a medio pagar. Se registra con lo que dice
/// el estado de cuenta —la [mensualidad], el plazo ([meses]) y en cuál va
/// ([pagadas]: la del último estado de cuenta, ya cobrada aunque aún no se
/// pague)— y se crean **solo las que faltan**, numeradas de
/// [pagadas] + 1 a [meses], la primera en [proximoPago] y una por mes
/// después. Así nada cae en ciclos pasados.
///
/// Con [yaEnDeuda], lo que falta ya estaba dentro de lo que se debía en la
/// tarjeta y no vuelve a sumar (ver `Movimiento.yaEnDeuda`).
Resultado<List<Movimiento>> crearCompraEnCurso({
  required String compraId,
  required DateTime proximoPago,
  required CalculadoraCiclo calculadoraCiclo,
  required Dinero mensualidad,
  required int meses,
  required int pagadas,
  required String categoriaId,
  required String descripcion,
  required String? cuentaId,
  bool yaEnDeuda = false,
}) {
  if (meses < 1 || meses > maxMeses) return Falla('El plazo va de 1 a $maxMeses meses.');
  if (pagadas < 0 || pagadas >= meses) {
    return Falla(meses == 1
        ? 'Si es un solo pago y todavía no te lo cobran, deja vacío en cuál vas.'
        : 'En cuál vas va de 0 a ${meses - 1}: si ya te cobraron las $meses, no debes nada de esta compra.');
  }
  final lista = <Movimiento>[];
  for (var n = pagadas + 1; n <= meses; n++) {
    final creado = crearMovimiento(
      clientId: clientIdDeMensualidad(compraId, n),
      fecha: fechaDeMensualidad(proximoPago, n - pagadas),
      calculadoraCiclo: calculadoraCiclo,
      monto: mensualidad,
      categoriaId: categoriaId,
      medio: MedioPago.tarjeta,
      descripcion: descripcion,
      origenCaptura: OrigenCaptura.manual,
    );
    switch (creado) {
      case Falla(:final mensaje):
        return Falla(mensaje);
      case Exito(:final valor):
        lista.add(valor.copyWith(
          cuentaId: cuentaId,
          compraId: compraId,
          mensualidad: n,
          meses: meses,
          yaEnDeuda: yaEnDeuda,
        ));
    }
  }
  return Exito(lista);
}

/// ¿Una compra hecha en [fecha] con [cuenta] ya iba dentro de lo que se
/// debía? Sí, si la tarjeta lleva lo que se debe desde después: "los gastos
/// de antes no se suman", y sus mensualidades por venir tampoco.
bool compraAnteriorAlSaldo(Cuenta? cuenta, DateTime fecha) =>
    cuenta != null &&
    cuenta.tipo == TipoCuenta.credito &&
    cuenta.llevaSaldo &&
    fecha.isBefore(cuenta.fechaSaldoInicial);

/// Cuándo se hizo la compra de [g]: su fecha o, si es una mensualidad, la
/// de su compra (la de la mensualidad menos los meses que lleva y los que
/// se difirió). Desde ese día se debe entera.
DateTime fechaDeCompra(Movimiento g) =>
    g.esAMeses ? fechaDeMensualidad(g.fecha, 2 - (g.mensualidad ?? 1) - (g.diferido ?? 0)) : g.fecha;

/// Las mensualidades de [cuenta] que **suman** a lo que se debe si la
/// deuda se empieza a llevar en [desde]: las activas con fecha de [desde]
/// en adelante que no estaban ya contadas. Lo que se escribe como deuda las
/// incluye, así que el saldo inicial se guarda sin ellas.
Dinero mensualidadesQueSuman(Cuenta cuenta, List<Movimiento> gastos, {required DateTime desde}) => Dinero.suma([
      for (final g in gastos)
        if (g.esAMeses &&
            !g.yaEnDeuda &&
            g.estado == EstadoMovimiento.activo &&
            cuentaDe(g) == cuenta.id &&
            !g.fecha.isBefore(desde))
          g.monto,
    ]);

/// Las mensualidades de [compraId], en orden.
List<Movimiento> mensualidadesDe(String compraId, List<Movimiento> movimientos) =>
    [for (final m in movimientos) if (m.compraId == compraId) m]
      ..sort((a, b) => (a.mensualidad ?? 0).compareTo(b.mensualidad ?? 0));

/// Lo que viene de compras a meses en [cuenta]: las mensualidades activas
/// con fecha después de hoy. Es parte de lo que se debe, pero no se paga
/// en este corte.
Dinero porPagarAMeses(Cuenta cuenta, List<Movimiento> gastos, {required DateTime hoy}) {
  final finDeHoy = DateTime(hoy.year, hoy.month, hoy.day + 1);
  return Dinero.suma([
    for (final g in gastos)
      if (g.esAMeses && g.estado == EstadoMovimiento.activo && cuentaDe(g) == cuenta.id && !g.fecha.isBefore(finDeHoy))
        g.monto,
  ]);
}

/// Una compra a meses vista entera: para el detalle de la tarjeta y la
/// vista "A meses" de Análisis.
final class CompraAMeses {
  final String compraId;
  final String descripcion;
  final String cuentaId;
  final Dinero total;
  final Dinero mensualidad;
  final int meses;

  /// Las que ya pasaron (su fecha es hoy o antes), contando las de antes
  /// de registrarla si la compra ya se traía.
  final int pagadas;

  /// Lo de las que ya pasaron. De una compra que ya se traía, las de antes
  /// de registrarla cuentan por el monto de la mensualidad.
  final Dinero pagado;

  /// Lo que falta: las mensualidades futuras.
  final Dinero falta;

  /// La siguiente mensualidad por pagar; `null` si ya no hay.
  final DateTime? proximoPago;

  /// La primera mensualidad registrada: el primer pago o, si la compra ya
  /// se traía, el primero que faltaba al registrarla.
  final DateTime primerPago;

  /// La última mensualidad: cuándo se termina de pagar.
  final DateTime ultimoPago;

  /// Ya estaba contada en lo que se debía de la tarjeta al registrarla.
  final bool yaEnDeuda;

  /// Meses que se difirió el primer pago (0 si no).
  final int diferido;

  const CompraAMeses({
    required this.compraId,
    required this.descripcion,
    required this.cuentaId,
    required this.total,
    required this.mensualidad,
    required this.meses,
    required this.pagadas,
    required this.pagado,
    required this.falta,
    required this.proximoPago,
    required this.primerPago,
    required this.ultimoPago,
    this.diferido = 0,
    this.yaEnDeuda = false,
  });

  bool get terminada => pagadas >= meses;

  /// Diferida y sin ningún pago todavía: "empiezas a pagar en marzo".
  bool get porEmpezar => pagadas == 0;

  /// Un solo pago diferido ("paga en 3 meses"), no mensualidades.
  bool get unSoloPago => meses == 1;
}

/// Las compras a meses activas de [cuenta] que aún tienen mensualidades por
/// venir, de la más reciente a la más vieja.
List<CompraAMeses> comprasAMesesDe(Cuenta cuenta, List<Movimiento> gastos, {required DateTime hoy}) =>
    comprasAMesesVigentes(gastos, hoy: hoy, soloCuentas: {cuenta.id});

/// Las compras a meses activas con mensualidades por venir, de todas las
/// cuentas o solo de [soloCuentas] (vacío = todas), de la más reciente a la
/// más vieja (por su primer pago).
List<CompraAMeses> comprasAMesesVigentes(List<Movimiento> gastos, {required DateTime hoy, Set<String> soloCuentas = const {}}) {
  final finDeHoy = DateTime(hoy.year, hoy.month, hoy.day + 1);
  final porCompra = <String, List<Movimiento>>{};
  for (final g in gastos) {
    if (!g.esAMeses || g.estado != EstadoMovimiento.activo) continue;
    if (soloCuentas.isNotEmpty && !soloCuentas.contains(cuentaDe(g))) continue;
    porCompra.putIfAbsent(g.compraId!, () => []).add(g);
  }
  final compras = <CompraAMeses>[];
  for (final MapEntry(key: id, value: lista) in porCompra.entries) {
    lista.sort((a, b) => (a.mensualidad ?? 0).compareTo(b.mensualidad ?? 0));
    final futuras = [for (final m in lista) if (!m.fecha.isBefore(finDeHoy)) m];
    if (futuras.isEmpty) continue;
    final pasadas = [for (final m in lista) if (m.fecha.isBefore(finDeHoy)) m];
    final meses = lista.first.meses ?? lista.length;
    // Las de antes de registrarla (una compra que ya se traía empieza en
    // la mensualidad pagadas + 1): ya pagadas, por el monto de siempre.
    final previas = (lista.first.mensualidad ?? 1) - 1;
    final deAntes = Dinero(lista.last.monto.centavos * previas);
    compras.add(CompraAMeses(
      compraId: id,
      descripcion: lista.first.descripcion,
      cuentaId: cuentaDe(lista.first),
      total: Dinero.suma(lista.map((m) => m.monto)) + deAntes,
      mensualidad: lista.last.monto,
      meses: meses,
      pagadas: meses - futuras.length,
      pagado: Dinero.suma(pasadas.map((m) => m.monto)) + deAntes,
      falta: Dinero.suma(futuras.map((m) => m.monto)),
      proximoPago: futuras.first.fecha,
      primerPago: lista.first.fecha,
      ultimoPago: lista.last.fecha,
      diferido: lista.first.diferido ?? 0,
      yaEnDeuda: lista.first.yaEnDeuda,
    ));
  }
  compras.sort((a, b) => b.primerPago.compareTo(a.primerPago));
  return compras;
}
