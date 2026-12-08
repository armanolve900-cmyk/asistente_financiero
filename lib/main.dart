import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'screens/pantalla_asistente.dart';

/// Función principal: punto de entrada de la aplicación Flutter.
Future<void> main() async {
  // Garantiza que el motor de Flutter esté inicializado antes de usar plugins asíncronos.
  WidgetsFlutterBinding.ensureInitialized();

  List<CameraDescription> cameras = const [];

  try {
    // Obtiene la lista de cámaras físicas/disponibles en el dispositivo.
    cameras = await availableCameras();
  } catch (_) {
    // Si falla (por ejemplo, sin cámara, emulador sin soporte o error de plataforma),
    // se mantiene la lista vacía para que la app inicie sin crashes.
    cameras = const [];
  }

  // Monta el widget raíz pasando las cámaras detectadas.
  runApp(AsistenteFinancieroApp(cameras: cameras));
}

/// Widget raíz que configura el tema global y la pantalla principal de la app.
class AsistenteFinancieroApp extends StatelessWidget {
  /// Cámaras detectadas al iniciar la aplicación.
  final List<CameraDescription> cameras;

  const AsistenteFinancieroApp({super.key, required this.cameras});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Asistente Financiero Visual',
      debugShowCheckedModeBanner: false, // Oculta la etiqueta "DEBUG" en la esquina superior.
      theme: ThemeData.dark(useMaterial3: true), // Aplica tema oscuro con Material 3.
      home: PantallaAsistente(cameras: cameras),
    );
  }
}