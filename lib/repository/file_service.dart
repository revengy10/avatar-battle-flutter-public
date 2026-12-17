import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:dio/dio.dart';
import 'package:injectable/injectable.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import 'package:avatarx/models/photo_response.dart';

@injectable
class FileService {
  static const _uuid = Uuid();

  Future<String> createTemporaryImageFile(
    Uint8List imageBytes,
    String fileName,
  ) async {
    final directory = await getTemporaryDirectory();
    final filePath = '${directory.path}/$fileName';
    final file = File(filePath);
    await file.writeAsBytes(imageBytes);
    return file.path;
  }

  Future<Uint8List> _getImageBytes(PhotoResponse response) async {
    if (response.hasImageUrl) {
      try {
        final dio = Dio();
        final dioResponse = await dio.get<List<int>>(
          response.imageUrl!,
          options: Options(responseType: ResponseType.bytes),
        );
        if (dioResponse.statusCode == 200 && dioResponse.data != null) {
          return Uint8List.fromList(dioResponse.data!);
        }
      } catch (e) {
        // Fallback to base64 if URL fails
      }
    }

    if (response.hasImageBytes) {
      return response.imageBytes!;
    }

    throw Exception('No image data available');
  }

  Future<bool> shareFile(
    PhotoResponse response,
    String? shareText,
    String? shareSubject, {
    Rect? sharePositionOrigin,
  }) async {
    final imageBytes = await _getImageBytes(response);
    final filePath = await createShareImageFile(imageBytes);

    final xFile = XFile(filePath, mimeType: 'image/png');

    // Using Share.shareXFiles - ignore deprecation warning as it's the only working method
    // sharePositionOrigin is required for iPad where share sheet opens as a popover
    // ignore: deprecated_member_use
    final result = await Share.shareXFiles(
      [xFile],
      text: shareText ?? 'Check out my new avatar created with AvatarX!',
      subject: shareSubject ?? 'My Dream Avatar',
      sharePositionOrigin: sharePositionOrigin,
    );

    bool shareSuccessful = result.status == ShareResultStatus.success;

    await deleteFile(filePath);

    return shareSuccessful;
  }

  Future<String> createGalleryImageFile(PhotoResponse response) async {
    final imageBytes = await _getImageBytes(response);
    final uniqueId = _uuid.v4();
    return await createTemporaryImageFile(
      imageBytes,
      'avatar_image_$uniqueId.png',
    );
  }

  Future<String> createShareImageFile(Uint8List imageBytes) async {
    final uniqueId = _uuid.v4();
    return await createTemporaryImageFile(
      imageBytes,
      'shared_avatar_image_$uniqueId.png',
    );
  }

  Future<void> deleteFile(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      //Ignore deletion errors
    }
  }
}
