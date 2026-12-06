import 'package:ASSOU/utils/logger.dart';
import 'package:ASSOU/widgets/toast_helper.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../data/models/api_response_model.dart';
import '../../../data/services/user_service.dart';
import '../../../data/services/voucher_service.dart';
import '../../../services/local_notification_helper.dart';

class UseScannerPage extends StatefulWidget {
  final String idPaiementBon;
  const UseScannerPage({super.key, required this.idPaiementBon});

  @override
  State<UseScannerPage> createState() => _UseScannerPageState();
}

class _UseScannerPageState extends State<UseScannerPage> {
  bool _isProcessing = false;
  final MobileScannerController _cameraController = MobileScannerController(
    facing: CameraFacing.back,
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  Future<void> _onQrDetected(String codeBoutique) async {
    if (_isProcessing || !mounted) return;

    AppLogger.info('QR Code detected: $codeBoutique', 'SCANNER_PAGE');

    setState(() => _isProcessing = true);
    _cameraController.stop();

    try {
      String? token = await UserService.getAuthToken();
      if (token == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Veuillez vous reconnecter")),
        );
        Navigator.pop(context);
        return;
      }

      final ApiResponse<void> response = await VoucherService.useVoucher(
        token: token,
        codeBoutique: codeBoutique,
        slugBonPaiement: widget.idPaiementBon,
      );

      if (!mounted) return;

      if (response.success) {
        LocalNotificationHelper.show(
          title: 'Bon utilisé avec succès',
          body: response.message.isNotEmpty
              ? response.message
              : 'Votre bon d\'achat a été encaissé en boutique.',
        );
        ToastHelper.showToast(
          context,
          title: "Utilisation du bon",
          message: response.message.isNotEmpty
              ? "${response.message} ✅"
              : "Bon utilisé avec succès ✅",
          type: ToastType.success,
        );

        await Future.delayed(const Duration(milliseconds: 900));
        if (!mounted) return;
        Navigator.pushReplacementNamed(context, "/bons");
      } else {
        ToastHelper.showToast(
          context,
          title: "Utilisation du bon",
          message: response.message.isNotEmpty
              ? response.message
              : "Erreur lors de l'utilisation du bon ❌",
          type: ToastType.error,
        );

        await Future.delayed(const Duration(milliseconds: 1200));
        if (mounted) {
          setState(() => _isProcessing = false);
          _cameraController.start();
        }
      }
    } catch (e) {
      if (!mounted) return;
      ToastHelper.showToast(
        context,
        title: "Utilisation du bon",
        message: "Erreur réseau lors de l'utilisation du bon : $e",
        type: ToastType.error,
      );

      await Future.delayed(const Duration(milliseconds: 1200));
      if (mounted) {
        setState(() => _isProcessing = false);
        _cameraController.start();
      }
    } finally {
      if (mounted && _isProcessing) {
        setState(() => _isProcessing = false);
      }
    }
  }

  @override
  void dispose() {
    _cameraController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const double boxSize = 250;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF2F55E0),
        foregroundColor: Colors.white,
        title: const Text(
          'Scanner le QR boutique',
          style: TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.flash_on),
            tooltip: 'Lampe torche',
            onPressed: () => _cameraController.toggleTorch(),
          ),
        ],
      ),
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, constraints) {
          return Stack(
            children: [
              // 📷 Caméra
              MobileScanner(
                controller: _cameraController,
                onDetect: (capture) {
                  if (capture.barcodes.isEmpty) return;
                  final rawValue = capture.barcodes.first.rawValue;
                  if (rawValue != null &&
                      rawValue.trim().isNotEmpty &&
                      mounted &&
                      !_isProcessing) {
                    _onQrDetected(rawValue.trim());
                  }
                },
              ),

              // 🟦 Overlay noir avec découpe
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: ScannerOverlayPainter(
                      scanAreaWidth: boxSize,
                      scanAreaHeight: boxSize,
                      borderRadius: 24.0,
                    ),
                  ),
                ),
              ),

              // 📝 Texte d'instruction
              const Positioned(
                bottom: 50,
                left: 0,
                right: 0,
                child: Text(
                  "Placez le QR code dans le carré",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),

              // ⏳ Overlay de chargement
              if (_isProcessing)
                const ModalBarrier(dismissible: false, color: Colors.black87),
              if (_isProcessing)
                const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: Colors.white),
                      SizedBox(height: 12),
                      Text(
                        "Traitement en cours...",
                        style: TextStyle(color: Colors.white, fontSize: 16),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// 🎨 CustomPainter pour créer l'overlay avec découpe
class ScannerOverlayPainter extends CustomPainter {
  final double scanAreaWidth;
  final double scanAreaHeight;
  final double borderRadius;

  ScannerOverlayPainter({
    required this.scanAreaWidth,
    required this.scanAreaHeight,
    required this.borderRadius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black.withOpacity(0.7)
      ..style = PaintingStyle.fill;

    final left = (size.width - scanAreaWidth) / 2;
    final top = (size.height - scanAreaHeight) / 2;

    final path = Path()..addRect(Rect.fromLTWH(0, 0, size.width, size.height));

    final scanArea = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, scanAreaWidth, scanAreaHeight),
      Radius.circular(borderRadius),
    );

    path.addRRect(scanArea);
    path.fillType = PathFillType.evenOdd;

    canvas.drawPath(path, paint);

    final borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0;

    canvas.drawRRect(scanArea, borderPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
