import 'package:app_finanzas/domain/importacion/emoji_sugerido.dart';
import 'package:app_finanzas/core/money.dart';
import 'package:app_finanzas/domain/modelos/categoria.dart';
import 'package:test/test.dart';

CategoriaVariable _var(String nombre, String emoji) => CategoriaVariable(
      id: nombre,
      nombre: nombre,
      emoji: emoji,
      activa: true,
      esNecesaria: true,
      presupuestoMensualCentavos: const Dinero.pesos(500),
    );

void main() {
  test('sugiere por palabra clave, sin importar acentos ni mayúsculas', () {
    expect(sugerirEmoji('Super/Comida'), '🛒');
    expect(sugerirEmoji('Salidas/Diversión'), '🍿');
    expect(sugerirEmoji('Auto operación'), '🚗');
    expect(sugerirEmoji('Seguro del auto'), '🛡️');
    expect(sugerirEmoji('Gym'), '🏋️');
    expect(sugerirEmoji('MEDICINAS'), '💊');
    expect(sugerirEmoji('Cuidado personal'), '💇');
  });

  test('las claves cortas solo cuentan como palabra completa', () {
    expect(sugerirEmoji('Gastos varios'), emojiPorDefecto);
    expect(sugerirEmoji('Gas'), '🔥');
    expect(sugerirEmoji('Barbería'), emojiPorDefecto);
  });

  test('sin coincidencia, el emoji por defecto', () {
    expect(sugerirEmoji('Varios'), emojiPorDefecto);
    expect(sugerirEmoji(''), emojiPorDefecto);
  });

  test('separa el emoji pegado al inicio del nombre', () {
    expect(separarEmojiDelNombre('🛒 Súper'), (emoji: '🛒', nombre: 'Súper'));
    expect(separarEmojiDelNombre('🏋️Gym'), (emoji: '🏋️', nombre: 'Gym'));
  });

  test('sin emoji, o con símbolos sueltos, deja el nombre igual', () {
    expect(separarEmojiDelNombre(' Súper '), (emoji: null, nombre: 'Súper'));
    expect(separarEmojiDelNombre('- Varios'), (emoji: null, nombre: '- Varios'));
    expect(separarEmojiDelNombre('🛒'), (emoji: null, nombre: '🛒'));
    expect(separarEmojiDelNombre(''), (emoji: null, nombre: ''));
  });

  group('un solo emoji por categoría (2026-12-12)', () {
    test('encuentra emojis completos, con tono, uniones, banderas y teclas', () {
      expect(emojisEn('💡luz casa'), ['💡']);
      expect(emojisEn('🏷️⛽'), ['🏷️', '⛽']);
      expect(emojisEn('👨‍👩‍👧 👍🏽 🇲🇽 1️⃣'), ['👨‍👩‍👧', '👍🏽', '🇲🇽', '1️⃣']);
      expect(emojisEn('Internet 2'), isEmpty);
      expect(textoSinEmojis('🏷️ Int ernet  '), 'Int ernet');
    });

    test('el campo se queda con el último emoji elegido; al guardar sin emoji, el sugerido', () {
      expect(soloUnEmoji('🛒⛽'), '⛽');
      expect(soloUnEmoji('luz'), '');
      expect(emojiParaGuardar('💡 luz', 'Servicios'), '💡');
      expect(emojiParaGuardar('', 'Gasolina'), '⛽');
      expect(emojiParaGuardar('casa', 'Varios'), emojiPorDefecto);
      expect(emojiParaMostrar('🏷️⛽'), '⛽');
      expect(emojiParaMostrar('💡luz casa'), '💡');
      expect(emojiParaMostrar('📥'), '📥');
      expect(emojiParaMostrar('Internet'), emojiPorDefecto);
    });

    test('propone arreglar las de 🏷️, las de texto y las de varios emojis; el texto pasa al nombre', () {
      final arreglos = arreglosDeEmoji([
        _var('Gasolina', '🏷️⛽'),
        _var('Despensa', '🏷️'),
        _var('Depto', '🏷️Internet'),
        _var('Servicios', '💡luz casa'),
        _var('Súper', '📥'),
        _var('Luz', '💡 luz'),
        _var('Varios', '🏷️'), // nada que sugerir
        _var('Auto', '🚗'), // ya está bien
      ]);
      expect([for (final a in arreglos) (a.categoria.nombre, a.emoji, a.nombre)], [
        ('Gasolina', '⛽', 'Gasolina'),
        ('Despensa', '🛒', 'Despensa'),
        ('Depto', '📶', 'Depto · Internet'),
        ('Servicios', '💡', 'Servicios · luz casa'),
        ('Súper', '🛒', 'Súper'),
        ('Luz', '💡', 'Luz'),
      ]);
    });

    test('cambia emoji y nombre sin tocar lo demás, fija o variable', () {
      final fija = CategoriaFija(
        id: 'renta',
        nombre: 'Renta',
        emoji: '🏷️',
        activa: false,
        esNecesaria: true,
        montoFijoCentavos: const Dinero.pesos(9600),
        diaDelCiclo: 3,
      );
      final nueva = conEmojiYNombre(fija, emoji: '🏠', nombre: 'Renta depa') as CategoriaFija;
      expect((nueva.id, nueva.emoji, nueva.nombre, nueva.activa, nueva.esNecesaria, nueva.montoFijoCentavos, nueva.diaDelCiclo),
          ('renta', '🏠', 'Renta depa', false, true, const Dinero.pesos(9600), 3));
      final variable = conEmojiYNombre(_var('Auto', '🏷️'), emoji: '🚗', nombre: 'Auto') as CategoriaVariable;
      expect((variable.emoji, variable.presupuestoMensualCentavos), ('🚗', const Dinero.pesos(500)));
    });
  });
}
