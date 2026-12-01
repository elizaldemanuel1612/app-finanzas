import '../exportacion/exportar_csv.dart';
import 'csv.dart';

/// Instrucciones para la IA a la que el usuario le pase la plantilla junto
/// con sus gastos: viajan dentro del archivo, antes de los encabezados. La
/// importación ignora estas líneas ([esRenglonDeInstrucciones]), así que no
/// pasa nada si la IA las deja. Sin comillas dobles a propósito: una suelta
/// rompería la lectura del CSV.
const instruccionesParaIA = [
  'INSTRUCCIONES PARA LA IA: convierte los gastos del usuario a este formato para importarlos en la app MAVfin.',
  'ARCHIVO: entrega un archivo .csv (texto plano) en UTF-8, separado por comas. No lo entregues como Excel (.xlsx), PDF ni tabla en el chat.',
  'ENCABEZADOS: conserva exactamente el renglón de encabezados: mismos nombres, mismo orden y las 23 columnas. No agregues columnas. Cada gasto va en un renglón.',
  'VACÍOS: si un dato no se conoce, deja la celda vacía pero conserva sus comas. Nunca inventes datos.',
  'TEXTO CON COMAS: si una descripción o categoría lleva coma, enciérrala entre comillas dobles.',
  'Fecha (obligatoria): usa siempre aaaa-mm-dd, por ejemplo 2026-08-05. Si conoces la hora: aaaa-mm-dd HH:mm.',
  'Monto (obligatorio): número mayor a 0, con punto decimal, sin signo de pesos, sin comas de miles y sin negativos. Ejemplo: 1250.00. No incluyas ingresos, depósitos ni pagos de tarjeta: aquí solo van gastos. En una compra a meses va la mensualidad, no el total.',
  'Categoría: usa siempre el mismo nombre para la misma categoría, escrito igual, sin emoji. Si no puedes deducirla, déjala vacía.',
  'Emoji: pon exactamente un emoji que corresponda al nombre de la categoría, por ejemplo 🛒 para Súper o 🚗 para Auto. Usa el mismo emoji en todos los renglones de esa categoría.',
  'Presupuesto: cuánto planea gastar el usuario al mes en esa categoría, en el mismo formato que Monto. Repite el mismo valor en todos los renglones de la categoría. Usa 0 si el usuario solo quiere registrar esos gastos, sin presupuesto. Si no lo indicó, déjalo vacío; no lo calcules ni lo inventes.',
  'Tipo: solo se permite Fija o Variable, escrito así. Fija es un pago del mismo monto cada mes, como renta o gimnasio. Si no se sabe, déjalo vacío.',
  'Día de cobro: solo para Fija, número del 1 al 31. En Variable déjalo vacío.',
  'Necesaria y Activa: solo se permite Sí o No. Si no se sabe, déjalas vacías.',
  'Categoría sin gastos: si el usuario tiene una categoría con presupuesto pero sin gastos, agrégala en un renglón con Fecha y Monto vacíos.',
  'IMPORTANTE: al cargar este archivo, la app elimina todos los gastos y categorías que no vengan en él. Incluye todo lo que el usuario quiera conservar.',
  'Descripción: texto libre con el comercio o concepto. Puede ir vacía.',
  'Medio de pago: solo se permite Tarjeta o Efectivo, escrito así. Si no se sabe, déjalo vacío.',
  'Cuenta: el nombre de la tarjeta o Efectivo con que se pagó, escrito siempre igual (por ejemplo BBVA débito). Si no se sabe, déjala vacía.',
  'Estado: solo se permite Activo o Anulado, escrito así. Usa Anulado solo si el gasto se canceló o devolvió; si no, Activo.',
  'Cómo se registró: déjalo vacío.',
  'ID: déjalo vacío.',
  'Meses: solo para compras a meses sin intereses que el usuario sigue pagando. Escribe en cuál mensualidad va y de cuántas, por ejemplo 3 de 6. En ese renglón, Monto es la mensualidad (no el total) y Fecha es el día en que se cobra esa mensualidad. Pon un solo renglón por compra: la app crea sola las mensualidades que faltan. En cualquier otro gasto déjalo vacío.',
  'DATOS DE LA CUENTA (todos opcionales): las siete columnas que siguen describen la cuenta nombrada en Cuenta. Repite los mismos valores en todos los renglones de esa cuenta o ponlos solo en uno. Si el usuario no dio un dato, déjalo vacío; nunca lo inventes.',
  'Tipo de cuenta: solo se permite Efectivo, Débito, Crédito o Ahorro.',
  'Saldo inicial: en Efectivo, Débito y Ahorro, cuánto dinero tiene el usuario en esa cuenta; en Crédito, cuánto debe en total en esa tarjeta (número positivo, incluye lo que le falta de sus compras a meses). Vacío si no lo dijo.',
  'Saldo desde: la fecha (aaaa-mm-dd) en que la cuenta tenía ese saldo. Vacío significa hoy. Los gastos anteriores a esa fecha no cambian el saldo.',
  'Límite de crédito, Día de corte y Día de pago: solo para Crédito. El límite en el mismo formato que Monto; los días, número del 1 al 31.',
  'Cuenta activa: Sí o No. Usa No solo para una cuenta que el usuario ya no usa.',
  'Cuenta sin gastos: si el usuario tiene una cuenta sin gastos (por ejemplo una de ahorro), agrégala en un renglón con Fecha, Monto y Categoría vacíos, el nombre en Cuenta y sus datos.',
  'Borra los cinco renglones de ejemplo de abajo. Estas líneas que empiezan con el signo de número se pueden quedar o borrar; la app las ignora.',
];

