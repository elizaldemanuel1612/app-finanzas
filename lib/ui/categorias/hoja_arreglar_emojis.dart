import 'package:flutter/material.dart';

import '../../data/repositorios/categoria_repositorio.dart';
import '../../domain/importacion/emoji_sugerido.dart';
import '../comun/hoja.dart';
import '../comun/tema.dart';

/// "Ponerles emoji" (2026-12-12): las categorías con 🏷️, con texto o con
/// varios emojis en el campo, con el emoji que se les sugiere. Todas van
/// marcadas; el usuario quita las que no quiera. Regresa cuántas cambió.
Future<int?> mostrarHojaArreglarEmojis(
  BuildContext context, {
  required List<ArregloDeEmoji> arreglos,
  required CategoriaRepositorio categoriaRepositorio,
}) =>
    mostrarHoja<int>(
      context,
      builder: (_) => _HojaArreglarEmojis(arreglos: arreglos, repositorio: categoriaRepositorio),
    );

class _HojaArreglarEmojis extends StatefulWidget {
  final List<ArregloDeEmoji> arreglos;
  final CategoriaRepositorio repositorio;

  const _HojaArreglarEmojis({required this.arreglos, required this.repositorio});

  @override
  State<_HojaArreglarEmojis> createState() => _HojaArreglarEmojisState();
}

class _HojaArreglarEmojisState extends State<_HojaArreglarEmojis> {
  late final Set<String> _marcadas = {for (final a in widget.arreglos) a.categoria.id};
  bool _guardando = false;

  Future<void> _aplicar() async {
    setState(() => _guardando = true);
    var cambiadas = 0;
    for (final a in widget.arreglos) {
      if (!_marcadas.contains(a.categoria.id)) continue;
      await widget.repositorio.guardar(conEmojiYNombre(a.categoria, emoji: a.emoji, nombre: a.nombre));
      cambiadas++;
    }
    if (mounted) Navigator.of(context).pop(cambiadas);
  }

  @override
  Widget build(BuildContext context) {
    final textos = Theme.of(context).textTheme;
    final n = _marcadas.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Ponerles emoji', style: textos.seccion),
            const SizedBox(height: 4),
            Text(
              'Así las distingues de un vistazo al registrar. Quita las que quieras dejar como están; '
              'si el emoji tenía texto, pasa al nombre.',
              style: textos.etiqueta,
            ),
            const SizedBox(height: 8),
            for (final a in widget.arreglos)
              CheckboxListTile(
                value: _marcadas.contains(a.categoria.id),
                onChanged: (v) => setState(() => v == true ? _marcadas.add(a.categoria.id) : _marcadas.remove(a.categoria.id)),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                secondary: Text(a.emoji, style: textos.seccion),
                title: Text(a.nombre),
                subtitle: Text('Antes: ${a.categoria.emoji} ${a.categoria.nombre}', maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: _guardando || n == 0 ? null : _aplicar,
              child: Text(n == 1 ? 'Cambiar 1 categoría' : 'Cambiar $n categorías'),
            ),
          ],
        ),
      ),
    );
  }
}
