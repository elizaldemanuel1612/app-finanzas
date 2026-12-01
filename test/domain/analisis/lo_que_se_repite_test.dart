import 'package:app_finanzas/core/ciclo.dart';
import 'package:app_finanzas/core/money.dart';
import 'package:app_finanzas/domain/analisis/lo_que_se_repite.dart';
import 'package:app_finanzas/domain/modelos/categoria.dart';
import 'package:app_finanzas/domain/modelos/estado_movimiento.dart';
import 'package:app_finanzas/domain/modelos/movimiento.dart';
import 'package:test/test.dart';

// "Lo que se repite": fijos del plan + lo detectado fuera de ellos
// (spec-app-finanzas-v2.md §5.7, 2026-12-01).

const _calculadora = CalculadoraCiclo(1);

CategoriaFija _fija(String id, int pesos, int dia, {bool activa = true}) => CategoriaFija(
      id: id,
      nombre: id,
      emoji: '🏠',
      activa: activa,
      esNecesaria: true,
      montoFijoCentavos: Dinero.pesos(pesos),
      diaDelCiclo: dia,
    );

const _salidas = CategoriaVariable(
  id: 'Salidas',
  nombre: 'Salidas',
  emoji: '🍿',
  activa: true,
  esNecesaria: false,
  presupuestoMensualCentavos: Dinero.pesos(2000),
);

var _n = 0;
Movimiento _g(String categoria, DateTime fecha, int pesos,
        {String? descripcion, EstadoMovimiento estado = EstadoMovimiento.activo}) =>
    Movimiento(
      clientId: 'g${_n++}',
      fecha: fecha,
      cicloId: _calculadora.calcularPara(fecha).id,
      periodoNatural: '${fecha.year}-${fecha.month}',
      monto: Dinero.pesos(pesos),
      categoriaId: categoria,
      medio: MedioPago.tarjeta,
      descripcion: descripcion ?? categoria,
      estado: estado,
      origenCaptura: OrigenCaptura.manual,
    );

void main() {
  final hoy = DateTime(2026, 12, 15, 18);

  test('todos los fijos activos, aunque nunca se hayan registrado, con su próximo cobro', () {
    final r = calcularLoQueSeRepite(
      categorias: [
        _fija('Spotify', 239, 29),
        _fija('Vivienda', 9910, 10),
        _fija('Gimnasio', 599, 20),
        _fija('Vieja', 100, 1, activa: false),
        _salidas,
      ],
      movimientos: [
        _g('Vivienda', DateTime(2026, 12, 10), 2000),
        _g('Vivienda', DateTime(2026, 12, 11), 1, estado: EstadoMovimiento.anulado),
      ],
      calculadora: _calculadora,
      hoy: hoy,
    );
    expect([for (final p in r.fijos) p.nombre], ['Vivienda', 'Gimnasio', 'Spotify'], reason: 'del más caro al más barato');
    final [vivienda, gimnasio, spotify] = r.fijos;
    // Pagada en parte: sigue tocando en este ciclo, ya vencido, y dice cuánto falta.
    expect((vivienda.proximo, vivienda.vencido, vivienda.falta), (DateTime(2026, 12, 10), true, Dinero.pesos(7910)));
    expect((vivienda.alAnio, vivienda.frecuencia), (Dinero.pesos(9910 * 12), 'Cada mes'));
    expect((gimnasio.proximo, gimnasio.vencido, gimnasio.falta), (DateTime(2026, 12, 20), false, null));
    expect(spotify.proximo, DateTime(2026, 12, 29));
    expect(r.otros, isEmpty);
    expect(r.alAnio, Dinero.pesos((9910 + 599 + 239) * 12));
    expect(r.estaVacio, isFalse);
  });

  test('un fijo ya cubierto en el ciclo: el próximo es el del ciclo siguiente', () {
    final r = calcularLoQueSeRepite(
      categorias: [_fija('Celular', 319, 27), _fija('Corto', 50, 31)],
      movimientos: [_g('Celular', DateTime(2026, 11, 27), 319), _g('Corto', DateTime(2027, 2, 28), 50)],
      calculadora: _calculadora,
      hoy: DateTime(2026, 11, 30),
    );
    expect(r.fijos.first.proximo, DateTime(2026, 12, 27));
    expect(r.fijos.first.vencido, isFalse);
    // Toca hoy (el 31 en un ciclo de 30 días): todavía no está vencido.
    expect((r.fijos.last.proximo, r.fijos.last.vencido), (DateTime(2026, 11, 30), false));
    // En febrero, el día 31 cae en el último del ciclo.
    final febrero = calcularLoQueSeRepite(
      categorias: [_fija('Corto', 50, 31)],
      movimientos: const [],
      calculadora: _calculadora,
      hoy: DateTime(2027, 2, 3),
    );
    expect(febrero.fijos.single.proximo, DateTime(2027, 2, 28));
  });

  test('lo detectado en una categoría fija no se repite abajo; lo demás sí, con su vencimiento', () {
    final r = calcularLoQueSeRepite(
      categorias: [_fija('Spotify', 239, 29), _salidas],
      movimientos: [
        for (final mes in [8, 9, 10, 11]) _g('Spotify', DateTime(2026, mes, 29), 239),
        for (final mes in [9, 10, 11]) _g('Salidas', DateTime(2026, mes, 5), 219, descripcion: 'Netflix'),
        for (final mes in [9, 10, 11, 12]) _g('Salidas', DateTime(2026, mes, 20), 99, descripcion: 'iCloud'),
      ],
      calculadora: _calculadora,
      hoy: hoy,
    );
    expect([for (final p in r.otros) p.nombre], ['iCloud', 'Netflix'].reversed.toList());
    final netflix = r.otros.first;
    expect((netflix.proximo, netflix.vencido, netflix.categoriaId), (DateTime(2026, 12, 5), true, 'Salidas'));
    expect(r.otros.last.vencido, isFalse);
    expect(r.alAnio, Dinero.pesos((239 + 219 + 99) * 12));
  });

  test('sin fijos ni nada que se repita, vacío', () {
    final r = calcularLoQueSeRepite(categorias: [_salidas], movimientos: const [], calculadora: _calculadora, hoy: hoy);
    expect((r.estaVacio, r.alAnio), (true, const Dinero.cero()));
  });
}
