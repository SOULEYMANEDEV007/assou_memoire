import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../data/models/sandbox_payment_model.dart';
import '../../data/models/voucher_purchase_request.dart';
import '../../data/services/payment_service.dart';
import '../../data/services/user_service.dart';
import '../../providers/reward_provider.dart';
import '../../services/local_notification_helper.dart';
import '../../theme/app_theme.dart';
import '../../utils/price_utils.dart';
import '../mes-bons/mes_bons.dart';

/// Realistic Wave Checkout screen backed by Laravel Sandbox Payment API.
/// No real money is moved, yet every transaction & voucher state is persisted in MySQL.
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
  static const Color _waveBlue = Color(0xFF1DC4FF);
  static const Color _waveDeep = Color(0xFF0E7490);
  static const Color _assouBlue = Color(0xFF2F55E0);

  late SandboxTransactionData _transaction;
  final TextEditingController _wavePhoneController = TextEditingController();
  final TextEditingController _wavePinController = TextEditingController();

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
    _prefillUserPhone();
  }

  Future<void> _prefillUserPhone() async {
    try {
      final user = await UserService.getCurrentUser();
      if (mounted && user != null && user.phoneNumber.isNotEmpty) {
        _wavePhoneController.text = user.phoneNumber;
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _wavePhoneController.dispose();
    _wavePinController.dispose();
    _resultAnimController.dispose();
    super.dispose();
  }

  Future<void> _processWavePayment(String outcome, {String? reason}) async {
    if (_isProcessing || _isRetrying) return;
    if (_transaction.status != SandboxPaymentStatus.pending) return;

    final String label = switch (outcome) {
      'SUCCESS' => 'Validation du paiement Wave en cours...',
      'FAILED' => 'Vérification du compte Wave...',
      'CANCELLED' => 'Annulation du paiement en cours...',
      _ => 'Traitement en cours...',
    };

    setState(() {
      _isProcessing = true;
      _processingMessage = label;
      _errorMessage = null;
      _hadNetworkError = false;
    });

    // Short realistic payment gateway processing animation
    await Future.delayed(const Duration(milliseconds: 1200));
    if (!mounted) return;

    final result = await PaymentService.simulateSandboxPayment(
      token: widget.token,
      transactionReference: _transaction.transactionReference,
      outcome: outcome,
      reason: reason,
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
        LocalNotificationHelper.show(
          title: 'Paiement Wave confirmé !',
          body:
              'Votre bon de ${PriceUtils.formatPrice(_transaction.voucherAmount)} (${_transaction.voucher.boutiqueName}) est actif.',
        );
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
              'Paiement toujours en attente de confirmation.',
            ),
            backgroundColor: _assouBlue,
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
        _wavePinController.clear();
      });
      _resultAnimController.reset();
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
        content: Text('Référence copiée'),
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
    final bool showFailureMenu =
        _transaction.status == SandboxPaymentStatus.pending && !_isProcessing;

    return PopScope(
      canPop: !_isProcessing && !_isRetrying,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: _assouBlue,
          foregroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
          automaticallyImplyLeading:
              _transaction.status != SandboxPaymentStatus.success &&
                  !_isProcessing,
          title: const Text(
            'Paiement Wave',
            style: TextStyle(
              fontFamily: 'Nunito',
              fontWeight: FontWeight.w700,
              fontSize: 18,
            ),
          ),
          actions: [
            if (showFailureMenu)
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: Colors.white70),
                onSelected: (value) {
                  if (value == 'fail_balance') {
                    _processWavePayment(
                      'FAILED',
                      reason: 'Solde Wave insuffisant pour effectuer ce paiement.',
                    );
                  } else if (value == 'fail_rejected') {
                    _processWavePayment(
                      'FAILED',
                      reason: 'Transaction refusée par l\'opérateur Wave.',
                    );
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem<String>(
                    value: 'fail_balance',
                    child: Row(
                      children: [
                        Icon(Icons.account_balance_wallet_outlined,
                            size: 18, color: AppColors.error),
                        SizedBox(width: 8),
                        Text('Cas : Solde insuffisant'),
                      ],
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'fail_rejected',
                    child: Row(
                      children: [
                        Icon(Icons.error_outline,
                            size: 18, color: AppColors.error),
                        SizedBox(width: 8),
                        Text('Cas : Paiement refusé'),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ),
        body: SafeArea(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: _buildCurrentView(),
          ),
        ),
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
        return _buildWaveCheckoutView();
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
              Image.asset(
                'assets/images/nav-logo.png',
                height: 46,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.payment,
                  color: _waveBlue,
                  size: 46,
                ),
              ),
              const SizedBox(height: 20),
              const SizedBox(
                width: 52,
                height: 52,
                child: CircularProgressIndicator(
                  strokeWidth: 4.5,
                  color: _waveBlue,
                ),
              ),
              const SizedBox(height: 22),
              Text(
                _processingMessage ?? 'Validation du paiement Wave...',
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
                PriceUtils.formatPrice(_transaction.totalAmount),
                style: const TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: _assouBlue,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Veuillez patienter quelques secondes...',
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

  Widget _buildWaveCheckoutView() {
    return SingleChildScrollView(
      key: const ValueKey('pending'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Wave + ASSOU Header Card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [_waveBlue, _assouBlue],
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
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Image.asset(
                        'assets/images/nav-logo.png',
                        height: 28,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.payment,
                          color: _waveBlue,
                          size: 26,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Wave Checkout',
                            style: TextStyle(
                              fontFamily: 'Nunito',
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Marchand : ASSOU Côte d\'Ivoire',
                            style: TextStyle(
                              fontFamily: 'Nunito',
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.22),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock_outline,
                              size: 13, color: Colors.white),
                          SizedBox(width: 4),
                          Text(
                            'Sécurisé',
                            style: TextStyle(
                              fontFamily: 'Nunito',
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                const Text(
                  'Montant à payer',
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

          // Order Details Card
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
                  'Détails du paiement',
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
                    color: _assouBlue,
                    onPressed: () =>
                        _copyReference(_transaction.transactionReference),
                  ),
                ),
                _buildDetailRow('Bon', _transaction.voucher.libelle),
                _buildDetailRow('Boutique', _transaction.voucher.boutiqueName),
                _buildDetailRow(
                    'Bénéficiaire', _transaction.recipient.displayLabel),
                _buildDetailRow(
                  'Montant du bon',
                  PriceUtils.formatPrice(_transaction.voucherAmount),
                ),
                _buildDetailRow(
                  'Frais (${_transaction.feeRate.toStringAsFixed(0)}%)',
                  PriceUtils.formatPrice(_transaction.fees),
                ),
                _buildDetailRow('Opérateur', 'Wave Mobile Money'),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Realistic Wave Account Confirmation Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _waveBlue.withOpacity(0.45)),
              boxShadow: AppShadows.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Icons.phone_android, size: 18, color: _waveDeep),
                    SizedBox(width: 8),
                    Text(
                      'Confirmation de votre compte Wave',
                      style: TextStyle(
                        fontFamily: 'Nunito',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _wavePhoneController,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Numéro Wave',
                    hintText: 'Ex : 07 00 00 00 00',
                    prefixText: '+225 ',
                    filled: true,
                    fillColor: AppColors.surfaceVariant,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 14),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _wavePinController,
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Code secret Wave (4 chiffres)',
                    hintText: '••••',
                    prefixIcon: const Icon(Icons.lock_outline, size: 18),
                    filled: true,
                    fillColor: AppColors.surfaceVariant,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 14),
                  ),
                ),
              ],
            ),
          ),

          if (_errorMessage != null) ...[
            const SizedBox(height: 16),
            _buildErrorBanner(),
          ],

          const SizedBox(height: 20),

          // Primary Wave Confirm Button
          SizedBox(
            height: 54,
            child: ElevatedButton.icon(
              onPressed: _isProcessing
                  ? null
                  : () => _processWavePayment(
                        'SUCCESS',
                        reason: 'Paiement Wave validé avec succès',
                      ),
              icon: const Icon(Icons.check_circle_outline),
              label: Text(
                'Confirmer et payer ${PriceUtils.formatPrice(_transaction.totalAmount)}',
                style: const TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _assouBlue,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 3,
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Cancel Payment Button
          SizedBox(
            height: 48,
            child: TextButton(
              onPressed: _isProcessing
                  ? null
                  : () => _processWavePayment(
                        'CANCELLED',
                        reason: 'Paiement Wave annulé par l\'utilisateur.',
                      ),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
                backgroundColor: AppColors.surfaceVariant,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                'Annuler le paiement',
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),

          const SizedBox(height: 14),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.verified_user_outlined,
                  size: 14, color: AppColors.textTertiary),
              SizedBox(width: 6),
              Text(
                'Transaction chiffrée et protégée par ASSOU Pay',
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 11,
                  color: AppColors.textTertiary,
                ),
              ),
            ],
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
            'Paiement Wave confirmé !',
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
                    Row(
                      children: [
                        Image.asset(
                          'assets/images/nav-logo.png',
                          height: 24,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const SizedBox(),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Reçu de paiement',
                          style: TextStyle(
                            fontFamily: 'Nunito',
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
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
                    color: _assouBlue,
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
                _buildDetailRow('Méthode', 'Wave Mobile Money'),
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
                  'Bénéficiaire',
                  _transaction.recipient.displayLabel,
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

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
                backgroundColor: _assouBlue,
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
                foregroundColor: _assouBlue,
                side: const BorderSide(color: _assouBlue),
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
                    ? 'Vous avez annulé la transaction Wave. Aucun montant n\'a été débité.'
                    : 'Le paiement Wave n\'a pas abouti. Aucun montant n\'a été débité.'),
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
                      'Résumé de la transaction',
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
                _buildDetailRow('Opérateur', 'Wave Mobile Money'),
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
                      ? 'Reconnexion à Wave...'
                      : 'Réessayer le paiement',
                  style: const TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _assouBlue,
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
                'Retour',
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
                'Vérifier le statut du paiement',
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
        status.labelFr,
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
