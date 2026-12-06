import 'dart:io';
import 'package:flutter/material.dart';
import 'package:record/record.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../services/chat_service.dart';
import '../../widgets/chat_bubble.dart';

class MaterialChatScreen extends StatefulWidget {
  final String materialId;
  final String materialTitle;
  final String baseUrl;
  final String accessToken;

  const MaterialChatScreen({
    super.key,
    required this.materialId,
    required this.materialTitle,
    required this.baseUrl,
    required this.accessToken,
  });

  @override
  State<MaterialChatScreen> createState() => _MaterialChatScreenState();
}

class _MaterialChatScreenState extends State<MaterialChatScreen> {
  final List<Map<String, dynamic>> _messages = [];
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  
  final AudioRecorder _recorder = AudioRecorder();
  final FlutterTts _flutterTts = FlutterTts();
  
  bool _isRecording = false;
  bool _isProcessing = false;
  String? _recordingPath;
  
  late ChatService _chatService;

  @override
  void initState() {
    super.initState();
    _chatService = ChatService(
      baseUrl: widget.baseUrl,
      accessToken: widget.accessToken,
    );
    _initTTS();
    _requestPermissions();
  }

  Future<void> _initTTS() async {
    await _flutterTts.setLanguage('id-ID');
    await _flutterTts.setSpeechRate(0.5);
    await _flutterTts.setVolume(1.0);
    await _flutterTts.setPitch(1.0);
  }

  Future<void> _requestPermissions() async {
    await Permission.microphone.request();
  }

  Future<void> _startRecording() async {
    try {
      if (await _recorder.hasPermission()) {
        final dir = await getTemporaryDirectory();
        _recordingPath = '${dir.path}/recording_${DateTime.now().millisecondsSinceEpoch}.webm';
        
        await _recorder.start(
          const RecordConfig(
            encoder: AudioEncoder.wav,
            sampleRate: 44100,
            numChannels: 1,
          ),
          path: _recordingPath!,
        );
        
        setState(() {
          _isRecording = true;
        });
        
        // Feedback audio
        await _flutterTts.speak('Merekam');
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memulai rekaman: $e')),
      );
    }
  }

  Future<void> _stopRecordingAndSend() async {
    try {
      await _recorder.stop();
      
      setState(() {
        _isRecording = false;
      });
      
      if (_recordingPath != null) {
        final audioFile = File(_recordingPath!);
        if (await audioFile.exists()) {
          await _sendVoiceMessage(audioFile);
        }
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menghentikan rekaman: $e')),
      );
    }
  }

  Future<void> _sendTextMessage() async {
    final question = _textController.text.trim();
    if (question.isEmpty) return;
    
    setState(() {
      _messages.add({
        'message': question,
        'isUser': true,
        'isLoading': false,
      });
      _isProcessing = true;
    });
    
    _textController.clear();
    _scrollToBottom();
    
    try {
      final answer = await _chatService.sendTextMessage(widget.materialId, question);
      
      setState(() {
        _messages.add({
          'message': answer,
          'isUser': false,
          'isLoading': false,
        });
        _isProcessing = false;
      });
      
      // Bacakan jawaban
      await _flutterTts.speak(answer);
    } catch (e) {
      setState(() {
        _messages.add({
          'message': 'Maaf, terjadi kesalahan. Silakan coba lagi.',
          'isUser': false,
          'isLoading': false,
        });
        _isProcessing = false;
      });
      
      await _flutterTts.speak('Maaf, terjadi kesalahan. Silakan coba lagi.');
    }
    
    _scrollToBottom();
  }

  Future<void> _sendVoiceMessage(File audioFile) async {
    setState(() {
      _messages.add({
        'message': '[Pesan suara]',
        'isUser': true,
        'isLoading': false,
      });
      _isProcessing = true;
    });
    
    _scrollToBottom();
    
    try {
      final answer = await _chatService.sendVoiceMessage(widget.materialId, audioFile);
      
      setState(() {
        _messages.add({
          'message': answer,
          'isUser': false,
          'isLoading': false,
        });
        _isProcessing = false;
      });
      
      // Bacakan jawaban
      await _flutterTts.speak(answer);
      
      // Hapus file sementara
      await audioFile.delete();
    } catch (e) {
      setState(() {
        _messages.add({
          'message': 'Maaf, terjadi kesalahan. Silakan coba lagi.',
          'isUser': false,
          'isLoading': false,
        });
        _isProcessing = false;
      });
      
      await _flutterTts.speak('Maaf, terjadi kesalahan. Silakan coba lagi.');
    }
    
    _scrollToBottom();
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    _recorder.dispose();
    _flutterTts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          label: 'Chat tentang ${widget.materialTitle}',
          child: Text(widget.materialTitle),
        ),
      ),
      body: Column(
        children: [
          // Daftar pesan
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final msg = _messages[index];
                return ChatBubble(
                  message: msg['message'],
                  isUser: msg['isUser'],
                  isLoading: msg['isLoading'] ?? false,
                );
              },
            ),
          ),
          
          // Indikator sedang memproses
          if (_isProcessing)
            const Padding(
              padding: EdgeInsets.all(8.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Text('AI sedang berpikir...'),
                ],
              ),
            ),
          
          // Input area
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.grey[100],
              border: Border(top: BorderSide(color: Colors.grey[300]!)),
            ),
            child: Row(
              children: [
                // Tombol mikrofon
                Semantics(
                  button: true,
                  label: _isRecording ? 'Berhenti merekam' : 'Mulai merekam',
                  child: IconButton(
                    icon: Icon(
                      _isRecording ? Icons.stop : Icons.mic,
                      color: _isRecording ? Colors.red : Colors.blue,
                      size: 32,
                    ),
                    onPressed: _isProcessing
                        ? null
                        : (_isRecording ? _stopRecordingAndSend : _startRecording),
                  ),
                ),
                
                // Input teks
                Expanded(
                  child: TextField(
                    controller: _textController,
                    decoration: const InputDecoration(
                      hintText: 'Ketik pertanyaan...',
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                    enabled: !_isProcessing && !_isRecording,
                    onSubmitted: (_) => _sendTextMessage(),
                  ),
                ),
                
                // Tombol kirim
                Semantics(
                  button: true,
                  label: 'Kirim pesan',
                  child: IconButton(
                    icon: const Icon(Icons.send, color: Colors.blue, size: 32),
                    onPressed: _isProcessing || _isRecording ? null : _sendTextMessage,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}