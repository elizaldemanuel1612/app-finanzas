import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../core/money.dart';
import '../../core/result.dart';
import '../../data/repositorios/categoria_repositorio.dart';
import '../../data/repositorios/movimiento_repositorio.dart';
import '../../domain/cuentas/compra_a_meses.dart';
import '../../domain/cuentas/fechas_tarjeta.dart';
import '../../domain/modelos/categoria.dart';
import '../../domain/modelos/cuenta.dart';
import '../../domain/modelos/perfil.dart';
import '../comun/formato_dinero.dart';
import '../comun/formato_fecha.dart';
import '../comun/popscope_descartar.dart';
import '../comun/tema.dart';

/// Agregar una compra a meses **que ya traías** (spec-app-finanzas-v2.md
/// §7.3.1, 2026-11-29): quien empieza a usar la app ya va a medio pagar.
/// Pide lo que dice el estado de cuenta (mensualidad, plazo, cuántas van) y
/// crea solo las mensualidades que faltan. Regresa `true` si guardó.
class PantallaCompraEnCurso extends StatefulWidget {
  final Perfil perfil;
  final CategoriaRepositorio categoriaRepositorio;
  final MovimientoRepositorio movimientoRepositorio;

  /// Las tarjetas de crédito entre las que se elige (al menos una).
  final List<Cuenta> tarjetas;

  /// La tarjeta ya elegida, si se abre desde su detalle.
  final String? tarjetaInicial;

  /// Para probar con una fecha fija.
  final DateTime? hoy;

  const PantallaCompraEnCurso({
    super.key,
    required this.perfil,
    required this.categoriaRepositorio,
    required this.movimientoRepositorio,
    required this.tarjetas,
    this.tarjetaInicial,
    this.hoy,
  });

  @override
  State<PantallaCompraEnCurso> createState() => _PantallaCompraEnCursoState();
}

class _PantallaCompraEnCursoState extends State<PantallaCompraEnCurso> {
  final _descripcion = TextEditingController();
  final _mensualidad = TextEditingController();
  final _meses = TextEditingController();
  final _pagadas = TextEditingController();
  late String _tarjetaId = widget.tarjetaInicial ?? widget.tarjetas.first.id;
  late DateTime _proximoPago = _pagoSugerido(_tarjeta);
  bool _fechaElegida = false;
  List<Categoria> _categorias = const [];
  String? _categoriaId;

  /// ¿Lo que se debe en la tarjeta ya contaba esta compra? Sin respuesta
  /// hasta que el usuario elija: de eso depende que la deuda no salga doble.
  bool? _yaContada;
  String? _error;
  bool _guardando = false;

  DateTime get _hoy {
    final h = widget.hoy ?? DateTime.now();
    return DateTime(h.year, h.month, h.day);
  }

  Cuenta get _tarjeta => widget.tarjetas.firstWhere((c) => c.id == _tarjetaId);

  /// El primer día que puede ser el próximo pago: mañana. Una mensualidad
  /// de hoy ya contaría como pagada y no como una de las que faltan.
  DateTime get _manana => DateTime(_hoy.year, _hoy.month, _hoy.day + 1);

  /// La mensualidad se carga en el corte: si la tarjeta lo tiene, el
  /// próximo; si no, dentro de un mes, y el usuario pone el suyo.
  DateTime _pagoSugerido(Cuenta tarjeta) {
    final corte = tarjeta.diaCorte;
    return corte == null ? fechaDeMensualidad(_hoy, 2) : corteSiguiente(corte, ultimoCorte(corte, _hoy));
  }

  @override
  void initState() {
    super.initState();
    _cargarCategorias();
  }

  Future<void> _cargarCategorias() async {
    final activas = await widget.categoriaRepositorio.listarActivas();
    if (mounted) setState(() => _categorias = activas);
  }

