import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'screens/pantalla_asistente.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  List<CameraDescription> cameras = const [];
  try {
    cameras = await availableCameras();
  } catch (_) {
    cameras = const [];
  }
  runApp(AsistenteFinancieroApp(cameras: cameras));
}

class AsistenteFinancieroApp extends StatelessWidget {
  final List<CameraDescription> cameras;
  const AsistenteFinancieroApp({super.key, required this.cameras});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Asistente Financiero Visual',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: PantallaAsistente(cameras: cameras),
    );
  }
}