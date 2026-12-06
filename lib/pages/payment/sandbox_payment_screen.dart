import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../data/models/sandbox_payment_model.dart';
import '../../data/models/voucher_purchase_request.dart';
import '../../data/services/payment_service.dart';
import '../../providers/reward_provider.dart';
import '../../theme/app_theme.dart';
import '../../utils/price_utils.dart';
import '../mes-bons/mes_bons.dart';

/// Realistic Sandbox Payment Gateway screen for local & academic thesis demo.
/// Strictly backed by Laravel database transactions — never assumes success client-side.
class SandboxPaymentScreen extends StatefulWidget {
  final String token;
  final SandboxTransactionData initialTransaction;
  final CustomVoucherPurchaseRequest originalRequest;

  const SandboxPaymentScreen({
    super.key,
    required this.token,
    required this.initialTransaction,
    required this.originalRequest,
  });

  @override
  State<SandboxPaymentScreen> createState() => _SandboxPaymentScreenState();
}

class _SandboxPaymentScreenState extends State<SandboxPaymentScreen>
    with SingleTickerProviderStateMixin {
  late SandboxTransactionData _transaction;
  bool _isProcessing = false;
  bool _isRetrying = false;
  bool _isCheckingStatus = false;
  String? _processingMessage;
  String? _errorMessage;
  bool _hadNetworkError = false;

  late final AnimationController _resultAnimController;
  late final Animation<double> _resultScaleAnim;

  @override
  void initState() {
    super.initState();
    _transaction = widget.initialTransaction;
    _resultAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _resultScaleAnim = CurvedAnimation(
      parent: _resultAnimController,
      curve: Curves.easeOutBack,
    );
  }

  @override
  void dispose() {
    _resultAnimController.dispose();
    super.dispose();
  }

  Future<void> _triggerSimulation(String outcome) async {
    if (_isProcessing || _isRetrying) return;
    if (_transaction.status != SandboxPaymentStatus.pending) return;

    final String label = switch (outcome) {
      'SUCCESS' => 'Validation du paiement auprès du serveur ASSOU...',
      'FAILED' => 'Traitement du refus de paiement...',
      'CANCELLED' => 'Annulation de la transaction en cours...',
      _ => 'Traitement en cours...',
    };

    setState(() {
      _isProcessing = true;
      _processingMessage = label;
      _errorMessage = null;
      _hadNetworkError = false;
    });

    // Short realistic gateway delay before confirming with backend
    await Future.delayed(const Duration(milliseconds: 1100));
    if (!mounted) return;

    final result = await PaymentService.simulateSandboxPayment(
      token: widget.token,
      transactionReference: _transaction.transactionReference,
      outcome: outcome,
    );

    if (!mounted) return;

    if (result.success && result.data != null) {
      setState(() {
        _transaction = result.data!;
        _isProcessing = false;
        _processingMessage = null;
        _errorMessage = null;
        _hadNetworkError = false;
      });

      _resultAnimController.forward(from: 0);

      if (_transaction.status == SandboxPaymentStatus.success) {
        // Refresh user rewards / vouchers state
        try {
          context.read<RewardProvider>().refreshAll();
        } catch (_) {}
      }
    } else {
      setState(() {
        _isProcessing = false;
        _processingMessage = null;
        _errorMessage = result.message;
        _hadNetworkError = result.isNetworkError;
      });
    }
  }

  /// Verify real backend transaction status (useful after network drop or conflict).
  Future<void> _verifyStatusFromServer() async {
    if (_isCheckingStatus || _isProcessing) return;

    setState(() {
      _isCheckingStatus = true;
      _errorMessage = null;
    });

    final result = await PaymentService.getSandboxTransactionStatus(
      token: widget.token,
      transactionReference: _transaction.transactionReference,
    );

    if (!mounted) return;

    if (result.success && result.data != null) {
      setState(() {
        _transaction = result.data!;
        _isCheckingStatus = false;
        _hadNetworkError = false;
        _errorMessage = null;
      });

      if (_transaction.status != SandboxPaymentStatus.pending) {
        _resultAnimController.forward(from: 0);
        if (_transaction.status == SandboxPaymentStatus.success) {
          try {
            context.read<RewardProvider>().refreshAll();
          } catch (_) {}
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Statut serveur confirmé : EN ATTENTE (PENDING). Vous pouvez relancer une simulation.',
            ),
            backgroundColor: AppColors.primary,
          ),
        );
      }
    } else {
      setState(() {
        _isCheckingStatus = false;
        _errorMessage = result.message;
        _hadNetworkError = result.isNetworkError;
      });
    }
  }

  /// Step 6 Retry: create a brand-new PENDING transaction on the backend without touching the failed/cancelled record.
  Future<void> _retryPayment() async {
    if (_isRetrying || _isProcessing) return;

    setState(() {
      _isRetrying = true;
      _errorMessage = null;
      _hadNetworkError = false;
    });

    final result = await PaymentService.initiateSandboxPayment(
      token: widget.token,
      request: widget.originalRequest,
      retryOfReference: _transaction.transactionReference,
    );

    if (!mounted) return;

    if (result.success && result.data != null) {
      setState(() {
        _transaction = result.data!;
        _isRetrying = false;
        _errorMessage = null;
      });
      _resultAnimController.reset();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Nouvelle transaction créée : ${_transaction.transactionReference}',
          ),
          backgroundColor: AppColors.primary,
        ),
      );
    } else {
      setState(() {
        _isRetrying = false;
        _errorMessage = result.message;
        _hadNetworkError = result.isNetworkError;
      });
    }
  }

  void _copyReference(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Référence copiée dans le presse-papiers'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  String _formatDateTime(DateTime? dt) {
    final value = (dt ?? DateTime.now()).toLocal();
    return DateFormat('dd/MM/yyyy à HH:mm:ss').format(value);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isProcessing && !_isRetrying,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: const Color(0xFF2F55E0),
          foregroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
          automaticallyImplyLeading:
              _transaction.status != SandboxPaymentStatus.success &&
                  !_isProcessing,
          title: const Text(
            'Passerelle de Paiement ASSOU',
            style: TextStyle(
              fontFamily: 'Nunito',
              fontWeight: FontWeight.w700,
              fontSize: 17,
            ),
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              _buildSandboxBanner(),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: _buildCurrentView(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSandboxBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: const BoxDecoration(
        color: Color(0xFFFEF3C7),
        border: Border(
          bottom: BorderSide(color: Color(0xFFF59E0B), width: 1),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.science_outlined,
              size: 16, color: Color(0xFFB45309)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              _transaction.sandboxLabel,
              style: const TextStyle(
                fontFamily: 'Nunito',
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
                color: Color(0xFF92400E),
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentView() {
    if (_isProcessing) {
      return _buildProcessingView();
    }

    switch (_transaction.status) {
      case SandboxPaymentStatus.success:
        return _buildSuccessView();
      case SandboxPaymentStatus.failed:
      case SandboxPaymentStatus.cancelled:
        return _buildFailureOrCancelView();
      case SandboxPaymentStatus.pending:
      case SandboxPaymentStatus.unknown:
        return _buildPendingGatewayView();
    }
  }

  Widget _buildProcessingView() {
    return Center(
      key: const ValueKey('processing'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: AppShadows.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 64,
                height: 64,
                child: CircularProgressIndicator(
                  strokeWidth: 5,
                  color: Color(0xFF2F55E0),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                _processingMessage ?? 'Traitement en cours...',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Réf. ${_transaction.transactionReference}',
                style: const TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Veuillez ne pas fermer cette fenêtre.',
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 12,
                  color: AppColors.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPendingGatewayView() {
    return SingleChildScrollView(
      key: const ValueKey('pending'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ASSOU Brand Header Card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF2F55E0), Color(0xFF3B82F6)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              boxShadow: AppShadows.md,
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Image.asset(
                        'assets/images/assouLogo.png',
                        width: 32,
                        height: 32,
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.card_giftcard,
                          color: Color(0xFF2F55E0),
                          size: 28,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ASSOU Pay Sandbox',
                            style: TextStyle(
                              fontFamily: 'Nunito',
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Environnement de démonstration sécurisé',
                            style: TextStyle(
                              fontFamily: 'Nunito',
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _buildStatusPill(_transaction.status),
                  ],
                ),
                const SizedBox(height: 20),
                const Text(
                  'Montant total à régler',
                  style: TextStyle(
                    fontFamily: 'Nunito',
                    color: Colors.white70,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  PriceUtils.formatPrice(_transaction.totalAmount),
                  style: const TextStyle(
                    fontFamily: 'Nunito',
                    color: Colors.white,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Transaction Details Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
              boxShadow: AppShadows.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Détails de la transaction',
                  style: TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const Divider(height: 20),
                _buildDetailRow(
                  'Référence',
                  _transaction.transactionReference,
                  trailing: IconButton(
                    icon: const Icon(Icons.copy, size: 16),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    color: AppColors.primary,
                    onPressed: () =>
                        _copyReference(_transaction.transactionReference),
                  ),
                ),
                _buildDetailRow('Bon sélectionné', _transaction.voucher.libelle),
                _buildDetailRow('Boutique', _transaction.voucher.boutiqueName),
                _buildDetailRow(
                    'Destinataire', _transaction.recipient.displayLabel),
                _buildDetailRow(
                  'Montant du bon',
                  PriceUtils.formatPrice(_transaction.voucherAmount),
                ),
                _buildDetailRow(
                  'Frais applicables (${_transaction.feeRate.toStringAsFixed(0)}%)',
                  PriceUtils.formatPrice(_transaction.fees),
                ),
                _buildDetailRow(
                  'Méthode',
                  'Sandbox / Simulation',
                ),
                _buildDetailRow(
                  'Statut actuel',
                  '${_transaction.status.labelFr} (${_transaction.status.apiValue})',
                  valueColor: _transaction.status.color,
                  isBold: true,
                ),
              ],
            ),
          ),

          if (_errorMessage != null) ...[
            const SizedBox(height: 16),
            _buildErrorBanner(),
          ],

          const SizedBox(height: 20),

          // Simulation Actions Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
              boxShadow: AppShadows.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Icons.tune, size: 18, color: Color(0xFF2F55E0)),
                    SizedBox(width: 8),
                    Text(
                      'Choisir un scénario de simulation',
                      style: TextStyle(
                        fontFamily: 'Nunito',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Chaque choix est validé et enregistré en base de données par le serveur Laravel.',
                  style: TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),

                // 1. Success Button
                SizedBox(
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: _isProcessing
                        ? null
                        : () => _triggerSimulation('SUCCESS'),
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text(
                      'Simuler un paiement réussi',
                      style: TextStyle(
                        fontFamily: 'Nunito',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.success,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 2,
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // 2. Failed Button
                SizedBox(
                  height: 50,
                  child: OutlinedButton.icon(
                    onPressed: _isProcessing
                        ? null
                        : () => _triggerSimulation('FAILED'),
                    icon: const Icon(Icons.error_outline),
                    label: const Text(
                      'Simuler un paiement échoué',
                      style: TextStyle(
                        fontFamily: 'Nunito',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                      side: const BorderSide(color: AppColors.error, width: 1.5),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // 3. Cancel Button
                SizedBox(
                  height: 48,
                  child: TextButton.icon(
                    onPressed: _isProcessing
                        ? null
                        : () => _triggerSimulation('CANCELLED'),
                    icon: const Icon(Icons.cancel_outlined),
                    label: const Text(
                      'Annuler le paiement',
                      style: TextStyle(
                        fontFamily: 'Nunito',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.textSecondary,
                      backgroundColor: AppColors.surfaceVariant,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),
          const Text(
            'Aucun montant réel n\'est débité dans cet environnement de démonstration.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Nunito',
              fontSize: 12,
              color: AppColors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSuccessView() {
    return SingleChildScrollView(
      key: const ValueKey('success'),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          Center(
            child: ScaleTransition(
              scale: _resultScaleAnim,
              child: Container(
                width: 96,
                height: 96,
                decoration: const BoxDecoration(
                  color: AppColors.successLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle,
                  color: AppColors.success,
                  size: 64,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Paiement confirmé !',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Nunito',
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Votre bon d\'achat a été généré et activé avec succès.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Nunito',
              fontSize: 14,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 24),

          // Receipt Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.success.withOpacity(0.35)),
              boxShadow: AppShadows.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Reçu de paiement',
                      style: TextStyle(
                        fontFamily: 'Nunito',
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    _buildStatusPill(_transaction.status),
                  ],
                ),
                const Divider(height: 22),
                _buildDetailRow(
                  'Référence',
                  _transaction.transactionReference,
                  trailing: IconButton(
                    icon: const Icon(Icons.copy, size: 16),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    color: AppColors.primary,
                    onPressed: () =>
                        _copyReference(_transaction.transactionReference),
                  ),
                ),
                _buildDetailRow(
                  'Montant payé',
                  PriceUtils.formatPrice(_transaction.totalAmount),
                  valueColor: AppColors.success,
                  isBold: true,
                ),
                _buildDetailRow(
                  'Date et heure',
                  _formatDateTime(_transaction.processedAt),
                ),
                _buildDetailRow('Méthode', 'Sandbox / Simulation'),
                const Divider(height: 22),
                const Text(
                  'Informations du bon',
                  style: TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                _buildDetailRow('Bon', _transaction.voucher.libelle),
                _buildDetailRow('Boutique', _transaction.voucher.boutiqueName),
                _buildDetailRow(
                  'Valeur du bon',
                  PriceUtils.formatPrice(_transaction.voucherAmount),
                ),
                if (_transaction.voucher.paiementBonSlug != null)
                  _buildDetailRow(
                    'Code bon',
                    _transaction.voucher.paiementBonSlug!,
                  ),
                if (_transaction.voucher.dateExpire != null)
                  _buildDetailRow(
                    'Valable jusqu\'au',
                    _transaction.voucher.dateExpire!,
                  ),
                _buildDetailRow(
                  'Destinataire',
                  _transaction.recipient.displayLabel,
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // View purchased voucher button
          SizedBox(
            height: 54,
            child: ElevatedButton.icon(
              onPressed: () {
                Navigator.of(context).pushAndRemoveUntil(
                  MaterialPageRoute(builder: (_) => const MesBonsPage()),
                  (route) => route.isFirst,
                );
              },
              icon: const Icon(Icons.confirmation_number_outlined),
              label: const Text(
                'Voir mes bons',
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2F55E0),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 2,
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: OutlinedButton(
              onPressed: () {
                Navigator.of(context).pushNamedAndRemoveUntil(
                  '/home',
                  (route) => false,
                );
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF2F55E0),
                side: const BorderSide(color: Color(0xFF2F55E0)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                'Retour à l\'accueil',
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFailureOrCancelView() {
    final bool isCancelled =
        _transaction.status == SandboxPaymentStatus.cancelled;
    final Color accentColor =
        isCancelled ? const Color(0xFFF59E0B) : AppColors.error;
    final Color bgColor =
        isCancelled ? AppColors.warningLight : AppColors.errorLight;

    return SingleChildScrollView(
      key: ValueKey(isCancelled ? 'cancelled' : 'failed'),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          Center(
            child: ScaleTransition(
              scale: _resultScaleAnim,
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  color: bgColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isCancelled ? Icons.cancel_outlined : Icons.error_outline,
                  color: accentColor,
                  size: 62,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            isCancelled ? 'Paiement annulé' : 'Paiement refusé',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Nunito',
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _transaction.outcomeReason ??
                (isCancelled
                    ? 'Vous avez annulé la transaction. Aucun bon n\'a été activé.'
                    : 'Le paiement a été refusé. Aucun bon n\'a été activé.'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Nunito',
              fontSize: 14,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 24),

          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: accentColor.withOpacity(0.35)),
              boxShadow: AppShadows.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Historique conservé',
                      style: TextStyle(
                        fontFamily: 'Nunito',
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    _buildStatusPill(_transaction.status),
                  ],
                ),
                const Divider(height: 20),
                _buildDetailRow('Référence', _transaction.transactionReference),
                _buildDetailRow(
                  'Montant',
                  PriceUtils.formatPrice(_transaction.totalAmount),
                ),
                _buildDetailRow(
                  'Date',
                  _formatDateTime(_transaction.processedAt),
                ),
                _buildDetailRow(
                  'Bon activé',
                  'Non',
                  valueColor: accentColor,
                  isBold: true,
                ),
              ],
            ),
          ),

          if (_errorMessage != null) ...[
            const SizedBox(height: 16),
            _buildErrorBanner(),
          ],

          const SizedBox(height: 24),

          if (_transaction.canRetry)
            SizedBox(
              height: 54,
              child: ElevatedButton.icon(
                onPressed: _isRetrying ? null : _retryPayment,
                icon: _isRetrying
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.refresh),
                label: Text(
                  _isRetrying
                      ? 'Création d\'une nouvelle tentative...'
                      : 'Réessayer le paiement',
                  style: const TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2F55E0),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: OutlinedButton(
              onPressed: _isRetrying ? null : () => Navigator.of(context).pop(),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                side: const BorderSide(color: AppColors.border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                'Retour au formulaire',
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.errorLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.error.withOpacity(0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.warning_amber_rounded,
                  color: AppColors.error, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _errorMessage!,
                  style: const TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF991B1B),
                  ),
                ),
              ),
            ],
          ),
          if (_hadNetworkError) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _isCheckingStatus ? null : _verifyStatusFromServer,
              icon: _isCheckingStatus
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync, size: 16),
              label: const Text(
                'Vérifier le statut réel sur le serveur',
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF991B1B),
                side: const BorderSide(color: AppColors.error),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusPill(SandboxPaymentStatus status) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: status.color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: status.color.withOpacity(0.6)),
      ),
      child: Text(
        status.apiValue,
        style: TextStyle(
          fontFamily: 'Nunito',
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: status.color,
        ),
      ),
    );
  }

  Widget _buildDetailRow(
    String label,
    String value, {
    Color? valueColor,
    bool isBold = false,
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: const TextStyle(
                fontFamily: 'Nunito',
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontFamily: 'Nunito',
                      fontSize: 13,
                      fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
                      color: valueColor ?? AppColors.textPrimary,
                    ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 6),
                  trailing,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
