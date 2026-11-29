import '../../core/money.dart';
import 'estado_movimiento.dart';

enum MedioPago { tarjeta, efectivo }

/// Cómo se originó la captura del movimiento (spec-app-finanzas-v2.md §1.4,
/// paquete-construccion-final.md §4). [migracion] es para los `HIST-####`
/// importados del Excel (spec-app-finanzas-v2.md §8.1) — nace `activo`
/// igual que una captura manual, porque ya es dinero que de verdad se
/// movió, no algo que el sistema generó solo.
enum OrigenCaptura { manual, voz, ticket, recurrente, migracion }

/// Marca los movimientos migrados desde el Excel histórico que llegaron
/// como totales diarios agregados, sin detalle por compra (spec-app-
/// finanzas-v2.md §8.2). `null` significa detalle normal.
enum Granularidad { agregadoDiario }

/// Un movimiento financiero. Espejo del documento `movimientos/{movId}`
/// (paquete-construccion-final.md §4).
///
/// Es un contenedor de datos inmutable a propósito: no expone un `copyWith`
/// que permita cambiar [cicloId] después de creado (regla no negociable #5:
/// el ciclo se asigna al crear y jamás se recalcula). Quien necesite "editar"
/// un movimiento construye uno nuevo reusando el [cicloId] original — el
/// dominio no ofrece un atajo que lo pierda por accidente.
final class Movimiento {
  final String? id;
  final String clientId;
  final DateTime fecha;
  final String cicloId;
  final String periodoNatural;
  final Dinero monto;
  final String categoriaId;
  final MedioPago medio;
  final String descripcion;
  final EstadoMovimiento estado;
  final OrigenCaptura origenCaptura;
  final String? ticketId;
  final String? fotoUrl;
  final bool clasificadoPorIA;
  final double? confianzaIA;
  final Granularidad? granularidad;

  /// Id del renglón en el Excel de origen (ej. "HIST-0001"), solo para
  /// movimientos migrados (spec-app-finanzas-v2.md §8.1).
  final String? idOrigen;

  /// De qué cuenta salió (spec §7.3.1). `null` en los gastos de antes de
  /// las cuentas: ver `cuentaDe` en `cuenta.dart`.
  final String? cuentaId;

  /// Compra a meses sin intereses (spec §7.3.1, 2026-11-16): las
  /// mensualidades de una compra comparten [compraId]; [mensualidad] va de
  /// 1 a [meses]. Los tres son `null` en un gasto de contado.
  final String? compraId;
  final int? mensualidad;
  final int? meses;

  /// "Compra hoy y empieza a pagar en N meses" (spec §7.3.1, 2026-11-27):
  /// cuántos meses se difirió la primera mensualidad. `null` si no se
  /// difirió. Con él, una compra puede ser de un solo pago ([meses] = 1).
  final int? diferido;

  /// Mensualidad de una compra a meses que ya se traía y que **ya estaba
  /// contada** en lo que se debía de la tarjeta (spec §7.3.1, 2026-11-29):
  /// no vuelve a sumar a la deuda (`saldoDe`). En el presupuesto de su
  /// ciclo y en el pago de su corte cuenta como cualquier otra.
  final bool yaEnDeuda;

  /// ¿Es una mensualidad de una compra a meses?
  bool get esAMeses => compraId != null;

  const Movimiento({
    this.id,
    required this.clientId,
    required this.fecha,
    required this.cicloId,
    required this.periodoNatural,
    required this.monto,
    required this.categoriaId,
    required this.medio,
    required this.descripcion,
    required this.estado,
    required this.origenCaptura,
    this.ticketId,
    this.fotoUrl,
    this.clasificadoPorIA = false,
    this.confianzaIA,
    this.granularidad,
    this.idOrigen,
    this.cuentaId,
    this.compraId,
    this.mensualidad,
    this.meses,
    this.diferido,
    this.yaEnDeuda = false,
  });

  /// Copia con cambios — a propósito **no** acepta [cicloId] como
  /// parámetro. El ciclo se asigna una vez al crear y jamás se recalcula
  /// (regla no negociable #5); si necesitas cambiarlo, no es una edición,
  /// es un movimiento distinto.
  Movimiento copyWith({
    String? id,
    String? clientId,
    DateTime? fecha,
    String? periodoNatural,
    Dinero? monto,
    String? categoriaId,
    MedioPago? medio,
    String? descripcion,
    EstadoMovimiento? estado,
    OrigenCaptura? origenCaptura,
    String? ticketId,
    String? fotoUrl,
    bool? clasificadoPorIA,
    double? confianzaIA,
    Granularidad? granularidad,
    String? idOrigen,
    String? cuentaId,
    String? compraId,
    int? mensualidad,
    int? meses,
    int? diferido,
    bool? yaEnDeuda,
  }) =>
      Movimiento(
        id: id ?? this.id,
        clientId: clientId ?? this.clientId,
        fecha: fecha ?? this.fecha,
        cicloId: cicloId,
        periodoNatural: periodoNatural ?? this.periodoNatural,
        monto: monto ?? this.monto,
        categoriaId: categoriaId ?? this.categoriaId,
        medio: medio ?? this.medio,
        descripcion: descripcion ?? this.descripcion,
        estado: estado ?? this.estado,
        origenCaptura: origenCaptura ?? this.origenCaptura,
        ticketId: ticketId ?? this.ticketId,
        fotoUrl: fotoUrl ?? this.fotoUrl,
        clasificadoPorIA: clasificadoPorIA ?? this.clasificadoPorIA,
        confianzaIA: confianzaIA ?? this.confianzaIA,
        granularidad: granularidad ?? this.granularidad,
        idOrigen: idOrigen ?? this.idOrigen,
        cuentaId: cuentaId ?? this.cuentaId,
        compraId: compraId ?? this.compraId,
        mensualidad: mensualidad ?? this.mensualidad,
        meses: meses ?? this.meses,
        diferido: diferido ?? this.diferido,
        yaEnDeuda: yaEnDeuda ?? this.yaEnDeuda,
      );

