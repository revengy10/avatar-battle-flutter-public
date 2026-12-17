import 'dart:convert';
import 'dart:typed_data';
import 'package:equatable/equatable.dart';
import 'package:json_annotation/json_annotation.dart';

part 'photo_response.g.dart';

@JsonSerializable(explicitToJson: true, fieldRename: FieldRename.snake)
class PhotoResponse extends Equatable {
  @JsonKey(name: '_id')
  final Map<String, dynamic>? id;
  final String? uid;
  final String? image;
  @JsonKey(name: 'comfy-container')
  final String? comfyContainer;
  final String? workflow;
  final String? description;
  @JsonKey(name: 'avatarx-lora')
  final String? avatarxLora;
  final String? label;
  @JsonKey(name: 'label_color')
  final String? labelColor;
  @JsonKey(name: 'negativePrompt')
  final String? negativePrompt;
  final String? cfgValue;
  final String? labelFontSize;
  final String? textMarginX;
  final String? textMarginY;
  final String? nsfwThresholdValue;
  final String? promptStyle;
  final String? imgWidth;
  final String? imgHeight;
  final String? outputPath;
  final String? nsfwStatus;

  const PhotoResponse({
    this.id,
    this.uid,
    this.image,
    this.comfyContainer,
    this.workflow,
    this.description,
    this.avatarxLora,
    this.label,
    this.labelColor,
    this.negativePrompt,
    this.cfgValue,
    this.labelFontSize,
    this.textMarginX,
    this.textMarginY,
    this.nsfwThresholdValue,
    this.promptStyle,
    this.imgWidth,
    this.imgHeight,
    this.outputPath,
    this.nsfwStatus,
  });

  Uint8List? get imageBytes {
    if (image != null && image!.isNotEmpty) {
      try {
        return base64Decode(image!);
      } catch (e) {
        return null;
      }
    }
    return null;
  }

  String? get imageUrl {
    if (outputPath != null && outputPath!.isNotEmpty) {
      return outputPath;
    }
    return null;
  }

  bool get hasImageUrl => imageUrl != null;
  bool get hasImageBytes => imageBytes != null;

  factory PhotoResponse.fromJson(Map<String, dynamic> json) =>
      _$PhotoResponseFromJson(json);

  Map<String, dynamic> toJson() => _$PhotoResponseToJson(this);

  @override
  List<Object?> get props => [
    id,
    uid,
    image,
    comfyContainer,
    workflow,
    description,
    avatarxLora,
    label,
    labelColor,
    negativePrompt,
    cfgValue,
    labelFontSize,
    textMarginX,
    textMarginY,
    nsfwThresholdValue,
    promptStyle,
    imgWidth,
    imgHeight,
    outputPath,
    nsfwStatus,
  ];
}
