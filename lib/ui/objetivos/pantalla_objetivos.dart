import 'package:flutter/material.dart';

import '../../data/repositorios/categoria_repositorio.dart';
import '../../data/repositorios/cuenta_repositorio.dart';
import '../../data/repositorios/movimiento_cuenta_repositorio.dart';
import '../../data/repositorios/movimiento_repositorio.dart';
import '../../data/repositorios/objetivo_repositorio.dart';
import '../../domain/cuentas/apartados.dart';
import '../../domain/cuentas/saldos.dart';
import '../../domain/modelos/cuenta.dart';
import '../../domain/modelos/objetivo.dart';
import '../../domain/modelos/perfil.dart';
import '../../domain/objetivos/plan_de_ahorro.dart';
import '../../domain/objetivos/progreso_objetivos.dart';
import '../../domain/presupuesto/meta_base.dart';
import '../analisis/graficas_analisis.dart';
import '../../core/money.dart';
import '../../domain/voz/monto_hablado.dart';
import '../comun/aviso.dart';
import '../comun/guia_rapida.dart';
import '../comun/chip_estado.dart';
import '../comun/esqueleto.dart';
import '../comun/formato_dinero.dart';
import '../comun/formato_fecha.dart';
import '../comun/renglon_app.dart';
import '../comun/tarjeta_app.dart';
import '../comun/tema.dart';
import 'pantalla_editar_objetivo.dart';

/// "15 feb", o "15 feb 2027" si no es de este año.
String _fecha(DateTime f, DateTime hoy) => f.year == hoy.year ? fechaCorta(f) : '${fechaCorta(f)} ${f.year}';

/// Cuánto le toca este ciclo y el siguiente según el plan.
String _aporte(PlanDeObjetivo x, PlanDeAhorro plan) {
  final este = x.esteCiclo;
  final siguiente = x.siguienteCiclo;
  final primero = plan.esteCiclo.aportes.firstOrNull?.objetivoId;
  final antes = primero == null
      ? null
      : plan.orden.firstWhere((o) => o.objetivo.id == primero).objetivo.nombre;
  final porque = antes == null ? '' : ' (primero va $antes)';
  if (este.esPositivo && siguiente.esPositivo) {
    return 'Este ciclo: ${enPesos(este)} aquí; el siguiente, ${enPesos(siguiente)}.';
  }
  if (este.esPositivo) return 'Este ciclo: ${enPesos(este)} aquí.';
  if (siguiente.esPositivo) return 'Este ciclo nada todavía$porque; el siguiente, ${enPesos(siguiente)}.';
  return 'Este ciclo y el siguiente nada todavía$porque.';
}

/// Qué significa el avance para el usuario, en una frase (regla #23). Con
/// [plan] (spec-app-finanzas-v2.md §7.3.3, 2026-12-10): cuánto le toca de lo
/// que apartas y cuándo llega, contando a los demás objetivos.
String fraseDeObjetivo(ProgresoObjetivo p, {PlanDeAhorro? plan, DateTime? hoy}) {
  final ahora = hoy ?? DateTime.now();
  final x = plan?.porObjetivo[p.objetivo.id];
  final fecha = p.objetivo.fechaLimite;
  final falta = 'faltan ${enPesos(p.falta)}';
  if (p.estado == EstadoObjetivo.logrado) return '¡Lo lograste! Ya está completo.';
  if (x == null || plan == null) {
    return switch (p.estado) {
      EstadoObjetivo.vencido => 'La fecha ya pasó y $falta. Ponle una fecha nueva.',
      EstadoObjetivo.enCamino => 'Para el ${_fecha(fecha!, ahora)} te $falta.',
      _ => 'Te $falta.',
    };
  }
  final aporte = _aporte(x, plan);
  final llegada = x.llegada;
  final cuando = llegada == null ? null : _fecha(llegada, ahora);
  return switch (p.estado) {
    EstadoObjetivo.vencido => 'La fecha ya pasó y $falta. $aporte '
        '${cuando == null ? 'A este ritmo tardarías más de 20 años' : 'Con tu plan llegarías el $cuando'}; '
        'ponle una fecha nueva.',
    EstadoObjetivo.enCamino => x.aTiempo == true
        ? '$aporte Llegas el $cuando, a tiempo.'
        : '$aporte ${cuando == null ? 'A este ritmo tardarías más de 20 años' : 'Llegarías el $cuando'}; '
            'tu fecha es el ${_fecha(fecha!, ahora)}.',
    _ => 'Te $falta. $aporte '
        '${cuando == null ? 'A este ritmo tardarías más de 20 años.' : 'Llegarías el $cuando.'}',
  };
}

