import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'shield_widgets.dart';
import 'native/shield_engine.dart';
import 'state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Overlapping app icons, like a stack of avatars, with a "+N" chip when
/// there are more than [max].
class AppStack extends StatelessWidget {
  const AppStack({super.key, required this.apps, this.size = 30, this.max = 4, this.ring = Colors.white});
  final List<BlockApp> apps;
  final double size;
  final int max;
  final Color ring;

  @override
  Widget build(BuildContext context) {
    final shown = apps.take(apps.length > max ? max - 1 : max).toList();
    final extra = apps.length - shown.length;
    final step = size * 0.68;
    final count = shown.length + (extra > 0 ? 1 : 0);
    final width = count == 0 ? 0.0 : size + step * (count - 1) + 4;
    // Real app icons: the whole row is one native view. Separate icons would
    // each have Flutter's ring painted over the previous one, and anything
    // Flutter paints over a native view costs an extra layer every frame.
    final route = ModalRoute.of(context);
    if (shown.isNotEmpty &&
        shown.every((a) => a.token != null) &&
        ShieldEngine.i.supported &&
        (route == null || route.isCurrent)) {
      return AnimatedSize(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: width,
          height: size + 4,
          child: IgnorePointer(
            child: UiKitView(
              key: ValueKey('stack-${shown.map((a) => a.token.hashCode).join(',')}-$extra-$size-${ring.toARGB32()}'),
              viewType: 'oruv/token_stack',
              creationParams: {
                'tokens': [for (final a in shown) a.token],
                'categories': [for (final a in shown) a.isCategory],
                'size': size,
                'step': step,
                'ring': ring.toARGB32(),
                'extra': extra,
              },
              creationParamsCodec: const StandardMessageCodec(),
            ),
          ),
        ),
      );
    }
    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: width,
        height: size + 4,
        child: Stack(children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: i * step,
              child: Container(
                key: ValueKey(shown[i].id),
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: ring,
                  borderRadius: BorderRadius.circular(size * 0.3),
                ),
                child: AppTile(app: shown[i], size: size),
              ),
            ),
          if (extra > 0)
            Positioned(
              left: shown.length * step,
              child: Container(
                width: size + 4,
                height: size + 4,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFE9EEF5),
                  borderRadius: BorderRadius.circular(size * 0.3),
                  border: Border.all(color: ring, width: 2),
                ),
                child: Text('+$extra', style: oText(size * 0.38, c: OC.inkSoft, w: FontWeight.w900)),
              ),
            ),
        ]),
      ),
    );
  }
}

String appSummary(List<BlockApp> apps) {
  if (apps.isEmpty) return 'Nothing yet';
  if (apps.any((a) => a.token != null)) {
    final cats = apps.where((a) => a.isCategory).length;
    final n = apps.length - cats;
    return [
      if (n > 0) '$n ${n == 1 ? 'app' : 'apps'}',
      if (cats > 0) '$cats ${cats == 1 ? 'category' : 'categories'}',
    ].join(' · ');
  }
  if (apps.length <= 2) return apps.map((a) => a.name).join(' & ');
  return '${apps[0].name}, ${apps[1].name} +${apps.length - 2} more';
}

/// Pick apps to block. Returns the new list, or null if dismissed.
/// Apps in [locked] are shown as selected and can't be removed.
///
/// On the phone this opens Apple's picker for [shieldId] and saves the
/// choice to that shield right away.
Future<List<BlockApp>?> showAppPicker(
  BuildContext context, {
  required List<BlockApp> initial,
  String title = 'Choose apps',
  Set<String> locked = const {},
  String? lockedNote,
  String cta = 'Save',
  String? shieldId,
}) async {
  if (OruvState.i.live && ShieldEngine.i.supported) {
    final sel = await ShieldEngine.i.pickApps(
      shieldId ?? OruvState.i.quick.id,
      title: title,
      keepExisting: locked.isNotEmpty,
      note: locked.isEmpty ? null : (lockedNote ?? 'Strict shield is on: you can add apps, but not remove them.'),
    );
    return sel == null ? null : BlockApp.fromSelection(sel);
  }
  if (!context.mounted) return null;
  return showModalBottomSheet<List<BlockApp>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (_) => _AppPicker(
      initial: initial,
      title: title,
      locked: locked,
      lockedNote: lockedNote,
      cta: cta,
    ),
  );
}

