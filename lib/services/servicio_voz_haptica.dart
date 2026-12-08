import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:vibration/vibration.dart';
import '../models/deteccion_moneda.dart';

/// Gestiona la síntesis de voz (TTS) y la respuesta háptica (vibración)
/// para evitar anuncios repetitivos o molestos durante el stream de cámara.
class ServicioVozHaptica {
  // Motor de texto a voz de Flutter.
  final FlutterTts _tts = FlutterTts();

  // Tiempo mínimo entre repeticiones de un mismo mensaje en modo individual.
  final Duration cooldown;

  // Último texto anunciado para evitar repetir exactamente lo mismo sin cambios.
  String _ultimoAnuncio = '';

  // Marca de tiempo del último anuncio emitido.
  DateTime _ultimaVezHablado = DateTime.fromMillisecondsSinceEpoch(0);

  // Total en pesos calculado en el último cuadro con detecciones válidas.
  int _ultimoTotalCuadro = 0;

  // Firma textual de las piezas detectadas en el cuadro anterior para detectar cambios.
  String? _ultimaFirmaPiezas;

  // Contador de cuadros consecutivos sin monedas/billetes válidos.
  int _cuadrosSinDeteccion = 0;

  ServicioVozHaptica({
    this.cooldown = const Duration(milliseconds: 2500),
  });

  /// Expone la última suma calculada para reflejarla en la interfaz.
  int get ultimoTotalCuadro => _ultimoTotalCuadro;

  /// Configura idioma, velocidad, tono y espera de finalización del TTS.
  Future<void> inicializar() async {
    try {
      await _tts.setLanguage('es-MX');
      await _tts.setSpeechRate(0.5); // Ritmo moderado, más claro para accesibilidad.
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(true); // Espera a que termine de hablar.
    } catch (_) {
      // Ignora errores si el motor TTS no está disponible en el dispositivo/emulador.
    }
  }

  /// Reinicia el estado de historial y totales (útil al cambiar de modo).
  void limpiarHistorialAnuncio() {
    _ultimoAnuncio = '';
    _ultimoTotalCuadro = 0;
    _ultimaFirmaPiezas = null;
    _cuadrosSinDeteccion = 0;
  }

  /// Reproduce un mensaje de voz si el texto contiene caracteres visibles.
  Future<void> hablarAviso(String texto) async {
    if (texto.trim().isEmpty) return;
    try {
      await _tts.speak(texto);
    } catch (_) {}
  }

  /// Emite una vibración corta de confirmación en dispositivos móviles con vibrador.
  Future<void> vibrarConfirmacion() async {
    if (kIsWeb) return;
    try {
      final tieneVibrador = await Vibration.hasVibrator();
      if (tieneVibrador == true) {
        await Vibration.vibrate(duration: 80);
      }
    } catch (_) {}
  }

  /// Evalúa las detecciones del cuadro actual y decide si corresponde vibrar y hablar.
  /// Devuelve el texto anunciado o `null` si se omitió el anuncio.
  Future<String?> anunciarSiCorresponde({
    required List<DeteccionMoneda> detecciones,
    required bool modoSumaAcumulada,
    double umbralConfianza = 0.40,
  }) async {
    // Filtra solo detecciones con confianza suficiente y valor monetario positivo.
    final validas = detecciones
        .where((d) => d.confianza >= umbralConfianza && d.valorPesos > 0)
        .toList();

    // Si no hay piezas válidas en este cuadro:
    if (validas.isEmpty) {
      _cuadrosSinDeteccion++;

      // Tras 8 cuadros vacíos seguidos, asumimos que la escena cambió o se retiró el dinero.
      if (_cuadrosSinDeteccion >= 8) {
        _ultimaFirmaPiezas = null;
        _ultimoTotalCuadro = 0;
      }
      return null;
    }

    // Hay al menos una detección válida: reinicia el contador de cuadros vacíos.
    _cuadrosSinDeteccion = 0;

    // Suma el valor de todas las piezas válidas detectadas en el cuadro.
    final sumaCuadro =
        validas.fold<int>(0, (acc, item) => acc + item.valorPesos);

    // Construye una firma ordenada e independiente del orden de llegada de las detecciones.
    final firmaLista = validas
        .map((d) => '${d.etiqueta}:${d.valorPesos}')
        .toList()
      ..sort();
    final firmaActual = '${validas.length}|${firmaLista.join(",")}';

    final esMismaEscena = firmaActual == _ultimaFirmaPiezas;
    _ultimaFirmaPiezas = firmaActual;
    _ultimoTotalCuadro = sumaCuadro;

    // Obtiene el texto amigable de la primera pieza válida (o su etiqueta cruda si está vacío).
    final primerTexto = validas.first.textoAmigable.isNotEmpty
        ? validas.first.textoAmigable
        : validas.first.etiqueta;

    // Redacta el mensaje según el modo de lectura activo.
    final mensaje = modoSumaAcumulada
        ? (validas.length == 1
            ? '$primerTexto. Total: $sumaCuadro pesos.'
            : 'Se detectaron ${validas.length} piezas. Suma total: $sumaCuadro pesos.')
        : primerTexto;

    final ahora = DateTime.now();
    final pasoCooldown = ahora.difference(_ultimaVezHablado) >= cooldown;

    // En modo suma acumulada, anuncia cuando cambia el conjunto de piezas o el mensaje.
    if (modoSumaAcumulada) {
      if (!esMismaEscena || mensaje != _ultimoAnuncio) {
        _ultimoAnuncio = mensaje;
        _ultimaVezHablado = ahora;
        await vibrarConfirmacion();
        await hablarAviso(mensaje);
        return mensaje;
      }
      return null;
    }

    // En modo denominación individual, anuncia si cambia el mensaje o si venció el cooldown.
    if (mensaje != _ultimoAnuncio || pasoCooldown) {
      _ultimoAnuncio = mensaje;
      _ultimaVezHablado = ahora;
      await vibrarConfirmacion();
      await hablarAviso(mensaje);
      return mensaje;
    }

    return null;
  }

  /// Detiene cualquier locución activa al liberar el servicio.
  Future<void> dispose() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}