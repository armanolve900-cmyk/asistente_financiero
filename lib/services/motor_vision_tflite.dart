import 'dart:math';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import '../models/deteccion_moneda.dart';

class MotorVisionTflite {
  Interpreter? _interpreter;
  List<String> _labels = [];
  bool _loggeadoFormas = false;

  Future<void> cargarModelo({
    String rutaModelo = 'assets/modelo_monedas.tflite',
    String rutaLabels = 'assets/labels.txt',
    int numThreads = 2,
  }) async {
    final rawLabels = await rootBundle.loadString(rutaLabels);
    _labels = rawLabels
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    if (!kIsWeb) {
      final options = InterpreterOptions()..threads = numThreads;
      _interpreter = await Interpreter.fromAsset(rutaModelo, options: options);
      final inTensor = _interpreter!.getInputTensor(0);
      final outTensor = _interpreter!.getOutputTensor(0);
      debugPrint('Input shape: ${inTensor.shape}, type: ${inTensor.type}');
      debugPrint('Output shape: ${outTensor.shape}, type: ${outTensor.type}');
      debugPrint('Labels (${_labels.length}): $_labels');
    }
  }

  int _inferirValorPesos(String etiqueta) {
    final match = RegExp(r'(\d+)').firstMatch(etiqueta);
    return match != null ? int.tryParse(match.group(1)!) ?? 0 : 0;
  }

  List<DeteccionMoneda> detectarEnCuadro(
    CameraImage frame, {
    double umbralConfianza = 0.5,
  }) {
    if (_interpreter == null || _labels.isEmpty) return const [];

    final inputTensor = _interpreter!.getInputTensor(0);
    final outputTensor = _interpreter!.getOutputTensor(0);
    final inputShape = inputTensor.shape;
    final outputShape = outputTensor.shape;

    if (!_loggeadoFormas) {
      _loggeadoFormas = true;
      debugPrint('Inferencia input: $inputShape (${inputTensor.type})');
      debugPrint('Inferencia output: $outputShape (${outputTensor.type})');
    }

    if (inputShape.length != 4) return const [];

    final esNchw = inputShape[1] == 3 || inputShape[1] == 1;
    final altoModelo = esNchw ? inputShape[2] : inputShape[1];
    final anchoModelo = esNchw ? inputShape[3] : inputShape[2];
    final esFloat =
        inputTensor.type.toString().toLowerCase().contains('float');

    final inputBuffer = _frameAEntradaModelo(
      frame,
      anchoDestino: anchoModelo,
      altoDestino: altoModelo,
      esFloat: esFloat,
      esNchw: esNchw,
    );

    // Caso A: Clasificación -> [1, numClases]
    if (outputShape.length == 2) {
      final numClases = outputShape[1];
      final output = List.generate(
        outputShape[0],
        (_) => List<double>.filled(numClases, 0.0),
      );

      _interpreter!.run(inputBuffer, output);

      final scores = output[0];
      int mejorIdx = -1;
      double mejorScore = -1.0;

      for (int i = 0; i < min(scores.length, _labels.length); i++) {
        if (scores[i] > mejorScore) {
          mejorScore = scores[i];
          mejorIdx = i;
        }
      }

      if (mejorIdx >= 0 && mejorScore >= umbralConfianza) {
        final etiqueta = _labels[mejorIdx];
        return [
          DeteccionMoneda(
            etiqueta: etiqueta,
            valorPesos: _inferirValorPesos(etiqueta),
            confianza: mejorScore,
          ),
        ];
      }
      return const [];
    }

    // Caso B: Detección -> [1, 4 + numClases, N] o [1, N, 4 + numClases]
    if (outputShape.length == 3) {
      final dim1 = outputShape[1];
      final dim2 = outputShape[2];
      final canalesPrimero = dim1 < dim2;
      final numCanales = canalesPrimero ? dim1 : dim2;
      final numPredicciones = canalesPrimero ? dim2 : dim1;
      final numClases = min(_labels.length, numCanales - 4);

      if (numClases <= 0) return const [];

      final output = List.generate(
        1,
        (_) => List.generate(
          dim1,
          (_) => List<double>.filled(dim2, 0.0),
        ),
      );

      _interpreter!.run(inputBuffer, output);

      final detecciones = <DeteccionMoneda>[];
      for (int i = 0; i < numPredicciones; i++) {
        int mejorClase = -1;
        double mejorScore = 0.0;

        for (int c = 0; c < numClases; c++) {
          final canalIdx = 4 + c;
          final score = canalesPrimero
              ? output[0][canalIdx][i]
              : output[0][i][canalIdx];
          if (score > mejorScore) {
            mejorScore = score;
            mejorClase = c;
          }
        }

        if (mejorClase >= 0 && mejorScore >= umbralConfianza) {
          final etiqueta = _labels[mejorClase];
          detecciones.add(
            DeteccionMoneda(
              etiqueta: etiqueta,
              valorPesos: _inferirValorPesos(etiqueta),
              confianza: mejorScore,
            ),
          );
        }
      }

      detecciones.sort((a, b) => b.confianza.compareTo(a.confianza));
      return detecciones;
    }

    return const [];
  }