class _AppPicker extends StatefulWidget {
  const _AppPicker({
    required this.initial,
    required this.title,
    required this.locked,
    required this.lockedNote,
    required this.cta,
  });
  final List<BlockApp> initial;
  final String title;
  final Set<String> locked;
  final String? lockedNote;
  final String cta;

  @override
  State<_AppPicker> createState() => _AppPickerState();
}

class _AppPickerState extends State<_AppPicker> {
  late final Set<String> _sel = {for (final a in widget.initial) a.id, ...widget.locked};
  String _cat = 'All';
  String _q = '';

  void _toggle(BlockApp a) {
    if (widget.locked.contains(a.id)) {
      HapticFeedback.heavyImpact();
      _nudge();
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _sel.contains(a.id) ? _sel.remove(a.id) : _sel.add(a.id));
  }

  // Shakes the strict-mode note when someone tries to remove a locked app.
  final _shake = GlobalKey<_ShakeState>();
  void _nudge() => _shake.currentState?.shake();

  void _toggleCat(String cat, List<BlockApp> apps) {
    final allOn = apps.every((a) => _sel.contains(a.id));
    HapticFeedback.selectionClick();
    setState(() {
      for (final a in apps) {
        if (allOn) {
          if (!widget.locked.contains(a.id)) _sel.remove(a.id);
        } else {
          _sel.add(a.id);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final selected = Apps.sorted(_sel);
    final cats = _cat == 'All' ? Apps.cats : [_cat];
    final q = _q.trim().toLowerCase();

    return Container(
      height: mq.size.height * 0.88,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: Column(children: [
        const SizedBox(height: 10),
        const _Handle(),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 16, 0),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.title, style: oText(22)),
                RollText(
                  selected.isEmpty ? 'Nothing selected' : '${selected.length} selected',
                  alignment: Alignment.centerLeft,
                  style: oText(13, c: OC.muted, w: FontWeight.w700),
                ),
              ]),
            ),
            CircleIconButton(icon: Icons.close_rounded, size: 32, onTap: () => Navigator.pop(context)),
          ]),
        ),
        // Selected apps, tap to remove.
        AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          child: selected.isEmpty
              ? const SizedBox(width: double.infinity, height: 10)
              : SizedBox(
                  height: 72,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                    children: [
                      for (final a in selected)
                        Padding(
                          key: ValueKey(a.id),
                          padding: const EdgeInsets.only(right: 12),
                          child: Enter(
                            scale: 0.4,
                            curve: Curves.elasticOut,
                            duration: const Duration(milliseconds: 600),
                            child: Pressable(
                              onTap: () => _toggle(a),
                              child: SizedBox(
                                width: 46,
                                height: 50,
                                child: Stack(clipBehavior: Clip.none, children: [
                                  AppTile(app: a, size: 44),
                                  Positioned(
                                    right: -4,
                                    top: -4,
                                    child: Container(
                                      width: 18,
                                      height: 18,
                                      decoration: BoxDecoration(
                                        color: widget.locked.contains(a.id) ? OC.ink : const Color(0xFF8A96A8),
                                        shape: BoxShape.circle,
                                        border: Border.all(color: Colors.white, width: 2),
                                      ),
                                      child: Icon(
                                        widget.locked.contains(a.id) ? Icons.lock_rounded : Icons.close_rounded,
                                        size: 10,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ]),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
        if (widget.lockedNote != null)
          _Shake(
            key: _shake,
            child: Container(
              margin: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF5FF),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(children: [
                const Icon(Icons.shield_rounded, size: 16, color: OC.blue),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(widget.lockedNote!,
                      style: oText(12, c: OC.inkSoft, w: FontWeight.w700, h: 1.3)),
                ),
              ]),
            ),
          ),
        // Search.
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: OC.field, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              const Icon(Icons.search_rounded, size: 20, color: OC.muted),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _q = v),
                  style: oText(14, w: FontWeight.w700),
                  cursorColor: OC.blue,
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: 'Search apps',
                    hintStyle: oText(14, c: OC.muted, w: FontWeight.w700),
                  ),
                ),
              ),
            ]),
          ),
        ),
        // Category filter.
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
            children: [
              for (final c in ['All', ...Apps.cats])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Pressable(
                    onTap: () => setState(() => _cat = c),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _cat == c ? OC.ink : Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: _cat == c ? OC.ink : const Color(0xFFDCE4EE), width: 1.5),
                      ),
                      child: Text(c,
                          style: oText(13, c: _cat == c ? Colors.white : OC.inkSoft, w: FontWeight.w800)),
                    ),
                  ),
                ),
            ],
          ),
        ),
        // App list.
        Expanded(
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            children: [
              for (final cat in cats)
                ...() {
                  final apps = [
                    for (final a in Apps.all)
                      if (a.cat == cat && (q.isEmpty || a.name.toLowerCase().contains(q))) a
                  ];
                  if (apps.isEmpty) return <Widget>[];
                  final allOn = apps.every((a) => _sel.contains(a.id));
                  return [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 14, 0, 6),
                      child: Row(children: [
                        Expanded(
                          child: Text(cat,
                              style: oText(13, c: OC.inkSoft, w: FontWeight.w800)),
                        ),
                        Pressable(
                          onTap: () => _toggleCat(cat, apps),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(allOn ? 'Clear' : 'Select all',
                                style: oText(12.5, c: OC.blue, w: FontWeight.w800)),
                          ),
                        ),
                      ]),
                    ),
                    for (final a in apps)
                      _AppRow(
                        app: a,
                        on: _sel.contains(a.id),
                        locked: widget.locked.contains(a.id),
                        onTap: () => _toggle(a),
                      ),
                  ];
                }(),
              if (q.isNotEmpty &&
                  !Apps.all.any((a) => cats.contains(a.cat) && a.name.toLowerCase().contains(q)))
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: Center(
                    child: Text('No apps match “$_q”', style: oText(14, c: OC.muted, w: FontWeight.w700)),
                  ),
                ),
            ],
          ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(20, 10, 20, 14 + mq.padding.bottom),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 12, offset: const Offset(0, -4))],
          ),
          child: PillButton(
            label: selected.isEmpty ? 'Pick at least one app' : '${widget.cta} · ${selected.length} apps',
            color: OC.blue,
            width: double.infinity,
            onTap: selected.isEmpty ? null : () => Navigator.pop(context, selected),
          ),
        ),
      ]),
    );
  }
}

