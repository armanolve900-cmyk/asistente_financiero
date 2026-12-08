/// Representa el resultado de detectar una moneda o un billete en un cuadro de visión.
class DeteccionMoneda {
  /// Etiqueta cruda devuelta por el modelo (por ejemplo, 'Moneda_5' o '100').
  final String etiqueta;

  /// Valor numérico entero en pesos mexicanos (0 si no corresponde a un valor monetario).
  final int valorPesos;

  /// Nivel de certeza o confianza de la detección (usualmente entre 0.0 y 1.0).
  final double confianza;

  /// Constructor constante para crear instancias inmutables de forma eficiente.
  const DeteccionMoneda({
    required this.etiqueta,
    required this.valorPesos,
    required this.confianza,
  });

  /// Traduce la etiqueta del modelo (ej. 'Moneda_5') a un texto claro para UI y voz.
  String get textoAmigable => traducirEtiqueta(etiqueta);

  /// Crea una instancia calculando automáticamente el valor en pesos desde la etiqueta.
  factory DeteccionMoneda.desdeEtiqueta({
    required String etiqueta,
    required double confianza,
  }) {
    return DeteccionMoneda(
      etiqueta: etiqueta,
      valorPesos: calcularValorPesos(etiqueta),
      confianza: confianza,
    );
  }

  /// Convierte una etiqueta técnica del modelo en una descripción legible en español.
  static String traducirEtiqueta(String label) {
    switch (label) {
      case 'Moneda_1':
        return 'Moneda de 1 peso';
      case 'Moneda_2':
        return 'Moneda de 2 pesos';
      case 'Moneda_5':
        return 'Moneda de 5 pesos';
      case 'Moneda_10':
        return 'Moneda de 10 pesos';
      case 'Moneda_20':
        return 'Moneda de 20 pesos';
      case '50':
        return 'Billete de 50 pesos';
      case '100':
        return 'Billete de 100 pesos';
      case '200':
        return 'Billete de 200 pesos';
      case '500':
        return 'Billete de 500 pesos';
      // Evita anunciar o mostrar texto si la etiqueta es solo un cuadro delimitador genérico.
      case 'Bounding-Box':
        return '';
      // Si llega una etiqueta desconocida, se devuelve tal cual para no perder información.
      default:
        return label;
    }
  }

  /// Obtiene el valor numérico en pesos asociado a la etiqueta del modelo.
  static int calcularValorPesos(String label) {
    switch (label) {
      case 'Moneda_1':
        return 1;
      case 'Moneda_2':
        return 2;
      case 'Moneda_5':
        return 5;
      case 'Moneda_10':
        return 10;
      case 'Moneda_20':
        return 20;
      case '50':
        return 50;
      case '100':
        return 100;
      case '200':
        return 200;
      case '500':
        return 500;
      // Devuelve 0 para etiquetas no monetarias o desconocidas y evitar alterar totales.
      default:
        return 0;
    }
  }
}