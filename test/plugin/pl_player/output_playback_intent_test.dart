import 'package:PiliPlus/plugin/pl_player/utils/output_playback_intent.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late OutputPlaybackIntent intent;
  setUp(() => intent = OutputPlaybackIntent());

  test('playing survives both output switches', () {
    for (var i = 0; i < 2; i++) {
      intent.begin(playing: true);
      expect(intent.wantsPlay, isTrue);
      intent.end();
      expect(intent.switching, isFalse);
      expect(intent.pausedByApp, isFalse);
    }
  });

  test('panel pause before the native playing event wins on return', () {
    intent
      ..begin(playing: true)
      ..requestPause();
    expect(intent.wantsPlay, isFalse);
    intent
      ..end()
      ..begin(playing: true);
    expect(intent.wantsPlay, isFalse);
    expect(intent.pausedForBackground, isFalse);
  });

  test('a play request while reopening is preserved', () {
    intent
      ..requestPause()
      ..begin(playing: false);
    expect(intent.wantsPlay, isFalse);
    intent.requestPlay();
    expect(intent.wantsPlay, isTrue);
    expect(intent.pausedByApp, isFalse);
  });

  test('background pause can be undone when PiP starts', () {
    intent
      ..requestPause(forBackground: true)
      ..begin(playing: false);
    expect(intent.pausedForBackground, isTrue);
    intent.requestPlay();
    expect(intent.pausedForBackground, isFalse);
    expect(intent.wantsPlay, isTrue);
  });

  test('explicit pause overrides background resumption', () {
    intent
      ..begin(playing: true)
      ..requestPause(forBackground: true)
      ..requestPause();
    expect(intent.pausedForBackground, isFalse);
    expect(intent.wantsPlay, isFalse);
  });

  test('completion during a switch cancels resumption', () {
    intent
      ..begin(playing: true)
      ..clearRequests();
    expect(intent.wantsPlay, isFalse);
    expect(intent.pausedForBackground, isFalse);
  });

  test('PiP can start before play has reached the native player', () {
    intent
      ..requestPause(forBackground: true)
      ..requestPlay()
      ..begin(playing: false);
    expect(intent.wantsPlay, isTrue);
    expect(intent.deferredPlay, isFalse);
  });

  test('a new source cannot inherit a lifecycle resume or play request', () {
    intent
      ..requestPause(forBackground: true)
      ..clearRequests();
    expect(intent.pausedForBackground, isFalse);
    intent
      ..requestPlay()
      ..clearRequests()
      ..begin(playing: false);
    expect(intent.wantsPlay, isFalse);
  });

  test('play following a queued pause must run even before state changes', () {
    intent
      ..begin(playing: true)
      ..requestPause()
      ..requestPlay();
    expect(intent.deferredPlay, isTrue);
    intent.end();
    expect(intent.deferredPlay, isFalse);
  });
}
