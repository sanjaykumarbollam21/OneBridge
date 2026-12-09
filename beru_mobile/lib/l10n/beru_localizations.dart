class BeruStrings {
  final String localeCode;

  const BeruStrings(this.localeCode);

  bool get isHindi => localeCode == 'hi';

  String get appTitle => isHindi ? 'बेरू असिस्टेंट' : 'Beru Assistant';
  String get statusConnected => isHindi ? 'कनेक्टेड' : 'Connected';
  String get statusDisconnected => isHindi ? 'डिस्कनेक्टेड' : 'Disconnected';
  String get statusOffline => isHindi ? 'ऑफ़लाइन' : 'Offline';
  String get voiceTapToTalk => isHindi ? 'बात करने के लिए टैप करें' : 'Tap to talk';
  String get voiceListening => isHindi ? 'सुन रहा हूँ...' : 'Listening...';
  String get voiceThinking => isHindi ? 'सोच रहा हूँ...' : 'Thinking...';
  String get voiceError => isHindi ? 'निर्देश प्रोसेस नहीं हो सका' : 'Could not process command';
  String get cmdPlaceholder => isHindi ? 'कोई निर्देश लिखें या प्रश्न पूछें...' : 'Type a command or ask a question...';
  String get actionConfirm => isHindi ? 'पुष्टि करें' : 'Confirm';
  String get actionCancel => isHindi ? 'रद्द करें' : 'Cancel';
  String get actionUndo => isHindi ? 'वापस लें' : 'Undo';
  String get actionRetry => isHindi ? 'पुनः प्रयास करें' : 'Retry';
  String get actionAnswer => isHindi ? 'उत्तर दें' : 'Answer';
  String get actionDecline => isHindi ? 'अस्वीकार करें' : 'Decline';
  String get actionSendSms => isHindi ? 'एसएमएस भेजें' : 'Send SMS';
  String get callIncoming => isHindi ? 'इनकमिंग कॉल' : 'Incoming Call';
  String get notifReplyPlaceholder => isHindi ? 'उत्तर लिखें...' : 'Type reply...';
  String get settingsPersonalization => isHindi ? 'वैयक्तिकरण और मेमोरी' : 'Personalization & Memory';
  String get settingsDeleteEverything => isHindi ? 'सब कुछ हटाएँ' : 'Delete Everything';
  String get hubUnreachableTitle => isHindi ? 'हब से संपर्क नहीं हो सका' : 'Hub Unreachable';

  String smsConfirmPrompt(String contact, String last4, String message) {
    if (isHindi) {
      return 'क्या आप $contact (अंतिम $last4) को "$message" एसएमएस भेजना चाहते हैं?';
    }
    return 'Send SMS to $contact (ending in $last4) saying: "$message"?';
  }

  String hubUnreachableDesc(String url) {
    if (isHindi) {
      return '$url पर हब से कनेक्ट नहीं हो सका। कृपया वाई-फ़ाई और फ़ायरवॉल जाँचें।';
    }
    return 'Cannot connect to Hub at $url. Verify Wi-Fi network and firewall settings.';
  }
}
