import 'dart:io';

import 'package:app_finanzas/core/money.dart';
import 'package:app_finanzas/domain/modelos/categoria.dart';
import 'package:app_finanzas/domain/modelos/perfil.dart';
import 'package:app_finanzas/ui/captura/pantalla_captura.dart';
import 'package:app_finanzas/ui/categorias/pantalla_categorias.dart';
import 'package:app_finanzas/ui/comun/tema.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repos_memoria.dart';

// 2026-12-12: en la captura los nombres largos se cortaban (4 columnas) y el
// campo Emoji aceptaba texto ("💡luz casa") que se encimaba con el nombre.

CategoriaVariable _var(String id, String nombre, String emoji) => CategoriaVariable(
      id: id,
      nombre: nombre,
      emoji: emoji,
      activa: true,
      esNecesaria: false,
      presupuestoMensualCentavos: const Dinero.pesos(1000),
    );

void main() {
  testWidgets('en Registrar, los nombres largos se leen completos y el emoji es uno solo', (tester) async {
    tester.view.physicalSize = const Size(375 * 3, 812 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: construirTema(),
      home: PantallaCaptura(
        perfil: const Perfil(diaCorte: 1, ingresoBaseMensual: Dinero.pesos(20000)),
        categoriaRepositorio: CategoriaRepositorioMemoria([
          _var('ent', 'Entretenimiento Departamento', '🏷️'),
          _var('serv', 'Servicios', '💡luz casa'),
          _var('gas', 'Gasolina', '🏷️⛽'),
        ]),
        movimientoRepositorio: MovimientoRepositorioMemoria([]),
        reglasAprendidasRepositorio: ReglasAprendidasRepositorioMemoria(),
        cicloRepositorio: CicloRepositorioMemoria(),
        documentos: Directory.systemTemp,
      ),
    ));
    await tester.pumpAndSettle();

    // La fuente de las pruebas es mucho más ancha que la real: se revisa el
    // espacio, no el corte. Antes eran ~70 px y un renglón.
    final nombre = find.text('Entretenimiento Departamento');
    expect(tester.widget<Text>(nombre).maxLines, 2);
    expect(tester.renderObject<RenderParagraph>(nombre).size.width, greaterThanOrEqualTo(108));
    expect(find.text('💡'), findsOneWidget);
    expect(find.text('⛽'), findsOneWidget);
    expect(find.textContaining('luz casa'), findsNothing);
  });

  testWidgets('Categorías ofrece ponerles emoji y el texto del emoji pasa al nombre', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 1200 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = CategoriaRepositorioMemoria([
      _var('gas', 'Gasolina', '🏷️⛽'),
      _var('dep', 'Depto', '🏷️Internet'),
      _var('auto', 'Auto', '🚗'),
    ]);
    await tester.pumpWidget(MaterialApp(
      theme: construirTema(),
      home: PantallaCategorias(
        categoriaRepositorio: repo,
        movimientoRepositorio: MovimientoRepositorioMemoria([]),
        reglasAprendidasRepositorio: ReglasAprendidasRepositorioMemoria(),
        cicloRepositorio: CicloRepositorioMemoria(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('2 categorías sin un emoji claro'), findsOneWidget);
    await tester.tap(find.text('Ponerles emoji'));
    await tester.pumpAndSettle();
    expect(find.text('Depto · Internet'), findsOneWidget);
    // Deja Gasolina como estaba.
    await tester.tap(find.text('Gasolina').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cambiar 1 categoría'));
    await tester.pumpAndSettle();

    final porId = {for (final c in await repo.listarTodas()) c.id: c};
    expect((porId['dep']!.emoji, porId['dep']!.nombre), ('📶', 'Depto · Internet'));
    expect(porId['gas']!.emoji, '🏷️⛽');
    expect(find.text('Listo, cambiaste 1 categoría'), findsOneWidget);
    expect(find.text('1 categoría sin un emoji claro'), findsOneWidget);
  });
}
