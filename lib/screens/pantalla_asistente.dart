import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../models/deteccion_moneda.dart';
import '../services/motor_vision_tflite.dart';
import '../services/servicio_voz_haptica.dart';

/// Pantalla principal del asistente que conecta la cámara, el modelo de visión
/// y el sistema de retroalimentación por voz/háptica.
class PantallaAsistente extends StatefulWidget {
  /// Lista de cámaras disponibles en el dispositivo, obtenida al arrancar la app.
  final List<CameraDescription> cameras;

  const PantallaAsistente({super.key, required this.cameras});

  @override
  State<PantallaAsistente> createState() => _PantallaAsistenteState();
}

class _PantallaAsistenteState extends State<PantallaAsistente> {
  // Controlador de la cámara; es nullable porque tarda en inicializarse.
  CameraController? _cameraController;

  // Servicios encargados de la retroalimentación sonora/háptica y de la inferencia.
  final ServicioVozHaptica _vozHaptica = ServicioVozHaptica();
  final MotorVisionTflite _motorVision = MotorVisionTflite();

  // Evita procesar cuadros encimados si el modelo tarda más que el intervalo de cámara.
  bool _procesandoCuadro = false;

  // Alterna entre leer denominaciones individuales o sumar el total detectado.
  bool _modoSumaAcumulada = false;

  // Mensaje de estado o último anuncio mostrado en pantalla.
  String _textoEstado = 'Inicializando sistema...';

  // Total acumulado en pesos mexicanos (MXN) en el modo suma acumulada.
  int _sumaActual = 0;

  @override
  void initState() {
    super.initState();
    // Inicia los servicios y la cámara en orden al crear el widget.
    _iniciarTodo();
  }

  /// Inicializa voz/háptica, intenta cargar el modelo .tflite y luego abre la cámara.
  Future<void> _iniciarTodo() async {
    // Se inicializa primero para poder emitir avisos de estado si algo ocurre.
    await _vozHaptica.inicializar();

    try {
      await _motorVision.cargarModelo();
    } catch (e) {
      // Si el widget ya se desmontó durante la espera, evitamos llamar a setState.
      if (!mounted) return;
      setState(() => _textoEstado = 'Modelo .tflite pendiente: $e');
    }

    await _inicializarCamara();
  }

  /// Configura e inicia la cámara trasera (o la primera disponible) y su stream de frames.
  Future<void> _inicializarCamara() async {
    // Manejo seguro para dispositivos sin cámara o entornos de prueba.
    if (widget.cameras.isEmpty) {
      if (!mounted) return;
      setState(() {
        _textoEstado =
            'Sin cámara detectada. Puedes probar el modo y la voz aquí abajo.';
      });
      return;
    }

    // Prioriza la cámara trasera para enfocar billetes y monedas.
    final trasera = widget.cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => widget.cameras.first,
    );

    final controller = CameraController(
      trasera,
      ResolutionPreset.medium, // Balance entre detalle y rendimiento en tiempo real.
      enableAudio: false, // No se requiere audio para detección visual.
      imageFormatGroup:
          kIsWeb ? ImageFormatGroup.jpeg : ImageFormatGroup.yuv420,
    );

    try {
      await controller.initialize();

      // startImageStream se usa en plataformas nativas; en Web el flujo difiere.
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

  /// Se ejecuta con cada cuadro de video recibido desde la cámara.
  Future<void> _onFrameDisponible(CameraImage image) async {
    // Si ya hay un cuadro en proceso, descartamos este para no saturar la CPU/GPU.
    if (_procesandoCuadro) return;
    _procesandoCuadro = true;

    try {
      // Ejecuta la detección de monedas/billetes en el cuadro actual.
      final List<DeteccionMoneda> detecciones =
          _motorVision.detectarEnCuadro(image);

      // Evalúa si corresponde anunciar algo (evitando repeticiones excesivas).
      final anunciado = await _vozHaptica.anunciarSiCorresponde(
        detecciones: detecciones,
        modoSumaAcumulada: _modoSumaAcumulada,
      );

      // Solo actualiza la UI si hubo un nuevo anuncio y el widget sigue activo.
      if (anunciado != null && mounted) {
        setState(() {
          _textoEstado = anunciado;
          _sumaActual = _vozHaptica.ultimoTotalCuadro;
        });
      }
    } finally {
      // Garantiza liberar el bloqueo incluso si ocurre una excepción.
      _procesandoCuadro = false;
    }
  }

  /// Cambia entre modo de denominación individual y modo de suma acumulada.
  Future<void> _alternarModoLectura() async {
    setState(() {
      _modoSumaAcumulada = !_modoSumaAcumulada;
      _sumaActual = 0; // Reinicia el contador al cambiar de modo.
      _textoEstado = _modoSumaAcumulada
          ? 'Modo suma acumulada activado.'
          : 'Modo denominación individual activado.';
    });

    // Limpia el historial para que el nuevo modo pueda anunciar de inmediato.
    _vozHaptica.limpiarHistorialAnuncio();
    await _vozHaptica.hablarAviso(_textoEstado);
  }

  @override
  void dispose() {
    // Libera recursos nativos al salir de la pantalla para evitar fugas de memoria.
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
          // Botón rápido en la barra superior para cambiar el modo de lectura.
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
          // Área superior: vista previa de la cámara o mensaje de estado/error.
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

          // Panel inferior fijo: estado actual, suma acumulada y botón de modo.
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