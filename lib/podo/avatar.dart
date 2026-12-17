import 'package:equatable/equatable.dart';
import 'package:json_annotation/json_annotation.dart';

part 'avatar.g.dart';

@JsonSerializable()
class Avatar extends Equatable {
  @JsonKey(fromJson: _idToString)
  final String id;
  final String? name;
  final String? url;
  @JsonKey(name: 'created_at')
  final DateTime? createdAt;

  const Avatar({required this.id, this.name, this.url, this.createdAt});

  factory Avatar.fromJson(Map<String, dynamic> json) => _$AvatarFromJson(json);

  Map<String, dynamic> toJson() => _$AvatarToJson(this);

  @override
  List<Object?> get props => [id, name, url, createdAt];
}

String _idToString(dynamic value) => value.toString();
