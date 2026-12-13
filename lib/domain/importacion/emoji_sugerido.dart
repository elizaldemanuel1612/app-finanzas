import '../modelos/categoria.dart';
import '../clasificacion/normalizacion_texto.dart';

/// Emoji que se pone a una categoría nueva cuando el CSV no trae uno: el
/// mismo que usa "Nueva categoría" por defecto.
const emojiPorDefecto = '🏷️';

/// El emoji que se ponía a toda categoría creada al importar antes del
/// 2026-10-29. Una categoría que todavía lo tiene recibe el emoji del CSV
/// (o el sugerido) al volver a importar.
const emojiImportadoAntiguo = '📥';

/// Palabras clave (sin acentos, en minúsculas) → emoji. Gana la primera que
/// aparezca en el nombre, así que las más específicas van antes ("auto
/// seguro" es seguro antes que auto).
const _emojiPorPalabra = [
  ('seguro', '🛡️'),
  ('gasolina', '⛽'),
  ('uber', '🚕'),
  ('taxi', '🚕'),
  ('transporte', '🚌'),
  ('estacionamiento', '🅿️'),
  ('auto', '🚗'),
  ('carro', '🚗'),
  ('coche', '🚗'),
  ('vivienda', '🏠'),
  ('renta', '🏠'),
  ('casa', '🏠'),
  ('hipoteca', '🏠'),
  ('luz', '💡'),
  ('agua', '🚰'),
  ('gas', '🔥'),
  ('internet', '📶'),
  ('telefono', '📱'),
  ('celular', '📱'),
  ('servicio', '🧾'),
  ('super', '🛒'),
  ('despensa', '🛒'),
  ('mandado', '🛒'),
  ('restaurante', '🍽️'),
  ('comida', '🍽️'),
  ('cafe', '☕'),
  ('salida', '🍿'),
  ('diversion', '🍿'),
  ('cine', '🎬'),
  ('entretenimiento', '🎬'),
  ('bar', '🍻'),
  ('gym', '🏋️'),
  ('gimnasio', '🏋️'),
  ('deporte', '⚽'),
  ('salud', '💊'),
  ('medic', '💊'),
  ('farmacia', '💊'),
  ('doctor', '🩺'),
  ('hijo', '👶'),
  ('bebe', '👶'),
  ('escuela', '🎒'),
  ('colegiatura', '🎒'),
  ('educacion', '📚'),
  ('curso', '📚'),
  ('libro', '📚'),
  ('suscripcion', '🎵'),
  ('streaming', '🎵'),
  ('netflix', '🎵'),
  ('spotify', '🎵'),
  ('ropa', '👕'),
  ('zapato', '👟'),
  ('viaje', '✈️'),
  ('vacacion', '✈️'),
  ('mascota', '🐶'),
  ('perro', '🐶'),
  ('gato', '🐱'),
  ('veterinari', '🐶'),
  ('regalo', '🎁'),
  ('belleza', '💇'),
  ('cuidado personal', '💇'),
  ('hogar', '🛋️'),
  ('mantenimiento', '🔧'),
  ('tarjeta', '💳'),
  ('credito', '💳'),
  ('deuda', '💳'),
  ('prestamo', '💳'),
  ('ahorro', '🐷'),
  ('inversion', '📈'),
  ('donativo', '🤝'),
  ('impuesto', '🏛️'),
];

/// Sugiere un emoji para una categoría a partir de su nombre ("Super/Comida"
/// → 🛒). [emojiPorDefecto] si ninguna palabra clave aparece.
///
/// Compara por palabra: la clave debe ser el inicio de una palabra del
/// nombre ("salida" calza con "Salidas"), y las de [_palabrasExactas],
/// la palabra completa — si no, "Gastos varios" sería 🔥 por "gas".
String sugerirEmoji(String nombreCategoria) {
  final nombre = normalizarTexto(nombreCategoria);
  final palabras = nombre.split(RegExp(r'[^a-zñ0-9]+')).where((p) => p.isNotEmpty).toList();
  for (final (clave, emoji) in _emojiPorPalabra) {
    final calza = clave.contains(' ')
        ? nombre.contains(clave)
        : palabras.any((p) => _palabrasExactas.contains(clave) ? p == clave : p.startsWith(clave));
    if (calza) return emoji;
  }
  return emojiPorDefecto;
}

const _palabrasExactas = {'gas', 'bar', 'luz'};

final _inicioNoTexto = RegExp(r'^[^\p{L}\p{N}]+', unicode: true);

/// Separa un emoji pegado al inicio del nombre ("🛒 Súper" → 🛒 y "Súper"),
/// como lo escriben muchas hojas y las IA. Si no hay, el emoji es `null`.
({String? emoji, String nombre}) separarEmojiDelNombre(String texto) {
  final limpio = texto.trim();
  final prefijo = _inicioNoTexto.firstMatch(limpio)?.group(0);
  if (prefijo == null) return (emoji: null, nombre: limpio);
  final emoji = prefijo.trim();
  final nombre = limpio.substring(prefijo.length).trim();
  // Solo símbolos sueltos ("-", "#") no son un emoji: se deja el texto igual.
  if (emoji.isEmpty || nombre.isEmpty || !_esEmoji(emoji)) return (emoji: null, nombre: limpio);
  return (emoji: emoji, nombre: nombre);
}

