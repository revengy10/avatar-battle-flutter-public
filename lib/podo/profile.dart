import 'package:equatable/equatable.dart';

class Profile extends Equatable {
  final String? id;
  final String? name;
  final String? email;
  final String? photoUrl;
  final DateTime? createdAt;

  const Profile({
    this.id,
    this.name,
    this.email,
    this.photoUrl,
    this.createdAt,
  });

  @override
  List<Object?> get props => [id, name, email, photoUrl, createdAt];

  Profile copyWith({
    String? id,
    String? name,
    String? email,
    String? photoUrl,
    DateTime? createdAt,
  }) {
    return Profile(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      photoUrl: photoUrl ?? this.photoUrl,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  factory Profile.fromJson(Map<String, dynamic> json) {
    return Profile(
      id: json['id']?.toString(),
      name: json['name'] as String?,
      email: json['email'] as String?,
      photoUrl: json['photo_url'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'email': email,
      'photo_url': photoUrl,
      'created_at': createdAt?.toIso8601String(),
    };
  }
}
