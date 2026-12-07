import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../models/deteccion_moneda.dart';
import '../services/motor_vision_tflite.dart';
import '../services/servicio_voz_haptica.dart';

class PantallaAsistente extends StatefulWidget {
  final List<CameraDescription> cameras;
  const PantallaAsistente({super.key, required this.cameras});

  @override
  State<PantallaAsistente> createState() => _PantallaAsistenteState();
}

class _PantallaAsistenteState extends State<PantallaAsistente> {
  CameraController? _cameraController;
  final ServicioVozHaptica _vozHaptica = ServicioVozHaptica();
  final MotorVisionTflite _motorVision = MotorVisionTflite();

  bool _procesandoCuadro = false;
  bool _modoSumaAcumulada = false;
  String _textoEstado = 'Inicializando sistema...';
  int _sumaActual = 0;

  @override
  void initState() {
    super.initState();
    _iniciarTodo();
  }

  Future<void> _iniciarTodo() async {
    await _vozHaptica.inicializar();
    try {
      await _motorVision.cargarModelo();
    } catch (e) {
      if (!mounted) return;
      setState(() => _textoEstado = 'Modelo .tflite pendiente: $e');
    }
    await _inicializarCamara();
  }

  Future<void> _inicializarCamara() async {
    if (widget.cameras.isEmpty) {
      if (!mounted) return;
      setState(() {
        _textoEstado =
            'Sin cámara detectada. Puedes probar el modo y la voz aquí abajo.';
      });
      return;
    }

    final trasera = widget.cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => widget.cameras.first,
    );

    final controller = CameraController(
      trasera,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup:
          kIsWeb ? ImageFormatGroup.jpeg : ImageFormatGroup.yuv420,
    );

    try {
      await controller.initialize();
      if (!kIsWeb) {
        await controller.startImageStream(_onFrameDisponible);
      }
      if (!mounted) return;
      setState(() {
        _cameraController = controller;
        _textoEstado = 'Listo. Enfoca billetes o monedas.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _textoEstado = 'Error al abrir cámara: $e');
    }
  }

  Future<void> _onFrameDisponible(CameraImage image) async {
    if (_procesandoCuadro) return;
    _procesandoCuadro = true;

    try {
      final List<DeteccionMoneda> detecciones =
          _motorVision.detectarEnCuadro(image);
      final anunciado = await _vozHaptica.anunciarSiCorresponde(
        detecciones: detecciones,
        modoSumaAcumulada: _modoSumaAcumulada,
      );

      if (anunciado != null && mounted) {
        setState(() {
          _textoEstado = anunciado;
          _sumaActual = _vozHaptica.ultimoTotalCuadro;
        });
      }
    } finally {
      _procesandoCuadro = false;
    }
  }

  Future<void> _alternarModoLectura() async {
    setState(() {
      _modoSumaAcumulada = !_modoSumaAcumulada;
      _sumaActual = 0;
      _textoEstado = _modoSumaAcumulada
          ? 'Modo suma acumulada activado.'
          : 'Modo denominación individual activado.';
    });
    _vozHaptica.limpiarHistorialAnuncio();
    await _vozHaptica.hablarAviso(_textoEstado);
  }

  @override
  void dispose() {
    _cameraController?.dispose();
    _motorVision.dispose();
    _vozHaptica.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _cameraController;
    final camaraLista = controller != null && controller.value.isInitialized;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Asistente Financiero'),
        actions: [
          IconButton(
            tooltip: 'Cambiar modo de lectura',
            onPressed: _alternarModoLectura,
            icon: Icon(
              _modoSumaAcumulada ? Icons.calculate : Icons.looks_one,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: camaraLista
                ? CameraPreview(controller)
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _textoEstado,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            color: Colors.black87,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _textoEstado,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  'Modo: ${_modoSumaAcumulada ? "Suma acumulada (\$$_sumaActual MXN)" : "Denominación individual"}',
                  style: const TextStyle(fontSize: 14, color: Colors.amber),
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: _alternarModoLectura,
                  icon: const Icon(Icons.swap_horiz),
                  label: Text(
                    _modoSumaAcumulada
                        ? 'Cambiar a denominación individual'
                        : 'Cambiar a suma acumulada',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}