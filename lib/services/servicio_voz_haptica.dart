import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:vibration/vibration.dart';
import '../models/deteccion_moneda.dart';

class ServicioVozHaptica {
  final FlutterTts _tts = FlutterTts();
  final Duration cooldown;

  String _ultimoAnuncio = '';
  DateTime _ultimaVezHablado = DateTime.fromMillisecondsSinceEpoch(0);
  int _ultimoTotalCuadro = 0;
  String? _ultimaFirmaPiezas;
  int _cuadrosSinDeteccion = 0;

  ServicioVozHaptica({
    this.cooldown = const Duration(milliseconds: 2500),
  });

  int get ultimoTotalCuadro => _ultimoTotalCuadro;

  Future<void> inicializar() async {
    try {
      await _tts.setLanguage('es-MX');
      await _tts.setSpeechRate(0.5);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(true);
    } catch (_) {}
  }

  void limpiarHistorialAnuncio() {
    _ultimoAnuncio = '';
    _ultimoTotalCuadro = 0;
    _ultimaFirmaPiezas = null;
    _cuadrosSinDeteccion = 0;
  }

  Future<void> hablarAviso(String texto) async {
    if (texto.trim().isEmpty) return;
    try {
      await _tts.speak(texto);
    } catch (_) {}
  }

  Future<void> vibrarConfirmacion() async {
    if (kIsWeb) return;
    try {
      final tieneVibrador = await Vibration.hasVibrator();
      if (tieneVibrador == true) {
        await Vibration.vibrate(duration: 80);
      }
    } catch (_) {}
  }

  Future<String?> anunciarSiCorresponde({
    required List<DeteccionMoneda> detecciones,
    required bool modoSumaAcumulada,
    double umbralConfianza = 0.40,
  }) async {
    final validas = detecciones
        .where((d) => d.confianza >= umbralConfianza && d.valorPesos > 0)
        .toList();

    if (validas.isEmpty) {
      _cuadrosSinDeteccion++;
      if (_cuadrosSinDeteccion >= 8) {
        _ultimaFirmaPiezas = null;
        _ultimoTotalCuadro = 0;
      }
      return null;
    }

    _cuadrosSinDeteccion = 0;

    final sumaCuadro =
        validas.fold<int>(0, (acc, item) => acc + item.valorPesos);
    final firmaLista = validas
        .map((d) => '${d.etiqueta}:${d.valorPesos}')
        .toList()
      ..sort();
    final firmaActual = '${validas.length}|${firmaLista.join(",")}';

    final esMismaEscena = firmaActual == _ultimaFirmaPiezas;
    _ultimaFirmaPiezas = firmaActual;
    _ultimoTotalCuadro = sumaCuadro;

    final primerTexto = validas.first.textoAmigable.isNotEmpty
        ? validas.first.textoAmigable
        : validas.first.etiqueta;

    final mensaje = modoSumaAcumulada
        ? (validas.length == 1
            ? '$primerTexto. Total: $sumaCuadro pesos.'
            : 'Se detectaron ${validas.length} piezas. Suma total: $sumaCuadro pesos.')
        : primerTexto;

    final ahora = DateTime.now();
    final pasoCooldown = ahora.difference(_ultimaVezHablado) >= cooldown;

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

    if (mensaje != _ultimoAnuncio || pasoCooldown) {
      _ultimoAnuncio = mensaje;
      _ultimaVezHablado = ahora;
      await vibrarConfirmacion();
      await hablarAviso(mensaje);
      return mensaje;
    }

    return null;
  }

  Future<void> dispose() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}