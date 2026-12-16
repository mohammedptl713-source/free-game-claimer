enum StorePlatform {
  steam,
  epic,
  gog,
  other;

  String get label => switch (this) {
        StorePlatform.steam => 'Steam',
        StorePlatform.epic => 'Epic Games',
        StorePlatform.gog => 'GOG',
        StorePlatform.other => 'Giveaway',
      };

  static StorePlatform fromName(String value) {
    return StorePlatform.values.firstWhere(
      (e) => e.name == value,
      orElse: () => StorePlatform.other,
    );
  }
}

enum ClaimStatus {
  pending,
  claimed,
  captchaRequired,
  failed;

  String get label => switch (this) {
        ClaimStatus.pending => 'Keep Forever',
        ClaimStatus.claimed => 'In Library',
        ClaimStatus.captchaRequired => 'CAPTCHA',
        ClaimStatus.failed => 'Retry',
      };

  static ClaimStatus fromName(String value) {
    return ClaimStatus.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ClaimStatus.pending,
    );
  }
}

enum PlayStatus {
  unplayed,
  playing,
  completed,
  dropped;

  String get label => switch (this) {
        PlayStatus.unplayed => 'Unplayed',
        PlayStatus.playing => 'Playing',
        PlayStatus.completed => 'Completed',
        PlayStatus.dropped => 'Dropped',
      };

  static PlayStatus fromName(String value) {
    return PlayStatus.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PlayStatus.unplayed,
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
  final bool isBookmarked;
  final bool isFreeWeekend;
  final DateTime? startsAt;
  final DateTime? expiresAt;
  final ClaimStatus status;
  final DateTime discoveredAt;
  final DateTime? claimedAt;
  final PlayStatus playStatus;
  final int userRating;
  final String userNote;
  final String collectionTag;
  final double playtimeHours;
  final int estimatedHours;
  final bool isDeleted;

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
    this.isBookmarked = false,
    this.isFreeWeekend = false,
    this.startsAt,
    this.expiresAt,
    this.status = ClaimStatus.pending,
    required this.discoveredAt,
    this.claimedAt,
    this.playStatus = PlayStatus.unplayed,
    this.userRating = 0,
    this.userNote = '',
    this.collectionTag = '',
    this.playtimeHours = 0,
    this.estimatedHours = 0,
    this.isDeleted = false,
  });

  bool get isExpiringSoon {
    if (isUpcoming || status == ClaimStatus.claimed || expiresAt == null) {
      return false;
    }
    final remaining = expiresAt!.difference(DateTime.now());
    return !remaining.isNegative && remaining.inHours < 24;
  }

  double get estimatedNumericPrice {
    if (originalPrice == null || originalPrice!.isEmpty) return 0;
    final cleaned = originalPrice!.replaceAll(RegExp(r'[^0-9.]'), '');
    return double.tryParse(cleaned) ?? 0;
  }

  FreeGame copyWith({
    int? id,
    ClaimStatus? status,
    DateTime? claimedAt,
    bool? isUpcoming,
    bool? isBookmarked,
    bool? isFreeWeekend,
    String? originalPrice,
    DateTime? startsAt,
    DateTime? expiresAt,
    PlayStatus? playStatus,
    int? userRating,
    String? userNote,
    String? collectionTag,
    double? playtimeHours,
    int? estimatedHours,
    bool? isDeleted,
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
      isBookmarked: isBookmarked ?? this.isBookmarked,
      isFreeWeekend: isFreeWeekend ?? this.isFreeWeekend,
      startsAt: startsAt ?? this.startsAt,
      expiresAt: expiresAt ?? this.expiresAt,
      status: status ?? this.status,
      discoveredAt: discoveredAt,
      claimedAt: claimedAt ?? this.claimedAt,
      playStatus: playStatus ?? this.playStatus,
      userRating: userRating ?? this.userRating,
      userNote: userNote ?? this.userNote,
      collectionTag: collectionTag ?? this.collectionTag,
      playtimeHours: playtimeHours ?? this.playtimeHours,
      estimatedHours: estimatedHours ?? this.estimatedHours,
      isDeleted: isDeleted ?? this.isDeleted,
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
      'is_bookmarked': isBookmarked ? 1 : 0,
      'is_free_weekend': isFreeWeekend ? 1 : 0,
      'starts_at': startsAt?.toIso8601String(),
      'expires_at': expiresAt?.toIso8601String(),
      'status': status.name,
      'discovered_at': discoveredAt.toIso8601String(),
      'claimed_at': claimedAt?.toIso8601String(),
      'play_status': playStatus.name,
      'user_rating': userRating,
      'user_note': userNote,
      'collection_tag': collectionTag,
      'playtime_hours': playtimeHours,
      'estimated_hours': estimatedHours,
      'is_deleted': isDeleted ? 1 : 0,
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
      isBookmarked: ((map['is_bookmarked'] as int?) ?? 0) == 1,
      isFreeWeekend: ((map['is_free_weekend'] as int?) ?? 0) == 1,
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
      playStatus:
          PlayStatus.fromName((map['play_status'] as String?) ?? 'unplayed'),
      userRating: (map['user_rating'] as int?) ?? 0,
      userNote: (map['user_note'] as String?) ?? '',
      collectionTag: (map['collection_tag'] as String?) ?? '',
      playtimeHours: ((map['playtime_hours'] as num?) ?? 0).toDouble(),
      estimatedHours: (map['estimated_hours'] as int?) ?? 0,
      isDeleted: ((map['is_deleted'] as int?) ?? 0) == 1,
    );
  }
}

