import '../../core/money.dart';

/// En qué va el pago de una categoría fija en el ciclo
/// (spec-app-finanzas-v2.md §1.5, pago en partes, 2026-12-01).
enum PagoFija {
  /// Nada registrado todavía.
  porPagar,

  /// Algo registrado, pero menos que su monto.
  enParte,

  /// Lo registrado ya llega a su monto (o lo pasa).
  pagado,
}

/// El estado de una fija: cuánto se ha pagado y cuánto falta.
class EstadoFija {
  final Dinero monto;
  final Dinero pagado;

  const EstadoFija({required this.monto, required this.pagado});

  /// Lo que falta para cubrir el monto; nunca negativo.
  Dinero get falta => pagado >= monto ? const Dinero.cero() : monto - pagado;

  PagoFija get pago {
    if (!pagado.esPositivo) return PagoFija.porPagar;
    return falta.esPositivo ? PagoFija.enParte : PagoFija.pagado;
  }

  bool get completo => pago == PagoFija.pagado;
}
