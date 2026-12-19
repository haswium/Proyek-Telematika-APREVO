import 'package:flutter/widgets.dart';

/// Menandai elemen yang bisa disorot tur Odi, dengan nama dari `OdiTargets`.
/// Tidak mengubah tampilan atau semantics anaknya.
///
/// Elemen mendaftar sendiri saat dibangun dan keluar saat dibuang, jadi tidak
/// perlu `GlobalKey` bersama yang bisa bentrok kalau layar dibangun dua kali.
class OdiTarget extends StatefulWidget {
  const OdiTarget({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  static final Map<String, _OdiTargetState> _live = {};

  /// Konteks elemen [id] yang sedang tampil, atau `null`.
  static BuildContext? contextOf(String id) {
    final state = _live[id];
    if (state == null || !state.mounted) return null;
    return state.context;
  }

  /// Kotak elemen [id] di koordinat [ancestor], atau `null` kalau elemen
  /// tidak ada atau belum ditata.
  static Rect? rectOf(String id, RenderBox ancestor) {
    final box = contextOf(id)?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    if (!ancestor.attached) return null;
    final topLeft = box.localToGlobal(Offset.zero, ancestor: ancestor);
    return topLeft & box.size;
  }

  @override
  State<OdiTarget> createState() => _OdiTargetState();
}

class _OdiTargetState extends State<OdiTarget> {
  @override
  void initState() {
    super.initState();
    OdiTarget._live[widget.id] = this;
  }

  @override
  void didUpdateWidget(OdiTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      if (identical(OdiTarget._live[oldWidget.id], this)) {
        OdiTarget._live.remove(oldWidget.id);
      }
      OdiTarget._live[widget.id] = this;
    }
  }

  @override
  void dispose() {
    if (identical(OdiTarget._live[widget.id], this)) {
      OdiTarget._live.remove(widget.id);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