  /// Nombres de campo iguales a los del documento `movimientos/{movId}`
  /// (paquete-construccion-final.md §4) — la misma forma sirve hoy para
  /// guardar en disco y mañana para escribir en Firestore.
  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'clientId': clientId,
        'fecha': fecha.toIso8601String(),
        'cicloId': cicloId,
        'periodoNatural': periodoNatural,
        'montoCentavos': monto.centavos,
        'categoriaId': categoriaId,
        'medio': medio.name,
        'descripcion': descripcion,
        'estado': estado.name,
        'origenCaptura': origenCaptura.name,
        if (ticketId != null) 'ticketId': ticketId,
        if (fotoUrl != null) 'fotoUrl': fotoUrl,
        'clasificadoPorIA': clasificadoPorIA,
        if (confianzaIA != null) 'confianzaIA': confianzaIA,
        if (granularidad != null) 'granularidad': granularidad!.name,
        if (idOrigen != null) 'idOrigen': idOrigen,
        if (cuentaId != null) 'cuentaId': cuentaId,
        if (compraId != null) 'compraId': compraId,
        if (mensualidad != null) 'mensualidad': mensualidad,
        if (meses != null) 'meses': meses,
        if (diferido != null) 'diferido': diferido,
        if (yaEnDeuda) 'yaEnDeuda': true,
      };

  factory Movimiento.fromJson(Map<String, dynamic> json) => Movimiento(
        id: json['id'] as String?,
        clientId: json['clientId'] as String,
        fecha: DateTime.parse(json['fecha'] as String),
        cicloId: json['cicloId'] as String,
        periodoNatural: json['periodoNatural'] as String,
        monto: Dinero(json['montoCentavos'] as int),
        categoriaId: json['categoriaId'] as String,
        medio: MedioPago.values.byName(json['medio'] as String),
        descripcion: json['descripcion'] as String,
        estado: EstadoMovimiento.values.byName(json['estado'] as String),
        origenCaptura:
            OrigenCaptura.values.byName(json['origenCaptura'] as String),
        ticketId: json['ticketId'] as String?,
        fotoUrl: json['fotoUrl'] as String?,
        clasificadoPorIA: json['clasificadoPorIA'] as bool? ?? false,
        confianzaIA: (json['confianzaIA'] as num?)?.toDouble(),
        granularidad: json['granularidad'] == null
            ? null
            : Granularidad.values.byName(json['granularidad'] as String),
        idOrigen: json['idOrigen'] as String?,
        cuentaId: json['cuentaId'] as String?,
        compraId: json['compraId'] as String?,
        mensualidad: json['mensualidad'] as int?,
        meses: json['meses'] as int?,
        diferido: json['diferido'] as int?,
        yaEnDeuda: json['yaEnDeuda'] as bool? ?? false,
      );

  @override
  bool operator ==(Object other) =>
      other is Movimiento &&
      other.id == id &&
      other.clientId == clientId &&
      other.fecha == fecha &&
      other.cicloId == cicloId &&
      other.periodoNatural == periodoNatural &&
      other.monto == monto &&
      other.categoriaId == categoriaId &&
      other.medio == medio &&
      other.descripcion == descripcion &&
      other.estado == estado &&
      other.origenCaptura == origenCaptura &&
      other.ticketId == ticketId &&
      other.fotoUrl == fotoUrl &&
      other.clasificadoPorIA == clasificadoPorIA &&
      other.confianzaIA == confianzaIA &&
      other.granularidad == granularidad &&
      other.idOrigen == idOrigen &&
      other.cuentaId == cuentaId &&
      other.compraId == compraId &&
      other.mensualidad == mensualidad &&
      other.meses == meses &&
      other.diferido == diferido &&
      other.yaEnDeuda == yaEnDeuda;

  @override
  int get hashCode => Object.hashAll([
        id,
        clientId,
        fecha,
        cicloId,
        periodoNatural,
        monto,
        categoriaId,
        medio,
        descripcion,
        estado,
        origenCaptura,
        ticketId,
        fotoUrl,
        clasificadoPorIA,
        confianzaIA,
        granularidad,
        idOrigen,
        cuentaId,
        compraId,
        mensualidad,
        meses,
        diferido,
        yaEnDeuda,
      ]);

  @override
  String toString() =>
      'Movimiento($clientId, $descripcion, $monto, ciclo=$cicloId, ${estado.name})';
}