  Object _frameAEntradaModelo(
    CameraImage frame, {
    required int anchoDestino,
    required int altoDestino,
    required bool esFloat,
    required bool esNchw,
  }) {
    final anchoSrc = frame.width;
    final altoSrc = frame.height;

    final yPlane = frame.planes[0];
    final yRowStride = yPlane.bytesPerRow;
    final yPixelStride = yPlane.bytesPerPixel ?? 1;
    final yBytes = yPlane.bytes;

    final tieneYuv = frame.planes.length >= 3;
    final uBytes = tieneYuv ? frame.planes[1].bytes : null;
    final vBytes = tieneYuv ? frame.planes[2].bytes : null;
    final uvRowStride = tieneYuv ? frame.planes[1].bytesPerRow : 0;
    final uvPixelStride = tieneYuv ? (frame.planes[1].bytesPerPixel ?? 1) : 1;

    final totalPixeles = anchoDestino * altoDestino;

    if (esFloat) {
      final buffer = Float32List(totalPixeles * 3);

      for (int y = 0; y < altoDestino; y++) {
        final srcY = min(altoSrc - 1, (y * altoSrc) ~/ altoDestino);
        final uvY = srcY >> 1;

        for (int x = 0; x < anchoDestino; x++) {
          final srcX = min(anchoSrc - 1, (x * anchoSrc) ~/ anchoDestino);

          int r = 0;
          int g = 0;
          int b = 0;

          if (frame.planes.length == 1 || uBytes == null || vBytes == null) {
            final rowStride = yPlane.bytesPerRow;
            final pixelStride = yPlane.bytesPerPixel ?? 4;
            final idx = srcY * rowStride + srcX * pixelStride;
            if (idx + 2 < yBytes.length) {
              b = yBytes[idx];
              g = yBytes[idx + 1];
              r = yBytes[idx + 2];
            }
          } else {
            final yIdx = srcY * yRowStride + srcX * yPixelStride;
            final uvIdx = uvY * uvRowStride + (srcX >> 1) * uvPixelStride;

            final yVal = yIdx < yBytes.length ? yBytes[yIdx] : 0;
            final uVal = uvIdx < uBytes.length ? uBytes[uvIdx] : 128;
            final vVal = uvIdx < vBytes.length ? vBytes[uvIdx] : 128;

            final yf = yVal.toDouble();
            final uf = uVal.toDouble() - 128.0;
            final vf = vVal.toDouble() - 128.0;

            r = (yf + 1.402 * vf).round().clamp(0, 255);
            g = (yf - 0.344136 * uf - 0.714136 * vf).round().clamp(0, 255);
            b = (yf + 1.772 * uf).round().clamp(0, 255);
          }

          final rf = r / 255.0;
          final gf = g / 255.0;
          final bf = b / 255.0;

          if (esNchw) {
            final idx = y * anchoDestino + x;
            buffer[idx] = rf;
            buffer[totalPixeles + idx] = gf;
            buffer[(totalPixeles << 1) + idx] = bf;
          } else {
            final idx = (y * anchoDestino + x) * 3;
            buffer[idx] = rf;
            buffer[idx + 1] = gf;
            buffer[idx + 2] = bf;
          }
        }
      }

      return buffer.reshape([
        1,
        if (esNchw) 3 else altoDestino,
        if (esNchw) altoDestino else anchoDestino,
        if (esNchw) anchoDestino else 3,
      ]);
    } else {
      final buffer = Uint8List(totalPixeles * 3);

      for (int y = 0; y < altoDestino; y++) {
        final srcY = min(altoSrc - 1, (y * altoSrc) ~/ altoDestino);
        final uvY = srcY >> 1;

        for (int x = 0; x < anchoDestino; x++) {
          final srcX = min(anchoSrc - 1, (x * anchoSrc) ~/ anchoDestino);

          int r = 0;
          int g = 0;
          int b = 0;

          if (frame.planes.length == 1 || uBytes == null || vBytes == null) {
            final rowStride = yPlane.bytesPerRow;
            final pixelStride = yPlane.bytesPerPixel ?? 4;
            final idx = srcY * rowStride + srcX * pixelStride;
            if (idx + 2 < yBytes.length) {
              b = yBytes[idx];
              g = yBytes[idx + 1];
              r = yBytes[idx + 2];
            }
          } else {
            final yIdx = srcY * yRowStride + srcX * yPixelStride;
            final uvIdx = uvY * uvRowStride + (srcX >> 1) * uvPixelStride;

            final yVal = yIdx < yBytes.length ? yBytes[yIdx] : 0;
            final uVal = uvIdx < uBytes.length ? uBytes[uvIdx] : 128;
            final vVal = uvIdx < vBytes.length ? vBytes[uvIdx] : 128;

            final yf = yVal.toDouble();
            final uf = uVal.toDouble() - 128.0;
            final vf = vVal.toDouble() - 128.0;

            r = (yf + 1.402 * vf).round().clamp(0, 255);
            g = (yf - 0.344136 * uf - 0.714136 * vf).round().clamp(0, 255);
            b = (yf + 1.772 * uf).round().clamp(0, 255);
          }

          if (esNchw) {
            final idx = y * anchoDestino + x;
            buffer[idx] = r;
            buffer[totalPixeles + idx] = g;
            buffer[(totalPixeles << 1) + idx] = b;
          } else {
            final idx = (y * anchoDestino + x) * 3;
            buffer[idx] = r;
            buffer[idx + 1] = g;
            buffer[idx + 2] = b;
          }
        }
      }

      return buffer.reshape([
        1,
        if (esNchw) 3 else altoDestino,
        if (esNchw) altoDestino else anchoDestino,
        if (esNchw) anchoDestino else 3,
      ]);
    }
  }

  void dispose() {
    _interpreter?.close();
  }
}