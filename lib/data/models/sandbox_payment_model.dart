import 'package:flutter/material.dart';

enum SandboxPaymentStatus {
  pending,
  success,
  failed,
  cancelled,
  unknown;

  static SandboxPaymentStatus fromString(String? value) {
    switch ((value ?? '').toUpperCase().trim()) {
      case 'PENDING':
        return SandboxPaymentStatus.pending;
      case 'SUCCESS':
      case 'SUCCEEDED':
        return SandboxPaymentStatus.success;
      case 'FAILED':
        return SandboxPaymentStatus.failed;
      case 'CANCELLED':
      case 'CANCELED':
        return SandboxPaymentStatus.cancelled;
      default:
        return SandboxPaymentStatus.unknown;
    }
  }

  String get apiValue {
    switch (this) {
      case SandboxPaymentStatus.pending:
        return 'PENDING';
      case SandboxPaymentStatus.success:
        return 'SUCCESS';
      case SandboxPaymentStatus.failed:
        return 'FAILED';
      case SandboxPaymentStatus.cancelled:
        return 'CANCELLED';
      case SandboxPaymentStatus.unknown:
        return 'UNKNOWN';
    }
  }

  String get labelFr {
    switch (this) {
      case SandboxPaymentStatus.pending:
        return 'En attente';
      case SandboxPaymentStatus.success:
        return 'Confirmé';
      case SandboxPaymentStatus.failed:
        return 'Échoué';
      case SandboxPaymentStatus.cancelled:
        return 'Annulé';
      case SandboxPaymentStatus.unknown:
        return 'Inconnu';
    }
  }

  Color get color {
    switch (this) {
      case SandboxPaymentStatus.pending:
        return const Color(0xFFF59E0B);
      case SandboxPaymentStatus.success:
        return const Color(0xFF10B981);
      case SandboxPaymentStatus.failed:
        return const Color(0xFFEF4444);
      case SandboxPaymentStatus.cancelled:
        return const Color(0xFF64748B);
      case SandboxPaymentStatus.unknown:
        return const Color(0xFF94A3B8);
    }
  }
}

class SandboxVoucherInfo {
  final int? bonAchatId;
  final String libelle;
  final int? boutiqueId;
  final String boutiqueName;
  final bool isUniversal;
  final String? dateExpire;
  final bool activated;
  final int? paiementBonId;
  final String? paiementBonSlug;
  final String? voucherStatus;

  const SandboxVoucherInfo({
    this.bonAchatId,
    required this.libelle,
    this.boutiqueId,
    required this.boutiqueName,
    required this.isUniversal,
    this.dateExpire,
    required this.activated,
    this.paiementBonId,
    this.paiementBonSlug,
    this.voucherStatus,
  });

  factory SandboxVoucherInfo.fromJson(Map<String, dynamic> json) {
    return SandboxVoucherInfo(
      bonAchatId: json['bon_achat_id'] is int
          ? json['bon_achat_id']
          : int.tryParse('${json['bon_achat_id'] ?? ''}'),
      libelle: (json['libelle'] ?? "Bon d'achat ASSOU").toString(),
      boutiqueId: json['boutique_id'] is int
          ? json['boutique_id']
          : int.tryParse('${json['boutique_id'] ?? ''}'),
      boutiqueName:
          (json['boutique_name'] ?? 'Toutes les boutiques').toString(),
      isUniversal: json['is_universal'] == true || json['is_universal'] == 1,
      dateExpire: json['date_expire']?.toString(),
      activated: json['activated'] == true,
      paiementBonId: json['paiement_bon_id'] is int
          ? json['paiement_bon_id']
          : int.tryParse('${json['paiement_bon_id'] ?? ''}'),
      paiementBonSlug: json['paiement_bon_slug']?.toString(),
      voucherStatus: json['voucher_status']?.toString(),
    );
  }
}

class SandboxRecipientInfo {
  final String? name;
  final String? phone;
  final bool isSelf;

  const SandboxRecipientInfo({
    this.name,
    this.phone,
    required this.isSelf,
  });

  factory SandboxRecipientInfo.fromJson(Map<String, dynamic> json) {
    return SandboxRecipientInfo(
      name: json['name']?.toString(),
      phone: json['phone']?.toString(),
      isSelf: json['is_self'] == true,
    );
  }

  String get displayLabel {
    if (isSelf) return 'Moi-même';
    if (name != null && name!.trim().isNotEmpty) {
      return phone != null && phone!.isNotEmpty ? '$name ($phone)' : name!;
    }
    if (phone != null && phone!.isNotEmpty) return phone!;
    return 'Destinataire';
  }
}

class SandboxTransactionData {
  final bool sandboxMode;
  final String sandboxLabel;
  final String transactionReference;
  final SandboxPaymentStatus status;
  final int etat;
  final String paymentMethod;
  final String currency;
  final double voucherAmount;
  final double fees;
  final double feeRate;
  final double totalAmount;
  final int quantite;
  final DateTime? processedAt;
  final DateTime? createdAt;
  final String? outcomeReason;
  final bool canRetry;
  final SandboxVoucherInfo voucher;
  final SandboxRecipientInfo recipient;

  const SandboxTransactionData({
    required this.sandboxMode,
    required this.sandboxLabel,
    required this.transactionReference,
    required this.status,
    required this.etat,
    required this.paymentMethod,
    required this.currency,
    required this.voucherAmount,
    required this.fees,
    required this.feeRate,
    required this.totalAmount,
    required this.quantite,
    this.processedAt,
    this.createdAt,
    this.outcomeReason,
    required this.canRetry,
    required this.voucher,
    required this.recipient,
  });

  static double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0.0;
  }

  factory SandboxTransactionData.fromJson(Map<String, dynamic> json) {
    return SandboxTransactionData(
      sandboxMode: json['sandbox_mode'] != false,
      sandboxLabel: (json['sandbox_label'] ?? 'MODE SANDBOX — PAIEMENT SIMULÉ')
          .toString(),
      transactionReference: (json['transaction_reference'] ?? '').toString(),
      status: SandboxPaymentStatus.fromString(json['payment_status']?.toString()),
      etat: json['etat'] is int
          ? json['etat']
          : int.tryParse('${json['etat'] ?? 3}') ?? 3,
      paymentMethod: (json['payment_method'] ?? 'sandbox').toString(),
      currency: (json['currency'] ?? 'XOF').toString(),
      voucherAmount: _toDouble(json['voucher_amount']),
      fees: _toDouble(json['fees']),
      feeRate: _toDouble(json['fee_rate']),
      totalAmount: _toDouble(json['total_amount']),
      quantite: json['quantite'] is int
          ? json['quantite']
          : int.tryParse('${json['quantite'] ?? 1}') ?? 1,
      processedAt: json['processed_at'] != null
          ? DateTime.tryParse(json['processed_at'].toString())
          : null,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      outcomeReason: json['outcome_reason']?.toString(),
      canRetry: json['can_retry'] == true,
      voucher: SandboxVoucherInfo.fromJson(
        (json['voucher'] as Map<String, dynamic>?) ?? const {},
      ),
      recipient: SandboxRecipientInfo.fromJson(
        (json['recipient'] as Map<String, dynamic>?) ?? const {},
      ),
    );
  }
}

class SandboxApiResult<T> {
  final bool success;
  final int statusCode;
  final String message;
  final T? data;
  final bool isNetworkError;

  const SandboxApiResult({
    required this.success,
    required this.statusCode,
    required this.message,
    this.data,
    this.isNetworkError = false,
  });
}
