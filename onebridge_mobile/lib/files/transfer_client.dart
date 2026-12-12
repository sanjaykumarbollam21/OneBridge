/// Mobile File Transfer Client for Beru.
/// Handles chunked uploads, download streaming with Range support, and SHA-256 verification.
library;

import 'dart:io';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

class MobileTransferClient {
  static const String defaultDownloadDirectory =
      '/storage/emulated/0/Download/OneBridge';
  static const MethodChannel _nativeChannel =
      MethodChannel('com.onebridge.assistant/native');

  final String hubBaseUrl;
  final String deviceToken;
  final String downloadDirectory;
  final Future<String> Function(String fileName, String mime, Uint8List bytes)?
      nativeSaveOverride;

  MobileTransferClient({
    required this.hubBaseUrl,
    required this.deviceToken,
    this.downloadDirectory = defaultDownloadDirectory,
    this.nativeSaveOverride,
  });

  String _deriveMime(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.apk')) return 'application/vnd.android.package-archive';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.mp4')) return 'video/mp4';
    if (lower.endsWith('.mp3')) return 'audio/mpeg';
    if (lower.endsWith('.wav')) return 'audio/wav';
    if (lower.endsWith('.m4a')) return 'audio/mp4';
    if (lower.endsWith('.zip')) return 'application/zip';
    if (lower.endsWith('.txt')) return 'text/plain';
    if (lower.endsWith('.json')) return 'application/json';
    if (lower.endsWith('.csv')) return 'text/csv';
    return 'application/octet-stream';
  }

  File _resolveUniqueFile(Directory dir, String fileName) {
    final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    final baseName = safeName.isEmpty ? 'onebridge_file' : safeName;
    var candidate = File("${dir.path}/$baseName");
    if (!candidate.existsSync()) return candidate;
    final dot = baseName.lastIndexOf('.');
    final stem = (dot > 0 && dot < baseName.length - 1) ? baseName.substring(0, dot) : baseName;
    final ext = (dot > 0 && dot < baseName.length - 1) ? baseName.substring(dot) : '';
    var counter = 1;
    while (candidate.existsSync() && counter < 10000) {
      candidate = File("${dir.path}/$stem ($counter)$ext");
      counter++;
    }
    return candidate;
  }

  /// Uploads a file in chunks to Hub
  Future<String> uploadFile({
    required File file,
    required String toDevice,
    String? mimeType,
    void Function(double progress)? onProgress,
  }) async {
    onProgress?.call(0.0);
    final bytes = await file.readAsBytes();
    final fileSize = bytes.length;
    final sha256Hash = sha256.convert(bytes).toString();
    final fileName = file.uri.pathSegments.last;

    // 1. Start transfer
    final startUrl = Uri.parse("$hubBaseUrl/transfer/start");
    final startRes = await http.post(
      startUrl,
      headers: {
        "Authorization": "Bearer $deviceToken",
        "Content-Type": "application/json",
      },
      body: jsonEncode({
        "from_device": "android",
        "to_device": toDevice,
        "name": fileName,
        "size": fileSize,
        "sha256": sha256Hash,
        "mime": mimeType ?? _deriveMime(fileName),
      }),
    );

    if (startRes.statusCode != 200) {
      throw Exception("Failed to start transfer: ${startRes.body}");
    }

    final startData = jsonDecode(startRes.body);
    final String transferId = startData["transfer_id"];
    final int chunkSize = (startData["chunk_size"] as num).toInt();
    final String uploadToken = startData["upload_token"];
    final int totalChunks = (startData["total_chunks"] as num).toInt();
    onProgress?.call(0.05);

    // 2. Upload each chunk
    for (int i = 0; i < totalChunks; i++) {
      final int start = i * chunkSize;
      final int end = (start + chunkSize > fileSize) ? fileSize : (start + chunkSize);
      final chunkBytes = bytes.sublist(start, end);

      final chunkUrl = Uri.parse("$hubBaseUrl/transfer/$transferId/chunk/$i");
      final chunkRes = await http.put(
        chunkUrl,
        headers: {
          "X-Upload-Token": uploadToken,
          "Content-Type": "application/octet-stream",
        },
        body: chunkBytes,
      );

      if (chunkRes.statusCode != 200) {
        throw Exception("Chunk $i upload failed: ${chunkRes.body}");
      }
      onProgress?.call((i + 1) / totalChunks);
    }

    return transferId;
  }

  /// Downloads and verifies a file from OneBridge Hub.
  Future<File> downloadAndVerifyFile({
    required String transferId,
    required String expectedSha256,
    required String fileName,
    String? mimeType,
  }) async {
    final downloadUrl = Uri.parse("$hubBaseUrl/transfer/$transferId/download");
    final res = await http.get(
      downloadUrl,
      headers: {"Authorization": "Bearer $deviceToken"},
    );

    if (res.statusCode != 200 && res.statusCode != 206) {
      throw Exception("Failed to download file: ${res.statusCode}");
    }

    final downloadedBytes = res.bodyBytes;
    final calcHash = sha256.convert(downloadedBytes).toString();

    // Verify hash on receipt
    if (calcHash.toLowerCase() != expectedSha256.toLowerCase()) {
      throw Exception("Integrity check failed: SHA-256 mismatch!");
    }

    final derivedMime = _deriveMime(fileName);
    final rawMime = (mimeType ?? '').trim();
    final resolvedMime =
        (rawMime.isEmpty || rawMime == 'application/octet-stream')
            ? derivedMime
            : rawMime;
    File destFile;

    if (nativeSaveOverride != null) {
      final savedPath =
          await nativeSaveOverride!(fileName, resolvedMime, downloadedBytes);
      destFile = File(savedPath);
    } else if (!kIsWeb &&
        Platform.isAndroid &&
        downloadDirectory == defaultDownloadDirectory) {
      final savedPath =
          await _nativeChannel.invokeMethod<String>('saveDownloadedFile', {
        'file_name': fileName,
        'mime': resolvedMime,
        'bytes': downloadedBytes,
      });
      if (savedPath == null || savedPath.isEmpty) {
        throw Exception("Could not save downloaded file on Android");
      }
      destFile = File(savedPath);
    } else {
      final dir = Directory(downloadDirectory);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      destFile = _resolveUniqueFile(dir, fileName);
      await destFile.writeAsBytes(downloadedBytes);
    }

    // Send delivery acknowledgement
    final ackUrl = Uri.parse("$hubBaseUrl/transfer/$transferId/ack");
    await http.post(ackUrl, headers: {"Authorization": "Bearer $deviceToken"});

    return destFile;
  }
}