  @override
  void dispose() {
    _descripcion.dispose();
    _mensualidad.dispose();
    _meses.dispose();
    _pagadas.dispose();
    super.dispose();
  }

  Future<void> _elegirFecha() async {
    final elegida = await showDatePicker(
      context: context,
      initialDate: _proximoPago,
      firstDate: _manana,
      lastDate: DateTime(_hoy.year, _hoy.month + 13, _hoy.day),
      helpText: '¿Cuándo es tu próximo pago?',
    );
    if (elegida != null) {
      setState(() {
        _proximoPago = elegida;
        _fechaElegida = true;
      });
    }
  }

  Dinero? get _montoLeido {
    final d = Dinero.intentarDesdeTexto(_mensualidad.text);
    return d != null && d.esPositivo ? d : null;
  }

  int? get _mesesLeidos => int.tryParse(_meses.text.trim());

  /// Vacío = ninguna.
  int? get _pagadasLeidas => _pagadas.text.trim().isEmpty ? 0 : int.tryParse(_pagadas.text.trim());

  /// "Te faltan 8 pagos de $1,000: $8,000. Terminas en julio de 2027.";
  /// `null` mientras falte algo por escribir.
  String? get _resumen {
    final monto = _montoLeido;
    final meses = _mesesLeidos;
    final pagadas = _pagadasLeidas;
    if (monto == null || meses == null || pagadas == null) return null;
    if (meses < 1 || meses > maxMeses || pagadas < 0 || pagadas >= meses) return null;
    final faltan = meses - pagadas;
    final fin = fechaDeMensualidad(_proximoPago, faltan);
    final total = Dinero(monto.centavos * faltan);
    return faltan == 1
        ? 'Te falta un pago de ${enPesos(monto)}, en ${mesEnPalabras(fin, hoy: _hoy)}.'
        : 'Te faltan $faltan pagos de ${enPesos(monto)}: ${enPesos(total)}. '
            'Terminas en ${mesEnPalabras(fin, hoy: _hoy)}.';
  }

