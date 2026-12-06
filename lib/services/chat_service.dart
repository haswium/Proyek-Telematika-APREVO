import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart'; //tambah

class ChatService {
  final String baseUrl;
  final String accessToken;

  ChatService({required this.baseUrl, required this.accessToken});

  // Chat berbasis teks
  Future<String> sendTextMessage(String materialId, String question) async {
    final url = Uri.parse('$baseUrl/student/materials/$materialId/chat-text');
    
    debugPrint('>>> Mengirim request ke: $url'); // ← Tambahkan ini
    debugPrint('>>> Token: ${accessToken.substring(0, 20)}...'); // ← Tambahkan ini
    
    try {
      final response = await http.post(
        url,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'question_text': question,
        }),
      );

      debugPrint('>>> Response status: ${response.statusCode}'); // ← Tambahkan ini
      debugPrint('>>> Response body: ${response.body}'); // ← Tambahkan ini

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['answer'];
      } else {
        throw Exception('Gagal mengirim pesan: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('>>> ERROR: $e'); // ← Tambahkan ini
      rethrow;
    }
  }

  // Chat berbasis suara
  Future<String> sendVoiceMessage(String materialId, File audioFile) async {
    final url = Uri.parse('$baseUrl/student/materials/$materialId/chat-voice');
    
    // Baca file audio sebagai bytes
    final audioBytes = await audioFile.readAsBytes();
    
    // Buat multipart request
    final request = http.MultipartRequest('POST', url)
      ..headers['Authorization'] = 'Bearer $accessToken'
      ..files.add(http.MultipartFile.fromBytes(
        'audio',
        audioBytes,
        filename: 'recording.webm',
      ));

    final response = await request.send();

    if (response.statusCode == 200) {
      final responseBody = await response.stream.bytesToString();
      final data = jsonDecode(responseBody);
      return data['answer'];
    } else {
      throw Exception('Gagal mengirim pesan suara: ${response.statusCode}');
    }
  }
}