/// Objetivos de ahorro (spec-app-finanzas-v2.md §7.3.3): para qué se
/// ahorra, cuánto va y qué falta. El cálculo vive en
/// `domain/objetivos/progreso_objetivos.dart`.
class PantallaObjetivos extends StatefulWidget {
  final Perfil perfil;
  final ObjetivoRepositorio objetivoRepositorio;
  final CuentaRepositorio cuentaRepositorio;
  final MovimientoRepositorio movimientoRepositorio;
  final MovimientoCuentaRepositorio movimientoCuentaRepositorio;

  /// Para saber lo que se aparta por ciclo (la meta de siempre, sin
  /// extras) y estimar cuándo se llega.
  final CategoriaRepositorio categoriaRepositorio;

  /// Dentro de la pestaña Patrimonio, sin barra ni botón flotante propios.
  final bool embebida;

  /// Abre la meta de apartado ("Apartar más" del plan); al volver, el
  /// perfil nuevo llega por [perfil] y el plan se recalcula. Sin él, el
  /// plan no ofrece el botón.
  final Future<void> Function()? alIrAMeta;

  const PantallaObjetivos({
    super.key,
    this.embebida = false,
    this.alIrAMeta,
    required this.perfil,
    required this.objetivoRepositorio,
    required this.cuentaRepositorio,
    required this.movimientoRepositorio,
    required this.movimientoCuentaRepositorio,
    required this.categoriaRepositorio,
  });

  @override
  State<PantallaObjetivos> createState() => _PantallaObjetivosState();
}

class _PantallaObjetivosState extends State<PantallaObjetivos> {
  List<ProgresoObjetivo>? _progreso;
  PlanDeAhorro? _plan;
  List<Objetivo> _archivados = const [];
  Map<String, Cuenta> _cuentas = const {};
  _VistaObjetivos? _vista;

  @override
  void didUpdateWidget(PantallaObjetivos anterior) {
    super.didUpdateWidget(anterior);
    if (anterior.perfil != widget.perfil) _cargar();
  }

  @override
  void initState() {
    super.initState();
    _cargar();
    WidgetsBinding.instance.addPostFrameCallback((_) => mostrarGuiaRapidaPrimeraVez(context, GuiaRapida.objetivos));
  }

  Future<void> _cargar() async {
    final objetivos = await widget.objetivoRepositorio.listarTodos();
    final cuentas = await widget.cuentaRepositorio.listarTodas();
    final gastos = await widget.movimientoRepositorio.listarTodos();
    final abonos = await widget.movimientoCuentaRepositorio.listarTodos();
    final categorias = await widget.categoriaRepositorio.listarTodas();
    final hoy = DateTime.now();
    final progreso = calcularProgresoObjetivos(
      objetivos: objetivos,
      saldoPorCuenta: {
        for (final c in cuentas)
          if (c.tipo == TipoCuenta.ahorro) c.id: ?saldoDe(c, gastos, abonos),
      },
      hoy: hoy,
    );
    // Lo que se aparta por ciclo, la meta de siempre sin extras, es una sola
    // bolsa para todos (spec §7.3.3, 2026-12-10).
    final plan = calcularPlanDeAhorro(
      progreso: progreso,
      apartadoPorCiclo: calcularMetaBase(
        perfil: widget.perfil,
        categorias: [for (final c in categorias) if (c.activa) c],
      ),
      hoy: hoy,
      calculadora: widget.perfil.calculadoraCiclo,
    );
    if (!mounted) return;
    setState(() {
      _progreso = progreso;
      _plan = plan;
      _archivados = [for (final o in objetivos) if (!o.activo) o];
      _cuentas = {for (final c in cuentas) c.id: c};
    });
  }

