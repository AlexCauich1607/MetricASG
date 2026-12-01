class UserProfile {
  const UserProfile({
    required this.id,
    required this.email,
    required this.role,
    required this.active,
    this.name,
    this.lastname,
    this.position,
    this.phone,
    this.profilePhoto,
    this.joined,
    this.lastLogin,
  });

  final int id;
  final String? name;
  final String? lastname;
  final String? position;
  final String email;
  final String? phone;
  final String? profilePhoto;
  final String role;
  final DateTime? joined;
  final DateTime? lastLogin;
  final bool active;

  String get fullName {
    final parts =
        [name, lastname]
            .where((part) => part != null && part.trim().isNotEmpty)
            .cast<String>()
            .toList();
    return parts.isEmpty ? email : parts.join(' ');
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: (json['id'] as num).toInt(),
      name: json['name'] as String?,
      lastname: json['lastname'] as String?,
      position: json['position'] as String?,
      email: (json['email'] as String?) ?? '',
      phone: json['phone'] as String?,
      profilePhoto: json['profile_photo'] as String?,
      role: (json['role'] as String?) ?? 'user',
      joined:
          json['joined'] != null
              ? DateTime.tryParse(json['joined'] as String)
              : null,
      lastLogin:
          json['last_login'] != null
              ? DateTime.tryParse(json['last_login'] as String)
              : null,
      active: (json['active'] as bool?) ?? true,
    );
  }
}

class LoginResult {
  const LoginResult({
    required this.accessToken,
    required this.userId,
    required this.name,
    required this.email,
    required this.role,
    this.profilePhoto,
    this.refreshToken,
  });

  final String accessToken;
  final int userId;
  final String name;
  final String email;
  final String role;
  final String? profilePhoto;
  final String? refreshToken;
}