class WatchlistItem {
  final String gameId;
  final String title;
  final String? thumbUrl;
  final double targetPrice;
  final double? currentPrice;
  final String? dealId;
  final DateTime? updatedAt;

  const WatchlistItem({
    required this.gameId,
    required this.title,
    this.thumbUrl,
    required this.targetPrice,
    this.currentPrice,
    this.dealId,
    this.updatedAt,
  });

  bool get isTargetHit => currentPrice != null && currentPrice! <= targetPrice;

  String get dealUrl => (dealId != null && dealId!.isNotEmpty)
      ? 'https://www.cheapshark.com/redirect?dealID=$dealId'
      : 'https://www.cheapshark.com/';

  Map<String, Object?> toMap() => {
        'game_id': gameId,
        'title': title,
        'thumb_url': thumbUrl,
        'target_price': targetPrice,
        'current_price': currentPrice,
        'deal_id': dealId,
        'updated_at': updatedAt?.toIso8601String(),
      };

  factory WatchlistItem.fromMap(Map<String, Object?> map) => WatchlistItem(
        gameId: map['game_id'] as String,
        title: map['title'] as String,
        thumbUrl: map['thumb_url'] as String?,
        targetPrice: (map['target_price'] as num).toDouble(),
        currentPrice: (map['current_price'] as num?)?.toDouble(),
        dealId: map['deal_id'] as String?,
        updatedAt: map['updated_at'] != null
            ? DateTime.tryParse(map['updated_at'] as String)
            : null,
      );
}


class PlaySession {
  final int? id;
  final String gameKey;
  final String gameTitle;
  final double hours;
  final String note;
  final DateTime playedAt;

  const PlaySession({
    this.id,
    required this.gameKey,
    required this.gameTitle,
    required this.hours,
    this.note = '',
    required this.playedAt,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'game_key': gameKey,
        'game_title': gameTitle,
        'hours': hours,
        'note': note,
        'played_at': playedAt.toIso8601String(),
      };

  factory PlaySession.fromMap(Map<String, Object?> map) => PlaySession(
        id: map['id'] as int?,
        gameKey: map['game_key'] as String,
        gameTitle: map['game_title'] as String,
        hours: ((map['hours'] as num?) ?? 0).toDouble(),
        note: (map['note'] as String?) ?? '',
        playedAt: DateTime.parse(map['played_at'] as String),
      );
}
