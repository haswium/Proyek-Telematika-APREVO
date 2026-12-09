import 'package:flutter/material.dart';

import '../../data/app_store.dart';
import '../../data/chat_tab.dart';
import '../../models/models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/load_view.dart';
import '../../widgets/mascot.dart';
import '../../widgets/nav_bar.dart';
import '../../widgets/playful.dart';
import '../guide_screen.dart';
import '../profile_tab.dart';
import '../../services/pronunciation.dart';
import 'chat_tab_screen.dart';
import 'join_screen.dart';

/// Kerangka siswa dengan menu bawah: Belajar, Tanya AI, Progres, Profil.
///
/// Di Figma ada tab "Games". Tab itu tidak ada di sini karena pre-test dan
/// post-test dibuka dari dalam materinya.
///
/// Tab Tanya AI baru dibangun saat pertama dibuka, supaya materi terakhir
/// yang dibaca saat itu yang terpilih. Permintaan dari [chatTab] (tombol
/// "Tanya AI tentang materi ini") menutup layar di atas kerangka ini lalu
/// pindah ke tab Tanya AI.
class StudentShell extends StatefulWidget {
  const StudentShell({super.key, required this.studentName});

  final String studentName;

  @override
  State<StudentShell> createState() => _StudentShellState();
}

/// Urutan tab siswa.
const int kStudentChatTab = 1;

class _StudentShellState extends State<StudentShell> {
  int _index = 0;
  bool _chatBuilt = false;

  void _select(int index) {
    setState(() {
      _index = index;
      if (index == kStudentChatTab) _chatBuilt = true;
    });
    if (index == kStudentChatTab) chatTab.visits.value++;
  }

  void _onChatRequest() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null) {
      Navigator.of(context).popUntil((r) => r == route);
    }
    _select(kStudentChatTab);
  }

  @override
  void dispose() {
    chatTab.removeListener(_onChatRequest);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    chatTab.addListener(_onChatRequest);
    // Tawarkan panduan saat pertama kali sampai di beranda, setelah transisi
    // layar selesai supaya judul dialog yang dibacakan TalkBack.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      final animation = route?.animation;
      if (animation == null || animation.isCompleted) {
        offerGuideOnce(context);
        return;
      }
      late final AnimationStatusListener listener;
      listener = (status) {
        if (!status.isCompleted) return;
        animation.removeStatusListener(listener);
        if (mounted) offerGuideOnce(context);
      };
      animation.addStatusListener(listener);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgBottom,
      body: IndexedStack(
        index: _index,
        children: [
          StudentHomeScreen(studentName: widget.studentName),
          _chatBuilt ? const ChatTabScreen() : const SizedBox.shrink(),
          StudentProgressTab(studentName: widget.studentName),
          const ProfileTab(),
        ],
      ),
      bottomNavigationBar: AprevoNavBar(
        index: _index,
        onChanged: _select,
        items: const [
          NavItem(
            label: 'Belajar',
            icon: Icons.headphones_outlined,
            selectedIcon: Icons.headphones,
          ),
          NavItem(
            label: 'Tanya AI',
            icon: Icons.chat_bubble_outline,
            selectedIcon: Icons.chat_bubble,
          ),
          NavItem(
            label: 'Progres',
            icon: Icons.star_outline_rounded,
            selectedIcon: Icons.star_rounded,
          ),
          NavItem(
            label: 'Profil',
            icon: Icons.account_circle_outlined,
            selectedIcon: Icons.account_circle,
          ),
        ],
      ),
    );
  }
}

/// Tab Progres: bintang yang sudah dikumpulkan siswa di tiap materi,
/// dikelompokkan per kelas.
class StudentProgressTab extends StatelessWidget {
  const StudentProgressTab({super.key, required this.studentName});

  final String studentName;

  @override
  Widget build(BuildContext context) {
    return PurpleScaffold(
      appBar: aprevoAppBar('Progres'),
      body: SafeArea(
        child: LoadView<List<(Subject, List<LessonMaterial>)>>(
          loadingMessage: 'Memuat progres belajarmu.',
          load: store.studentProgress,
          builder: (context, groups, _) {
            final summary = ProgressSummary([
              for (final (_, materials) in groups) ...materials,
            ]);
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                MascotBubble(
                  mood: summary.stars > 0 ? MascotMood.cheer : MascotMood.happy,
                  text: groups.isEmpty
                      ? 'Belum ada kelas. Buka tab Belajar dan '
                            'masukkan kode dari gurumu.'
                      : summary.sentence,
                ),
                const SizedBox(height: 8),
                for (final (subject, materials) in groups) ...[
                  SectionTitle(subject.name),
                  if (materials.isEmpty)
                    const EmptyState(message: 'Belum ada materi.'),
                  for (final m in materials)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _ProgressCard(material: m),
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.material});

  final LessonMaterial material;

  String _line(String label, Attempt? attempt) => attempt == null
      ? '$label belum dikerjakan'
      : '$label: benar ${attempt.score} dari ${attempt.total}';

  String get _status {
    final m = material;
    final source = m.starSource;
    if (m.finished) return 'Selesai. ${m.stars} dari 3 bintang dari post-test';
    if (source == TestKind.pre) {
      return 'Belum selesai, kerjakan post-test. '
          '${m.stars} dari 3 bintang dari pre-test';
    }
    return 'Belum dimulai. 0 dari 3 bintang';
  }

  @override
  Widget build(BuildContext context) {
    final m = material;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              m.title,
              semanticsLabel: readAloudLabel(m.title),
              style: AppType.titleLarge,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _line('Pre-test', m.quiz(TestKind.pre)?.latestAttempt),
            style: AppType.bodyMedium,
          ),
          Text(
            _line('Post-test', m.quiz(TestKind.post)?.latestAttempt),
            style: AppType.bodyMedium,
          ),
          const SizedBox(height: 6),
          Text(_status, style: AppType.bodyMedium),
          const SizedBox(height: 10),
          // Jumlah bintang sudah dibacakan di kalimat status.
          ExcludeSemantics(child: StarRow(stars: m.stars, size: 40)),
        ],
      ),
    );
  }
}