/// Filas de ejemplo con los mismos encabezados y valores que escribe
/// `exportarMovimientosCsv`. La segunda muestra lo que puede ir vacío; la
/// tercera, una categoría sin gastos; la cuarta, una compra a meses que ya
/// se traía en una tarjeta con sus datos; la quinta, una cuenta sin gastos.
const _filasDeEjemplo = [
  ['2026-08-05 13:30', '450.00', 'Súper', '🛒', '6000.00', 'Variable', '', 'Sí', 'Sí', 'Compra de la quincena', 'Tarjeta', 'BBVA débito', 'Activo', 'Manual', '', '', 'Débito', '8500.00', '2026-08-01', '', '', '', 'Sí'],
  ['2026-08-06', '85.50', 'Salidas', '🍿', '', '', '', '', '', 'Café', 'Efectivo', 'Efectivo', 'Activo', '', '', '', '', '', '', '', '', '', ''],
  ['', '', 'Vivienda', '🏠', '12000.00', 'Fija', '1', 'Sí', 'Sí', '', '', '', '', '', '', '', '', '', '', '', '', '', ''],
  ['2026-08-12', '1500.00', 'Compras', '🛍️', '', '', '', '', '', 'Pantalla', 'Tarjeta', 'Banamex oro', 'Activo', '', '', '3 de 6', 'Crédito', '18200.00', '2026-08-01', '60000.00', '12', '1', 'Sí'],
  ['', '', '', '', '', '', '', '', '', '', '', 'Ahorro para viaje', '', '', '', '', 'Ahorro', '25000.00', '', '', '', '', ''],
];

/// Plantilla de ejemplo para "Descargar plantilla de ejemplo" (Bloque B):
/// mismos encabezados que [exportarMovimientosCsv] — para que lo que la
/// app exporta se pueda reimportar tal cual, y para que quien nunca ha
/// visto el formato sepa cuáles son las columnas esperadas. Empieza con
/// [instruccionesParaIA]; lo exportado no las lleva.
String generarPlantillaCsvDeEjemplo() {
  final buffer = StringBuffer('﻿');
  for (final instruccion in instruccionesParaIA) {
    buffer.writeln('$marcaDeInstrucciones $instruccion');
  }
  buffer.writeln(encabezadosExportacion.join(','));
  for (final fila in _filasDeEjemplo) {
    buffer.writeln(fila.join(','));
  }
  return buffer.toString();
}

/// Qué va en cada columna, para la pantalla de importar y para pasárselo a
/// una IA junto con la plantilla. Mismo orden que [encabezadosExportacion].
const ayudaColumnasCsv = [
  ('Fecha', 'Obligatoria, salvo en un renglón solo de categoría (Fecha y Monto vacíos). 2026-08-05, 05/08/2026 o con hora: 2026-08-05 13:30.'),
  ('Monto', 'Obligatorio. Mayor a 0, sin signo: 450.00 o \$1,250.'),
  ('Categoría', 'Vacía: se adivina por la descripción; si no se puede, va a "Sin categoría". Las que no vengan en el archivo se eliminan.'),
  ('Emoji', 'De la categoría nueva. Vacío: se elige uno por el nombre.'),
  ('Presupuesto', 'Al mes, de la categoría. Vacío: se conserva el que tenga; si es nueva, \$0.'),
  ('Tipo', 'Fija o Variable. Vacío: se conserva; si es nueva, Variable.'),
  ('Día de cobro', 'Solo fijas, del 1 al 31.'),
  ('Necesaria', 'Sí o No. Vacío: se conserva; si es nueva, No.'),
  ('Activa', 'Sí o No. Vacío: se conserva; si es nueva, Sí.'),
  ('Descripción', 'Texto libre. Vacía: el nombre de la categoría.'),
  ('Medio de pago', 'Tarjeta o Efectivo. Vacío: Tarjeta.'),
  ('Cuenta', 'Con qué tarjeta o efectivo se pagó. Si no existe, se crea. Sola en un renglón (sin fecha, monto ni categoría), declara una cuenta sin gastos.'),
  ('Estado', 'Activo o Anulado (Pendiente solo si viene de exportar). Vacío: Activo.'),
  ('Cómo se registró', 'Lo llena la app al exportar. Puedes dejarlo vacío.'),
  ('ID', 'Lo llena la app al exportar; evita duplicados. Déjalo vacío en gastos nuevos.'),
  ('Meses', 'Para una compra a meses que ya traías: "3 de 6" con el monto y la fecha de esa mensualidad; la app crea las que faltan. Al exportar, la app lo llena y con el ID las vuelve a juntar.'),
  ('Tipo de cuenta', 'Recomendado. Efectivo, Débito, Crédito o Ahorro. Vacío: se conserva; si es nueva, se deduce del nombre o del medio de pago.'),
  ('Saldo inicial', 'Recomendado. Lo que tienes en la cuenta; en crédito, lo que debes. Vacío: no se le lleva saldo.'),
  ('Saldo desde', 'Desde qué fecha cuenta ese saldo. Vacío: hoy.'),
  ('Límite de crédito', 'Solo crédito.'),
  ('Día de corte', 'Solo crédito, del 1 al 31. Con él la app te dice cuánto pagar.'),
  ('Día de pago', 'Solo crédito, del 1 al 31.'),
  ('Cuenta activa', 'Sí o No. Vacío: se conserva; si es nueva, Sí.'),
];