class _AppRow extends StatelessWidget {
  const _AppRow({required this.app, required this.on, required this.locked, required this.onTap});
  final BlockApp app;
  final bool on;
  final bool locked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      scale: 0.98,
      haptic: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: on ? const Color(0xFFF1F7FF) : Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(children: [
          AppTile(app: app, size: 40),
          const SizedBox(width: 12),
          Expanded(child: Text(app.name, style: oText(15, w: FontWeight.w800))),
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutBack,
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: on ? (locked ? OC.ink : OC.blue) : Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: on ? Colors.transparent : const Color(0xFFCFD8E3), width: 2),
            ),
            child: AnimatedScale(
              scale: on ? 1 : 0,
              duration: const Duration(milliseconds: 300),
              curve: Curves.elasticOut,
              child: Icon(locked ? Icons.lock_rounded : Icons.check_rounded, size: 15, color: Colors.white),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Handle extends StatelessWidget {
  const _Handle();
  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 5,
        decoration: BoxDecoration(color: const Color(0xFFDDE3EA), borderRadius: BorderRadius.circular(3)),
      );
}

class _Shake extends StatefulWidget {
  const _Shake({super.key, required this.child});
  final Widget child;
  @override
  State<_Shake> createState() => _ShakeState();
}

class _ShakeState extends State<_Shake> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  void shake() => _c.forward(from: 0);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) => Transform.translate(
          offset: Offset(10 * (1 - _c.value) * math.sin(_c.value * math.pi * 6), 0),
          child: child,
        ),
        child: widget.child,
      );
}
