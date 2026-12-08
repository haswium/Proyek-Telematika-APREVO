/// Chat AI siswa tentang satu materi (`/student/materials/{id}/chat-text`
/// dan `/chat-voice`, lihat `docs/kontrak-api.md`).
library;

class ChatReply {
  const ChatReply({
    required this.answer,
    this.question,
    this.blocked = false,
    this.remainingToday,
  });

  factory ChatReply.fromJson(Map<String, dynamic> json) => ChatReply(
    answer: '${json['answer'] ?? ''}',
    question: json['question'] as String?,
    blocked: json['blocked'] == true,
    remainingToday: (json['remaining_today'] as num?)?.toInt(),
  );

  final String answer;

  /// Pertanyaan yang dipahami AI. Untuk pertanyaan suara, ini transkripnya.
  final String? question;

  /// Jawaban ditahan karena pertanyaannya mirip soal kuis yang masih berjalan.
  final bool blocked;
  final int? remainingToday;
}

/// Satu pesan di riwayat chat.
class ChatMessage {
  const ChatMessage({
    required this.text,
    required this.fromUser,
    this.isVoice = false,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    text: '${json['content'] ?? ''}',
    fromUser: json['role'] != 'assistant',
    isVoice: json['is_voice'] == true,
  );

  final String text;
  final bool fromUser;
  final bool isVoice;
}

/// Riwayat chat siswa untuk satu materi, lama ke baru.
class ChatHistory {
  const ChatHistory({required this.messages, this.remainingToday});

  factory ChatHistory.fromJson(Map<String, dynamic> json) => ChatHistory(
    messages: [
      for (final m in json['messages'] as List? ?? const [])
        ChatMessage.fromJson(m as Map<String, dynamic>),
    ],
    remainingToday: (json['remaining_today'] as num?)?.toInt(),
  );

  final List<ChatMessage> messages;
  final int? remainingToday;
}
