import 'package:app_finanzas/core/money.dart';
import 'package:app_finanzas/domain/presupuesto/estado_fija.dart';
import 'package:test/test.dart';

void main() {
  EstadoFija estado(int monto, int pagado) =>
      EstadoFija(monto: Dinero((monto) * 100), pagado: Dinero((pagado) * 100));

  test('sin nada registrado, por pagar y falta todo', () {
    final e = estado(9910, 0);
    expect(e.pago, PagoFija.porPagar);
    expect(e.falta, Dinero((9910) * 100));
    expect(e.completo, isFalse);
  });

  test('un pago parcial no la da por pagada', () {
    final e = estado(9910, 2000);
    expect(e.pago, PagoFija.enParte);
    expect(e.falta, Dinero((7910) * 100));
    expect(e.completo, isFalse);
  });

  test('al llegar al monto, pagada y no falta nada', () {
    final e = estado(9910, 9910);
    expect(e.pago, PagoFija.pagado);
    expect(e.falta, const Dinero.cero());
    expect(e.completo, isTrue);
  });

  test('pagar de más también es pagada, sin falta negativa', () {
    final e = estado(319, 350);
    expect(e.pago, PagoFija.pagado);
    expect(e.falta, const Dinero.cero());
  });
}
