enum _Request { none, play, pause, backgroundPause }

/// 切换输出时，mpv 可能暂时停止播放，重开媒体还会发送一次 playing=false。
/// 只让应用的播放、暂停和播放完成改变本次切换结束时应有的状态。
class OutputPlaybackIntent {
  bool? _playAfterSwitch;
  bool get switching => _playAfterSwitch != null;
  bool get wantsPlay => _playAfterSwitch == true;
  _Request _request = .none;
  bool get pausedForBackground => _request == .backgroundPause;
  bool get pausedByApp => _request == .pause || pausedForBackground;
  bool _deferredPlay = false;
  bool get deferredPlay => _deferredPlay;

  void begin({required bool playing}) {
    // play() 可能刚刚发出，也可能已在进入 PiP 的生命周期回调前被系统暂停。
    _playAfterSwitch = (playing || _request == .play) && !pausedByApp;
  }

  void requestPlay() {
    _request = .play;
    if (switching) _deferredPlay = _playAfterSwitch = true;
  }

  void requestPause({bool forBackground = false}) {
    _request = forBackground ? .backgroundPause : .pause;
    _deferredPlay = false;
    if (switching) _playAfterSwitch = false;
  }

  /// 换源、播放失败或完成时，不把旧片源的续播请求带到下一次切换。
  void clearRequests() {
    _request = pausedByApp ? .pause : .none;
    _deferredPlay = false;
    if (switching) _playAfterSwitch = false;
  }

  void end() {
    _playAfterSwitch = null;
    _deferredPlay = false;
  }
}
