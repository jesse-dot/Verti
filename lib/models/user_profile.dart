/// A badge earned by (or available to) a user.
class UserBadge {
  const UserBadge({
    required this.id,
    required this.label,
    this.description = '',
    this.icon = '',
    this.awardedAt,
  });

  factory UserBadge.fromJson(Map<String, dynamic> json) => UserBadge(
        id: json['id'] as String,
        label: (json['label'] as String?) ?? json['id'] as String,
        description: (json['description'] as String?) ?? '',
        icon: (json['icon'] as String?) ?? '',
        awardedAt: json['awardedAt'] is String
            ? DateTime.tryParse(json['awardedAt'] as String)
            : null,
      );

  final String id;
  final String label;
  final String description;
  final String icon;
  final DateTime? awardedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'label': label,
        'description': description,
        'icon': icon,
        if (awardedAt != null) 'awardedAt': awardedAt!.toUtc().toIso8601String(),
      };
}

/// Public profile of a Verti user.
class UserProfile {
  const UserProfile({
    required this.id,
    required this.username,
    required this.displayName,
    this.bio = '',
    this.avatarUrl,
    this.createdAt,
    this.videoCount = 0,
    this.totalLikes = 0,
    this.totalSaves = 0,
    this.badges = const <UserBadge>[],
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        id: json['id'] as String,
        username: json['username'] as String,
        displayName: (json['displayName'] as String?) ??
            json['username'] as String,
        bio: (json['bio'] as String?) ?? '',
        avatarUrl: json['avatarUrl'] as String?,
        createdAt: json['createdAt'] is String
            ? DateTime.tryParse(json['createdAt'] as String)
            : null,
        videoCount: (json['videoCount'] as num?)?.toInt() ?? 0,
        totalLikes: (json['totalLikes'] as num?)?.toInt() ?? 0,
        totalSaves: (json['totalSaves'] as num?)?.toInt() ?? 0,
        badges: ((json['badges'] as List<dynamic>?) ?? const <dynamic>[])
            .map((dynamic b) => UserBadge.fromJson(b as Map<String, dynamic>))
            .toList(growable: false),
      );

  final String id;
  final String username;
  final String displayName;
  final String bio;
  final String? avatarUrl;
  final DateTime? createdAt;
  final int videoCount;
  final int totalLikes;
  final int totalSaves;
  final List<UserBadge> badges;

  UserProfile copyWith({String? displayName, String? bio}) => UserProfile(
        id: id,
        username: username,
        displayName: displayName ?? this.displayName,
        bio: bio ?? this.bio,
        avatarUrl: avatarUrl,
        createdAt: createdAt,
        videoCount: videoCount,
        totalLikes: totalLikes,
        totalSaves: totalSaves,
        badges: badges,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'username': username,
        'displayName': displayName,
        'bio': bio,
        'avatarUrl': avatarUrl,
        if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
        'videoCount': videoCount,
        'totalLikes': totalLikes,
        'totalSaves': totalSaves,
        'badges': badges.map((UserBadge b) => b.toJson()).toList(),
      };
}

/// An authenticated session: bearer token plus the signed-in profile.
class AuthSession {
  const AuthSession({required this.token, required this.user});

  factory AuthSession.fromJson(Map<String, dynamic> json) => AuthSession(
        token: json['token'] as String,
        user: UserProfile.fromJson(json['user'] as Map<String, dynamic>),
      );

  final String token;
  final UserProfile user;
}
