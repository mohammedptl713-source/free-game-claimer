enum StorePlatform {
  steam,
  epic;

  String get label => switch (this) {
        StorePlatform.steam => 'Steam',
        StorePlatform.epic => 'Epic Games',
      };

  static StorePlatform fromName(String value) {
    return StorePlatform.values.firstWhere(
      (e) => e.name == value,
      orElse: () => StorePlatform.epic,
    );
  }
}

enum ClaimStatus {
  pending,
  claimed,
  captchaRequired,
  failed;

  String get label => switch (this) {
        ClaimStatus.pending => 'Free Now',
        ClaimStatus.claimed => 'In Library',
        ClaimStatus.captchaRequired => 'CAPTCHA Needed',
        ClaimStatus.failed => 'Retry',
      };

  static ClaimStatus fromName(String value) {
    return ClaimStatus.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ClaimStatus.pending,
    );
  }
}

class FreeGame {
  final int? id;
  final StorePlatform platform;
  final String externalId;
  final String title;
  final String description;
  final String storeUrl;
  final String? imageUrl;
  final String? originalPrice;
  final bool isUpcoming;
  final DateTime? startsAt;
  final DateTime? expiresAt;
  final ClaimStatus status;
  final DateTime discoveredAt;
  final DateTime? claimedAt;

  const FreeGame({
    this.id,
    required this.platform,
    required this.externalId,
    required this.title,
    this.description = '',
    required this.storeUrl,
    this.imageUrl,
    this.originalPrice,
    this.isUpcoming = false,
    this.startsAt,
    this.expiresAt,
    this.status = ClaimStatus.pending,
    required this.discoveredAt,
    this.claimedAt,
  });

  FreeGame copyWith({
    int? id,
    ClaimStatus? status,
    DateTime? claimedAt,
    bool? isUpcoming,
    String? originalPrice,
    DateTime? startsAt,
    DateTime? expiresAt,
  }) {
    return FreeGame(
      id: id ?? this.id,
      platform: platform,
      externalId: externalId,
      title: title,
      description: description,
      storeUrl: storeUrl,
      imageUrl: imageUrl,
      originalPrice: originalPrice ?? this.originalPrice,
      isUpcoming: isUpcoming ?? this.isUpcoming,
      startsAt: startsAt ?? this.startsAt,
      expiresAt: expiresAt ?? this.expiresAt,
      status: status ?? this.status,
      discoveredAt: discoveredAt,
      claimedAt: claimedAt ?? this.claimedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'platform': platform.name,
      'external_id': externalId,
      'title': title,
      'description': description,
      'store_url': storeUrl,
      'image_url': imageUrl,
      'original_price': originalPrice,
      'is_upcoming': isUpcoming ? 1 : 0,
      'starts_at': startsAt?.toIso8601String(),
      'expires_at': expiresAt?.toIso8601String(),
      'status': status.name,
      'discovered_at': discoveredAt.toIso8601String(),
      'claimed_at': claimedAt?.toIso8601String(),
    };
  }

  factory FreeGame.fromMap(Map<String, Object?> map) {
    return FreeGame(
      id: map['id'] as int?,
      platform: StorePlatform.fromName(map['platform'] as String),
      externalId: map['external_id'] as String,
      title: map['title'] as String,
      description: (map['description'] as String?) ?? '',
      storeUrl: map['store_url'] as String,
      imageUrl: map['image_url'] as String?,
      originalPrice: map['original_price'] as String?,
      isUpcoming: ((map['is_upcoming'] as int?) ?? 0) == 1,
      startsAt: map['starts_at'] != null
          ? DateTime.tryParse(map['starts_at'] as String)
          : null,
      expiresAt: map['expires_at'] != null
          ? DateTime.tryParse(map['expires_at'] as String)
          : null,
      status: ClaimStatus.fromName(map['status'] as String),
      discoveredAt: DateTime.parse(map['discovered_at'] as String),
      claimedAt: map['claimed_at'] != null
          ? DateTime.tryParse(map['claimed_at'] as String)
          : null,
    );
  }
}