  Future<void> _editar([Objetivo? objetivo, ({String emoji, String nombre})? sugerencia]) async {
    final guardado = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PantallaEditarObjetivo(
          objetivoRepositorio: widget.objetivoRepositorio,
          cuentaRepositorio: widget.cuentaRepositorio,
          existente: objetivo,
          sugerencia: sugerencia,
        ),
      ),
    );
    if (guardado == true) await _cargar();
  }

  /// Un logrado que ya se usó: se archiva (no se borra) y deja de llenarse
  /// con el saldo de su cuenta.
  Future<void> _archivar(Objetivo objetivo) async {
    await widget.objetivoRepositorio.guardar(objetivo.copyWith(activo: false));
    await _cargar();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Archivaste ${objetivo.nombre}. Lo encuentras en Archivados.')),
    );
  }

  static const _sugerencias = [
    (emoji: '✈️', nombre: 'Viaje'),
    (emoji: '🛟', nombre: 'Emergencias'),
    (emoji: '🏡', nombre: 'Enganche'),
  ];

  @override
  Widget build(BuildContext context) {
    final progreso = _progreso;
    final p = ColoresApp.actual;
    final textos = Theme.of(context).textTheme;
    final plan = _plan;
    final grupos = progreso == null ? null : agruparObjetivos(progreso);
    final vencido = grupos?.porCumplir.where((x) => x.estado == EstadoObjetivo.vencido).firstOrNull;
    // Sin elegir: lo que falta; si no falta nada, lo logrado.
    // Una vista que se quedó vacía (se archivó el último logrado) regresa
    // a la de omisión.
    final elegida = switch (_vista) {
      _VistaObjetivos.logrados when grupos?.logrados.isEmpty ?? true => null,
      _VistaObjetivos.archivados when _archivados.isEmpty => null,
      final v => v,
    };
    final vista = elegida ??
        (grupos != null && grupos.porCumplir.isEmpty && grupos.logrados.isNotEmpty
            ? _VistaObjetivos.logrados
            : _VistaObjetivos.porCumplir);
    Widget tarjeta(ProgresoObjetivo x, {VoidCallback? alArchivar}) {
      final cuenta = _cuentas[x.objetivo.cuentaId];
      return _TarjetaObjetivo(
        progreso: x,
        plan: plan,
        cuenta: cuenta,
        nombreDeCuenta: cuenta == null ? null : nombreConCuenta(cuenta, _cuentas.values.toList()),
        alTocar: () => _editar(x.objetivo),
        alArchivar: alArchivar,
      );
    }

    final cuerpo = progreso == null
        ? const CargandoPantalla(formas: [Esqueleto.tarjeta(alto: 120), SizedBox(height: 12), Esqueleto.tarjeta(alto: 150)])
        : ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
            children: [
              if (progreso.isEmpty && _archivados.isEmpty) ...[
                const SizedBox(height: 32),
                Center(
                  child: Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(color: p.superficieHundida, shape: BoxShape.circle),
                    child: Icon(Icons.flag_outlined, size: 40, color: p.texto2),
                  ),
                ),
                const SizedBox(height: 20),
                Text('¿Para qué ahorras?', textAlign: TextAlign.center, style: textos.titulo),
                const SizedBox(height: 8),
                Text(
                  'Ponle nombre, monto y fecha. Te decimos cuánto apartar.',
                  textAlign: TextAlign.center,
                  style: textos.cuerpo.copyWith(color: p.texto2),
                ),
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in _sugerencias)
                      ActionChip(label: Text('${s.emoji} ${s.nombre}'), onPressed: () => _editar(null, s)),
                  ],
                ),
                const SizedBox(height: 16),
                Center(child: ElevatedButton(onPressed: _editar, child: const Text('Crear objetivo'))),
              ] else ...[
                if (progreso.isNotEmpty) ...[
                  _Resumen(
                    porCumplir: grupos!.porCumplir,
                    logrados: grupos.logrados,
                    plan: plan,
                    alIrAMeta: widget.alIrAMeta,
                    alCambiarFecha: plan?.primeroQueSeAtrasa == null
                        ? null
                        : () => _editar(plan!.primeroQueSeAtrasa!.objetivo),
                  ),
                  const SizedBox(height: 12),
                ],
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (v, texto, n) in [
                        (_VistaObjetivos.porCumplir, 'Por cumplir', grupos!.porCumplir.length),
                        (_VistaObjetivos.logrados, 'Logrados', grupos.logrados.length),
                        (_VistaObjetivos.archivados, 'Archivados', _archivados.length),
                      ])
                        if (n > 0 || v == _VistaObjetivos.porCumplir)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text('$texto · $n'),
                              selected: vista == v,
                              onSelected: (_) => setState(() => _vista = v),
                            ),
                          ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ...switch (vista) {
                  _VistaObjetivos.porCumplir => [
                      if (grupos.porCumplir.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            progreso.isEmpty
                                ? 'No tienes objetivos activos. ¿Para qué quieres ahorrar ahora?'
                                : 'Cumpliste todos tus objetivos. ¿Cuál sigue?',
                            style: textos.cuerpo.copyWith(color: p.texto2),
                          ),
                        ),
                      if (vencido != null) ...[
                        Aviso(
                          tono: TonoEstado.atencion,
                          titulo: 'Pasó la fecha de ${vencido.objetivo.nombre}',
                          apoyo: 'Te faltan ${enPesos(vencido.falta)}. ¿Le das más tiempo?',
                          accion: 'Cambiar fecha',
                          onAccion: () => _editar(vencido.objetivo),
                        ),
                        const SizedBox(height: 12),
                      ],
                      for (final x in grupos.porCumplir) tarjeta(x),
                      OutlinedButton.icon(onPressed: _editar, icon: const Icon(Icons.add), label: const Text('Nuevo objetivo')),
                    ],
                  _VistaObjetivos.logrados => [
                      for (final x in grupos.logrados) tarjeta(x, alArchivar: () => _archivar(x.objetivo)),
                    ],
                  _VistaObjetivos.archivados => [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Los que ya usaste o dejaste. Tócalos para volver a activarlos.',
                          style: textos.etiqueta,
                        ),
                      ),
                      TarjetaApp.lista(renglones: [
                        for (final o in _archivados)
                          RenglonApp(emoji: o.emoji, titulo: o.nombre, monto: o.monto.formateado(), onTap: () => _editar(o)),
                      ]),
                    ],
                },
              ],
            ],
          );
    if (!widget.embebida) {
      return Scaffold(appBar: AppBar(title: const Text('Objetivos de ahorro')), body: cuerpo);
    }
    return cuerpo;
  }
}

