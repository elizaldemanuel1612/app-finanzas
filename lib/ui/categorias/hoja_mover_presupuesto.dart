import 'package:flutter/material.dart';

import '../../core/ciclo.dart';
import '../../core/money.dart';
import '../../core/result.dart';
import '../../data/repositorios/ajuste_presupuesto_ciclo_repositorio.dart';
import '../../domain/modelos/categoria.dart';
import '../../domain/presupuesto/mover_presupuesto.dart';
import '../comun/formato_dinero.dart';
import '../comun/hoja.dart';
import '../comun/tema.dart';

/// Mover presupuesto de una categoría a otra cuando el usuario quiera
/// (addendum-v3 §2.5, 2026-12-10): pasar lo que no usó de [actual] a otra,
/// o traer a [actual] lo que no usó otra. Solo para este ciclo. Regresa la
/// frase para el snackbar si se movió.
Future<String?> mostrarHojaMoverPresupuesto(
  BuildContext context, {
  required CategoriaVariable actual,
  required List<CategoriaParaMover> categorias,
  required Ciclo ciclo,
  required AjustePresupuestoCicloRepositorio ajustePresupuestoCicloRepositorio,
}) =>
    mostrarHoja<String>(
      context,
      builder: (_) => _HojaMoverPresupuesto(
        actual: actual,
        categorias: categorias,
        ciclo: ciclo,
        repositorio: ajustePresupuestoCicloRepositorio,
      ),
    );

class _HojaMoverPresupuesto extends StatefulWidget {
  final CategoriaVariable actual;
  final List<CategoriaParaMover> categorias;
  final Ciclo ciclo;
  final AjustePresupuestoCicloRepositorio repositorio;

  const _HojaMoverPresupuesto({
    required this.actual,
    required this.categorias,
    required this.ciclo,
    required this.repositorio,
  });

  @override
  State<_HojaMoverPresupuesto> createState() => _HojaMoverPresupuestoState();
}

class _HojaMoverPresupuestoState extends State<_HojaMoverPresupuesto> {
  final _monto = TextEditingController();
  late final CategoriaParaMover _actual = widget.categorias.firstWhere(
    (c) => c.categoria.id == widget.actual.id,
    orElse: () => (categoria: widget.actual, gastado: const Dinero.cero()),
  );
  late final List<CategoriaParaMover> _otras = [
    for (final c in widget.categorias)
      if (c.categoria.id != widget.actual.id) c,
  ];

  /// `true`: de esta categoría a otra. `false`: de otra a esta.
  late bool _desdeAqui = disponibleParaMover(_actual).esPositivo;
  CategoriaParaMover? _otra;
  String? _error;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    _prellenar();
  }

  @override
  void dispose() {
    _monto.dispose();
    super.dispose();
  }

  CategoriaParaMover? get _origen => _desdeAqui ? _actual : _otra;

  /// Por omisión se ofrece mover todo lo que le queda al origen.
  void _prellenar() {
    final origen = _origen;
    final disponible = origen == null ? const Dinero.cero() : disponibleParaMover(origen);
    // Exacto, con centavos si los hay: redondeado podría pasarse de lo que queda.
    final texto = disponible.formateado(simbolo: '');
    _monto.text = !disponible.esPositivo
        ? ''
        : texto.endsWith('.00')
            ? texto.substring(0, texto.length - 3)
            : texto;
  }

  Future<void> _guardar() async {
    final origen = _origen;
    final destino = _desdeAqui ? _otra?.categoria : widget.actual;
    if (origen == null || destino == null) {
      setState(() => _error = _desdeAqui ? '¿A qué categoría lo pasas?' : '¿De qué categoría lo traes?');
      return;
    }
    final monto = Dinero.intentarDesdeTexto(_monto.text.replaceAll(RegExp(r'[\$\s]'), ''));
    final resultado = ajustesParaMover(
      origen: origen,
      destino: destino,
      monto: monto ?? const Dinero.cero(),
      cicloId: widget.ciclo.id,
      cuando: DateTime.now(),
      dispositivo: 'app',
    );
    switch (resultado) {
      case Falla(:final mensaje):
        setState(() => _error = mensaje);
      case Exito(:final valor):
        setState(() => _guardando = true);
        await widget.repositorio.agregarLote(valor);
        if (mounted) {
          Navigator.of(context).pop('Listo, pasaste ${enPesos(monto!)} de ${origen.categoria.nombre} a ${destino.nombre}');
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final textos = Theme.of(context).textTheme;
    final nombre = widget.actual.nombre;
    final disponibleAqui = disponibleParaMover(_actual);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Mover presupuesto', style: textos.seccion),
            const SizedBox(height: 4),
            Text(
              'Solo para este ciclo. El presupuesto de cada categoría vuelve a ser el de siempre en el siguiente.',
              style: textos.etiqueta,
            ),
            const SizedBox(height: 16),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: true, label: Text('De $nombre a otra')),
                ButtonSegment(value: false, label: Text('De otra a $nombre')),
              ],
              selected: {_desdeAqui},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() {
                _desdeAqui = s.single;
                _otra = null;
                _error = null;
                _prellenar();
              }),
            ),
            const SizedBox(height: 12),
            Text(
              _desdeAqui
                  ? 'A $nombre le quedan ${enPesos(disponibleAqui)} sin gastar. ¿A cuál los pasas?'
                  : '¿De cuál lo traes?',
              style: textos.etiqueta,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in _otras)
                  ChoiceChip(
                    label: Text(
                      _desdeAqui
                          ? '${c.categoria.emoji} ${c.categoria.nombre}'
                          : '${c.categoria.emoji} ${c.categoria.nombre} · ${enPesos(disponibleParaMover(c))}',
                    ),
                    selected: _otra?.categoria.id == c.categoria.id,
                    // Para traer, solo las que tienen algo sin gastar.
                    onSelected: !_desdeAqui && !disponibleParaMover(c).esPositivo
                        ? null
                        : (_) => setState(() {
                              _otra = c;
                              _error = null;
                              if (!_desdeAqui) _prellenar();
                            }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _monto,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: formateadoresDeMonto,
              decoration: const InputDecoration(labelText: '¿Cuánto?', prefixText: r'$ '),
              onChanged: (_) => setState(() => _error = null),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: textos.etiqueta.copyWith(color: ColoresApp.actual.peligroTexto)),
            ],
            const SizedBox(height: 16),
            ElevatedButton(onPressed: _guardando ? null : _guardar, child: const Text('Mover')),
          ],
        ),
      ),
    );
  }
}
