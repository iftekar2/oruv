import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oruv/redesign/challenge_tracking.dart';
import 'package:oruv/redesign/mascot.dart';
import 'package:oruv/redesign/state.dart';

Challenge _c(String id, DateTime day1) => Challenge(
      id: id,
      title: id,
      tagline: '',
      color: Colors.black,
      pose: MascotPose.idle,
      face: MascotFace.happy,
      rule: '',
      why: '',
      steps: const [],
    )
      ..started = true
      ..startedOn = day1;

Shield _sh(int start, int end, {List<int> days = const [1, 2, 3, 4, 5, 6, 7]}) => Shield(
      id: 'x',
      name: 'Wind down',
      color: Colors.blue,
      apps: const [],
      startMinute: start,
      endMinute: end,
      dayList: days,
    );

void main() {
  final d = DateTime(2026, 12, 14); // a Monday
  DateTime at(int day, int h, [int m = 0]) => DateTime(2026, 12, 14 + day, h, m);

  group('Lights Out by 11', () {
    final wind = _sh(22 * 60, 7 * 60);

    test('waits until the window ends', () {
      expect(_c('lights', d).judge(1, wind, at(1, 6, 59)), isNull);
    });

    test('a quiet night counts', () {
      expect(_c('lights', d).judge(1, wind, at(1, 7)), isTrue);
    });

    test('opening an app after 11 misses the day', () {
      final c = _c('lights', d)..marks.add(ChallengeMark('pass', at(0, 23, 40)));
      expect(c.judge(1, wind, at(1, 7)), isFalse);
      // The next night is a fresh start.
      expect(c.judge(2, wind, at(2, 7)), isTrue);
    });

    test('a pass before the window does not count', () {
      final c = _c('lights', d)..marks.add(ChallengeMark('pass', at(0, 21)));
      expect(c.judge(1, wind, at(1, 7)), isTrue);
    });

    test('switching the shield off misses every night until it is back on', () {
      final c = _c('lights', d)
        ..marks.add(ChallengeMark('off', at(0, 20)))
        ..marks.add(ChallengeMark('on', at(2, 12)));
      expect(c.judge(1, wind, at(1, 7)), isFalse);
      expect(c.judge(2, wind, at(2, 7)), isFalse);
      expect(c.judge(3, wind, at(3, 7)), isTrue);
    });

    test('a shield that starts after 11 cannot count', () {
      expect(_c('lights', d).judge(1, _sh(23 * 60 + 30, 7 * 60), at(1, 8)), isFalse);
    });
  });

  group('Phone-free Mornings', () {
    test('judged at 9, with no shield', () {
      final c = _c('mornings', d);
      expect(c.judge(1, null, at(0, 8, 59)), isNull);
      expect(c.judge(1, null, at(0, 9)), isTrue);
    });

    test('counts every day, weekends too', () {
      // Day 6 is Saturday.
      expect(_c('mornings', d).judge(6, null, at(5, 9)), isTrue);
    });

    test('reaching 5 minutes between 7 and 9 misses that morning only', () {
      final c = _c('mornings', d)..marks.add(ChallengeMark('limit', at(0, 8, 10)));
      expect(c.judge(1, null, at(0, 9)), isFalse);
      expect(c.judge(2, null, at(1, 9)), isTrue);
      expect(c.today(null, at(0, 8, 30)).state, DayState.slipped);
    });

    test('opening a blocked app or a shield going off no longer matters', () {
      final c = _c('mornings', d)
        ..marks.addAll([ChallengeMark('pass', at(0, 7, 30)), ChallengeMark('off', at(0, 6))]);
      expect(c.judge(1, null, at(0, 9)), isTrue);
    });

    test('the 9 AM win note goes away after a slip', () {
      final c = _c('mornings', d)..marks.add(ChallengeMark('limit', at(0, 7, 40)));
      final r = c.reminders(null, at(0, 7, 45));
      expect(r.any((x) => x.$1.startsWith('oruv.ch.done.mornings.20261214')), isFalse);
      expect(r.any((x) => x.$1.startsWith('oruv.ch.done.mornings.20261215')), isTrue);
    });
  });

  group('Deep Work Builder', () {
    test('a 50-minute shield before noon counts', () {
      final c = _c('deep', d)..marks.add(ChallengeMark('focus', at(0, 10), at(0, 10, 50)));
      expect(c.judge(1, null, at(0, 12)), isTrue);
    });

    test('only time before noon counts', () {
      final c = _c('deep', d)..marks.add(ChallengeMark('focus', at(0, 11, 30), at(0, 12, 30)));
      expect(c.judge(1, null, at(0, 13)), isFalse);
      expect(c.deepMinutes(null, d, at(0, 13)), 30);
    });

    test('the Workday window counts while it stays on', () {
      final workday = _sh(9 * 60, 17 * 60);
      expect(_c('deep', d).judge(1, workday, at(0, 12)), isTrue);
      final off = _c('deep', d)..marks.add(ChallengeMark('off', at(0, 9, 10)));
      expect(off.judge(1, workday, at(0, 12)), isFalse);
    });

    test('overlapping sessions are not counted twice', () {
      final c = _c('deep', d)
        ..marks.add(ChallengeMark('focus', at(0, 10), at(0, 10, 30)))
        ..marks.add(ChallengeMark('focus', at(0, 10, 10), at(0, 10, 40)));
      expect(c.deepMinutes(null, d, at(0, 12)), 40);
    });
  });

  group('Doomscroll Detox', () {
    test('hitting the cap misses that day only', () {
      final c = _c('detox', d)..marks.add(ChallengeMark('limit', at(0, 20)));
      expect(c.judge(1, null, at(0, 23)), isNull);
      expect(c.judge(1, null, at(1, 0)), isFalse);
      expect(c.judge(2, null, at(2, 0)), isTrue);
    });
  });

  test('reminders are short and skip the past', () {
    final c = _c('lights', d);
    final r = c.reminders(_sh(22 * 60, 7 * 60), at(0, 23));
    expect(r.first.$1, startsWith('oruv.ch.done.lights.'));
    expect(r.every((x) => x.$4.length <= 70), isTrue);
  });
}
