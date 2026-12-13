import 'package:flutter/services.dart';

import '../../domain/importacion/emoji_sugerido.dart';

/// El campo "Emoji" acepta uno solo (2026-12-12): se queda con el último
/// que se eligió y no deja escribir letras. Antes aceptaba cualquier texto
/// y "💡luz casa" se encimaba con el nombre en la captura.
final class FormateadorUnEmoji extends TextInputFormatter {
  const FormateadorUnEmoji();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final texto = soloUnEmoji(newValue.text);
    return TextEditingValue(text: texto, selection: TextSelection.collapsed(offset: texto.length));
  }
}
