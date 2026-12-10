/// Push-to-Talk Mobile Voice Activation Policy per UX_SPEC.md Section 7.
/// Mobile voice activation is strictly Push-to-Talk + Persistent Foreground Notification
/// ("Tap to Talk"). No always-listening background wake-word loop on mobile.
library;

import 'package:flutter/foundation.dart';

class WakeWordService {
  bool _pushToTalkActive = false;

  bool get isPushToTalkActive => _pushToTalkActive;

  void beginPushToTalk({String source = 'orb'}) {
    _pushToTalkActive = true;
    debugPrint('[VoiceActivation] Push-to-Talk started ($source)');
  }

  void endPushToTalk() {
    _pushToTalkActive = false;
    debugPrint('[VoiceActivation] Push-to-Talk ended');
  }
}