/// Un objetivo: emoji, nombre, la cuenta donde vive, su estado, avance y
/// la frase de qué hacer.
class _TarjetaObjetivo extends StatelessWidget {
  final ProgresoObjetivo progreso;
  final PlanDeAhorro? plan;
  final Cuenta? cuenta;

  /// "Viaje · BBVA débito" si la cuenta es un apartado (spec §7.3.5).
  final String? nombreDeCuenta;
  final VoidCallback alTocar;

  /// Solo en los logrados: "Ya lo usé" lo archiva.
  final VoidCallback? alArchivar;

  const _TarjetaObjetivo({
    required this.progreso,
    required this.plan,
    required this.cuenta,
    required this.alTocar,
    this.nombreDeCuenta,
    this.alArchivar,
  });

  @override
  Widget build(BuildContext context) {
    final x = progreso;
    final p = ColoresApp.actual;
    final textos = Theme.of(context).textTheme;
    final chip = switch (x.estado) {
      EstadoObjetivo.logrado => const ChipEstado(tono: TonoEstado.exito, texto: 'Logrado'),
      EstadoObjetivo.vencido => const ChipEstado(tono: TonoEstado.atencion, texto: 'Pasó la fecha'),
      EstadoObjetivo.sinFecha => const ChipEstado(tono: TonoEstado.neutro, texto: 'Sin fecha'),
      EstadoObjetivo.enCamino => switch (plan?.porObjetivo[x.objetivo.id]?.aTiempo) {
          true => const ChipEstado(tono: TonoEstado.exito, texto: 'A tiempo'),
          false => const ChipEstado(tono: TonoEstado.atencion, texto: 'Se atrasa'),
          null => const ChipEstado(tono: TonoEstado.neutro, texto: 'Con fecha'),
        },
    };
    final color = switch (chip.tono) {
      TonoEstado.exito => p.exito,
      TonoEstado.atencion => p.atencion,
      _ => p.accion,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TarjetaApp(
        onTap: alTocar,
        etiquetaSemantica: '${x.objetivo.nombre}: ${chip.texto}. Llevas ${x.llevas.formateado()} '
            'de ${x.objetivo.monto.formateado()}. ${fraseDeObjetivo(x, plan: plan)}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: p.superficieHundida, shape: BoxShape.circle),
                  child: Text(x.objetivo.emoji, style: textos.seccion, textScaler: TextScaler.noScaling),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(x.objetivo.nombre, overflow: TextOverflow.ellipsis, style: textos.cuerpoFuerte),
                      if (cuenta != null) Text(nombreDeCuenta ?? cuenta!.nombre, style: textos.etiqueta),
                    ],
                  ),
                ),
                chip,
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(enPesos(x.llevas), style: textos.seccion),
                const SizedBox(width: 6),
                Text('de ${enPesos(x.objetivo.monto)}', style: textos.etiqueta),
              ],
            ),
            const SizedBox(height: 8),
            BarraProporcion(valor: x.avance, color: color, alto: 8),
            const SizedBox(height: 8),
            Text(fraseDeObjetivo(x, plan: plan), style: textos.etiqueta),
            if (alArchivar != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: alArchivar,
                  icon: const Icon(Icons.inventory_2_outlined, size: 18),
                  label: const Text('Ya lo usé, archivar'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

enum _VistaObjetivos { porCumplir, logrados, archivados }

/// Lo de arriba: cuánto falta en lo que no se ha cumplido y el plan de
/// ahorro (spec §7.3.3, 2026-12-10): a qué objetivo va lo que apartas este
/// ciclo y el siguiente, y si así llegas a todo. Si ya no falta nada, lo
/// logrado.
class _Resumen extends StatelessWidget {
  final List<ProgresoObjetivo> porCumplir;
  final List<ProgresoObjetivo> logrados;
  final PlanDeAhorro? plan;
  final Future<void> Function()? alIrAMeta;

  /// Edita el primero que se atrasa; `null` si ninguno.
  final VoidCallback? alCambiarFecha;

  const _Resumen({
    required this.porCumplir,
    required this.logrados,
    required this.plan,
    required this.alIrAMeta,
    required this.alCambiarFecha,
  });

  @override
  Widget build(BuildContext context) {
    final p = ColoresApp.actual;
    final textos = Theme.of(context).textTheme;
    Dinero suma(Iterable<Dinero> xs) => Dinero.suma(xs.toList());
    final sinPendientes = porCumplir.isEmpty;
    final lista = sinPendientes ? logrados : porCumplir;
    final llevas = suma(lista.map((x) => x.llevas));
    final meta = suma(lista.map((x) => x.objetivo.monto));
    final falta = suma(porCumplir.map((x) => x.falta));
    final n = porCumplir.length;
    final titulo = sinPendientes ? 'Lograste' : 'Te faltan';
    final cifra = sinPendientes ? llevas : falta;
    final apoyo = sinPendientes
        ? 'en ${logrados.length} ${logrados.length == 1 ? 'objetivo' : 'objetivos'}'
        : 'en $n ${n == 1 ? 'objetivo' : 'objetivos'} · llevas ${enPesos(llevas)} de ${enPesos(meta)}';
    final plan = this.plan;
    final nombres = {for (final x in plan?.orden ?? const <ProgresoObjetivo>[]) x.objetivo.id: x.objetivo};
    final veredicto = plan == null
        ? null
        : plan.todosATiempo
            ? 'Con ${enPesos(plan.apartadoPorCiclo)} por ciclo llegas a todo a tiempo.'
            : plan.necesarioPorCiclo == null
                ? 'Con ${enPesos(plan.apartadoPorCiclo)} por ciclo llegas a tiempo a todo lo que aún tiene fecha por venir.'
                : 'Con ${enPesos(plan.apartadoPorCiclo)} por ciclo no llegas a todo a tiempo. '
                    'Para lograrlo necesitarías unos ${enPesos(plan.necesarioPorCiclo!)} por ciclo, '
                    'o dale más tiempo a alguno.';

    List<Widget> bloque(String encabezado, CicloDelPlan c) => [
          const SizedBox(height: 10),
          Text('$encabezado: ${enPesos(c.bolsa)}', style: textos.cuerpoFuerte),
          for (final a in c.aportes)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  ExcludeSemantics(child: Text(nombres[a.objetivoId]!.emoji, style: textos.cuerpo)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(nombres[a.objetivoId]!.nombre, style: textos.cuerpo)),
                  Text(enPesos(a.monto), style: textos.cuerpo),
                ],
              ),
            ),
          if (c.sobra.esPositivo)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Te sobran ${enPesos(c.sobra)}: ya no los pide ningún objetivo.', style: textos.etiqueta),
            ),
        ];
    String leer(String encabezado, CicloDelPlan c) => '$encabezado aparta ${montoEnPalabras(c.bolsa)}: '
        '${[for (final a in c.aportes) '${montoEnPalabras(a.monto)} a ${nombres[a.objetivoId]!.nombre}'].join(', ')}';

    DateTime dia(DateTime f) => DateTime.utc(f.year, f.month, f.day);
    final diasQuedan =
        plan == null ? 0 : dia(plan.esteCiclo.ciclo.fechaFin).difference(dia(DateTime.now())).inDays + 1;
    final esteEncabezado = plan != null && diasQuedan > 0 && diasQuedan < plan.esteCiclo.ciclo.diasDelCiclo
        ? 'Este ciclo (${diasQuedan == 1 ? 'queda 1 día' : 'quedan $diasQuedan días'})'
        : 'Este ciclo';
    final siguiente = plan?.siguienteCiclo;

    return TarjetaApp(
      etiquetaSemantica: [
        '$titulo ${montoEnPalabras(cifra)} $apoyo',
        if (plan != null) ...[
          if (plan.esteCiclo.aportes.isNotEmpty) leer('Este ciclo', plan.esteCiclo),
          if (siguiente != null) leer('El siguiente', siguiente),
          veredicto!,
        ],
      ].join('. '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: textos.etiqueta),
          Text(enPesos(cifra), style: textos.titulo),
          Text(apoyo, style: textos.etiqueta),
          const SizedBox(height: 10),
          BarraProporcion(
            valor: meta.esPositivo ? (llevas.centavos / meta.centavos).clamp(0.0, 1.0) : 0,
            color: p.exito,
            alto: 8,
          ),
          if (!sinPendientes && plan == null) ...[
            const SizedBox(height: 10),
            Text(
              'Define cuánto apartas por ciclo y te decimos cuánto va a cada objetivo.',
              style: textos.cuerpo,
            ),
            if (alIrAMeta != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(onPressed: alIrAMeta, child: const Text('Definir mi meta de apartado')),
              ),
          ],
          if (plan != null) ...[
            const SizedBox(height: 14),
            Text('Tu plan de ahorro', style: textos.seccion),
            if (plan.esteCiclo.aportes.isNotEmpty) ...bloque(esteEncabezado, plan.esteCiclo),
            if (siguiente != null) ...bloque('El siguiente', siguiente),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  plan.todosATiempo ? Icons.check_circle_outline : Icons.info_outline,
                  size: 18,
                  color: plan.todosATiempo ? p.exito : p.atencion,
                ),
                const SizedBox(width: 6),
                Expanded(child: Text(veredicto!, style: textos.cuerpo)),
              ],
            ),
            if (!plan.todosATiempo && (alIrAMeta != null || alCambiarFecha != null))
              Wrap(
                spacing: 8,
                children: [
                  if (alIrAMeta != null) TextButton(onPressed: alIrAMeta, child: const Text('Apartar más')),
                  if (alCambiarFecha != null) TextButton(onPressed: alCambiarFecha, child: const Text('Cambiar fecha')),
                ],
              ),
          ],
        ],
      ),
    );
  }
}