/// Un emoji es de fuera del ASCII; con eso basta para no confundir un
/// guion o un numeral con un emoji.
bool _esEmoji(String texto) => texto.runes.any((r) => r > 0x7F);

// Un solo emoji por categoría (2026-12-12). El campo "Emoji" aceptaba
// cualquier texto: "💡luz casa" o "🏷️Internet" se pintaban en letras grandes
// dentro del círculo y se enciman con el nombre.

/// Un emoji completo: banderas, teclas (1️⃣), y los que llevan tono de piel o
/// se unen con otros (👨‍👩‍👧).
final _emoji = RegExp(
  // El analizador no conoce estas propiedades de Unicode, pero la VM y el
  // navegador (JavaScript con la bandera u) sí: lo vigila la prueba.
  // ignore: valid_regexps
  r'(?:\p{Regional_Indicator}{2}|[#*0-9]️?⃣|'
  r'\p{Extended_Pictographic}(?:️|\p{Emoji_Modifier})?'
  r'(?:‍\p{Extended_Pictographic}(?:️|\p{Emoji_Modifier})?)*)',
  unicode: true,
);

/// Los emojis de [texto], en orden.
List<String> emojisEn(String texto) => [for (final m in _emoji.allMatches(texto)) m.group(0)!];

/// [texto] sin emojis ni espacios de sobra ("💡luz casa" → "luz casa").
String textoSinEmojis(String texto) =>
    texto.replaceAll(_emoji, ' ').replaceAll('️', '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// Lo que se puede poner en el campo "Emoji" al escribir: solo el último
/// emoji (el que se acaba de elegir); vacío si no hay ninguno.
String soloUnEmoji(String texto) {
  final emojis = emojisEn(texto);
  return emojis.isEmpty ? '' : emojis.last;
}

/// El emoji que se pinta: el primero que diga algo (no 🏷️ ni 📥) o, si no,
/// el primero; [emojiPorDefecto] si no hay ninguno. Así una categoría
/// guardada con texto en el emoji no se encima con su nombre.
String emojiParaMostrar(String guardado) {
  final emojis = emojisEn(guardado);
  if (emojis.isEmpty) return emojiPorDefecto;
  return emojis.firstWhere((e) => !_esGenerico(e), orElse: () => emojis.first);
}

/// El emoji con que se guarda una categoría: el que se escribió o, si no
/// hay, el sugerido por su nombre.
String emojiParaGuardar(String escrito, String nombre) {
  final emojis = emojisEn(escrito);
  return emojis.isEmpty ? sugerirEmoji(nombre) : emojis.first;
}

/// Un emoji que no dice nada de la categoría.
bool _esGenerico(String emoji) => emoji == emojiPorDefecto || emoji == emojiImportadoAntiguo;

/// Cómo dejar una categoría con un emoji claro: [emoji] y [nombre] nuevos.
typedef ArregloDeEmoji = ({Categoria categoria, String emoji, String nombre});

/// Las categorías a las que conviene cambiarles el emoji (2026-12-12): las de
/// 🏷️ o 📥 cuyo nombre sugiere uno, y las que tienen texto o varios emojis
/// en el campo. El texto que estaba en el emoji ("Internet") se agrega al
/// nombre para no perderlo ("Depto · Internet").
List<ArregloDeEmoji> arreglosDeEmoji(List<Categoria> categorias) => [
      for (final c in categorias) ?_arregloDe(c),
    ];

ArregloDeEmoji? _arregloDe(Categoria c) {
  final propios = emojisEn(c.emoji).where((e) => !_esGenerico(e)).toList();
  final texto = textoSinEmojis(c.emoji);
  final emoji = propios.isNotEmpty ? propios.first : sugerirEmoji('$texto ${c.nombre}');
  final yaLoDice = texto.isEmpty || normalizarTexto(c.nombre).contains(normalizarTexto(texto));
  final nombre = yaLoDice ? c.nombre : '${c.nombre} · $texto';
  if (emoji == c.emoji && nombre == c.nombre) return null;
  return (categoria: c, emoji: emoji, nombre: nombre);
}

/// [c] con otro emoji y nombre; todo lo demás igual.
Categoria conEmojiYNombre(Categoria c, {required String emoji, required String nombre}) => switch (c) {
      CategoriaFija() => CategoriaFija(
          id: c.id,
          nombre: nombre,
          emoji: emoji,
          activa: c.activa,
          esNecesaria: c.esNecesaria,
          montoFijoCentavos: c.montoFijoCentavos,
          diaDelCiclo: c.diaDelCiclo,
        ),
      CategoriaVariable() => CategoriaVariable(
          id: c.id,
          nombre: nombre,
          emoji: emoji,
          activa: c.activa,
          esNecesaria: c.esNecesaria,
          presupuestoMensualCentavos: c.presupuestoMensualCentavos,
        ),
    };