  Future<void> _guardar() async {
    void falla(String mensaje) => setState(() {
          _error = mensaje;
          _guardando = false;
        });

    final monto = _montoLeido;
    final meses = _mesesLeidos;
    final pagadas = _pagadasLeidas;
    final categoriaId = _categoriaId;
    final tarjeta = _tarjeta;
    if (monto == null) return falla('Escribe cuánto pagas cada mes de esta compra.');
    if (meses == null) return falla('Escribe a cuántos meses es, por ejemplo 12.');
    if (pagadas == null) return falla('Escribe con número en cuál mensualidad vas, o déjalo vacío si aún no empiezas.');
    if (categoriaId == null) return falla('Elige la categoría a la que va cada mensualidad.');
    if (tarjeta.llevaSaldo && _yaContada == null) {
      return falla('Dinos si lo que debes en ${tarjeta.nombre} ya cuenta esta compra.');
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    final nombre = _descripcion.text.trim();
    final compra = crearCompraEnCurso(
      compraId: const Uuid().v4(),
      proximoPago: _proximoPago,
      calculadoraCiclo: widget.perfil.calculadoraCiclo,
      mensualidad: monto,
      meses: meses,
      pagadas: pagadas,
      categoriaId: categoriaId,
      descripcion: nombre.isEmpty ? _categorias.firstWhere((c) => c.id == categoriaId).nombre : nombre,
      cuentaId: tarjeta.id,
      yaEnDeuda: tarjeta.llevaSaldo && _yaContada == true,
    );
    switch (compra) {
      case Falla(:final mensaje):
        falla(mensaje);
      case Exito(valor: final mensualidades):
        for (final m in mensualidades) {
          await widget.movimientoRepositorio.guardar(m);
        }
        if (mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textos = Theme.of(context).textTheme;
    final tarjeta = _tarjeta;
    final resumen = _resumen;
    return PopScopeDescartar(
      hayCambiosSinGuardar: () =>
          !_guardando && (_descripcion.text.isNotEmpty || _mensualidad.text.isNotEmpty || _meses.text.isNotEmpty),
      child: Scaffold(
        appBar: AppBar(title: const Text('Compra que ya traías')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'Para las compras a meses que ya vas pagando. Copia los datos de tu estado de cuenta: '
                'solo se registran las mensualidades que te faltan.',
                style: textos.cuerpo,
              ),
              if (widget.tarjetas.length > 1) ...[
                const SizedBox(height: 16),
                Text('Tarjeta', style: textos.etiqueta),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final c in widget.tarjetas)
                      ChoiceChip(
                        label: Text('${c.emoji} ${c.nombre}'),
                        selected: c.id == _tarjetaId,
                        onSelected: (_) => setState(() {
                          _tarjetaId = c.id;
                          if (!_fechaElegida) _proximoPago = _pagoSugerido(c);
                        }),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: _descripcion,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: '¿Qué compraste?', hintText: 'Refrigerador'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _mensualidad,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: formateadoresDeMonto,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Mensualidad',
                  prefixText: r'$ ',
                  helperText: 'Lo que pagas cada mes de esta compra.',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _meses,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: '¿A cuántos meses?', hintText: '12'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _pagadas,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: '¿En cuál vas?', hintText: '4'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'La que viene en tu último estado de cuenta, aunque aún no la pagues: si dice "4 de 12", '
                'son 12 meses y vas en la 4. Vacío si todavía no te cobran ninguna.',
                style: textos.etiqueta,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _elegirFecha,
                icon: const Icon(Icons.calendar_today_rounded),
                label: Text('Próximo pago: ${fechaCorta(_proximoPago)}'
                    '${_proximoPago.year == _hoy.year ? '' : ' ${_proximoPago.year}'}'),
              ),
              const SizedBox(height: 6),
              Text(
                tarjeta.diaCorte != null && !_fechaElegida
                    ? 'Pusimos el próximo corte de ${tarjeta.nombre}, que es cuando se carga. Cámbialo si no es ese día.'
                    : 'El día en que se carga la siguiente mensualidad: normalmente, el corte de la tarjeta.',
                style: textos.etiqueta,
              ),
              const SizedBox(height: 16),
              Text('Categoría', style: textos.etiqueta),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final c in _categorias)
                    ChoiceChip(
                      label: Text('${c.emoji} ${c.nombre}'),
                      selected: c.id == _categoriaId,
                      onSelected: (_) => setState(() => _categoriaId = c.id),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text('Cada mensualidad entra al presupuesto de esa categoría en su ciclo.', style: textos.etiqueta),
              if (tarjeta.llevaSaldo) ...[
                const SizedBox(height: 20),
                Text('¿Lo que debes en ${tarjeta.nombre} ya cuenta esta compra?', style: textos.cuerpoFuerte),
                const SizedBox(height: 4),
                Text(
                  'Si escribiste el saldo total de tu banco, normalmente sí. '
                  'Si escribiste el pago para no generar intereses, no.',
                  style: textos.etiqueta,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    ChoiceChip(
                      label: const Text('Sí, ya está contada'),
                      selected: _yaContada == true,
                      onSelected: (_) => setState(() => _yaContada = true),
                    ),
                    ChoiceChip(
                      label: const Text('No, súmala'),
                      selected: _yaContada == false,
                      onSelected: (_) => setState(() => _yaContada = false),
                    ),
                  ],
                ),
              ],
              if (resumen != null) ...[
                const SizedBox(height: 20),
                Text(resumen, style: textos.cuerpoFuerte),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: ColoresApp.coralTexto)),
              ],
              const SizedBox(height: 24),
              ElevatedButton(onPressed: _guardando ? null : _guardar, child: const Text('Agregar compra')),
            ],
          ),
        ),
      ),
    );
  }
}
