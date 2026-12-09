// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_l10n.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppL10nEn extends AppL10n {
  AppL10nEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'ZT Assist';

  @override
  String get cancel => 'Cancel';

  @override
  String get close => 'Close';

  @override
  String get copy => 'Copy';

  @override
  String get copied => 'Copied';

  @override
  String get delete => 'Delete';

  @override
  String get save => 'Save';

  @override
  String get settings => 'Settings';

  @override
  String get chatNew => 'New chat';

  @override
  String get chatHint => 'Ask anything';

  @override
  String get chatSend => 'Send';

  @override
  String get chatStop => 'Stop';

  @override
  String get chatStopped => 'Stopped before the end';

  @override
  String get chatLoadingModel =>
      'Loading the model. The first answer takes a few seconds longer.';

  @override
  String get chatThinking => 'Thinking…';

  @override
  String get chatEmptyTitle => 'How can I help?';

  @override
  String get chatEmptyHint =>
      'Answers are written on this phone, without a server. Nothing you type leaves it.';

  @override
  String get chatDisclaimer =>
      'Answers can be wrong. Check anything important.';

  @override
  String get chatListEmpty =>
      'Your chats will show here. They are encrypted and synced to your other devices.';

  @override
  String get chatUntitled => 'Chat';

  @override
  String get chatRename => 'Rename';

  @override
  String get chatDeleteTitle => 'Delete this chat?';

  @override
  String get chatDeleteBody =>
      'It is deleted from all your devices and cannot be brought back.';

  @override
  String get problemModelMissing =>
      'The model is not on this phone. Download it again or pick the other one.';

  @override
  String get problemLoadFailed =>
      'The model could not be loaded. Close other apps to free memory and try again.';

  @override
  String get problemAnswerFailed =>
      'The answer stopped because of an error. Try again.';

  @override
  String get problemSaveFailed => 'This chat could not be saved.';

  @override
  String get setupTitle => 'Choose your model';

  @override
  String get setupIntro =>
      'ZT Assist answers on this phone, without a server, so what you write never leaves it. For that it downloads a model once. You can switch later in Settings.';

  @override
  String setupLowMemory(String gigabytes) {
    return 'This phone has $gigabytes GB of memory. ZT Assist is made for 8 GB or more, so it may be slow or close by itself here.';
  }

  @override
  String get setupSource =>
      'The models are Gemma 4 by Google, free to use (Apache 2.0 licence). They are downloaded from huggingface.co and checked before use. Use Wi-Fi: the files are large.';

  @override
  String get setupStart => 'Start chatting';

  @override
  String get modelSmall => 'Small model';

  @override
  String get modelLarge => 'Large model';

  @override
  String get modelSmallHint =>
      'Faster, and enough for most everyday questions.';

  @override
  String get modelLargeHint =>
      'Better answers, but slower. For phones with 12 GB of memory or more.';

  @override
  String get modelRecommended => 'Suits this phone';

  @override
  String modelDetails(String name, String gigabytes) {
    return '$name, $gigabytes GB';
  }

  @override
  String get modelDownload => 'Download';

  @override
  String get modelTryAgain => 'Try again';

  @override
  String modelDownloading(String done, String total) {
    return 'Downloading: $done of $total GB';
  }

  @override
  String get modelChecking => 'Checking the file…';

  @override
  String get modelOnPhone => 'On this phone';

  @override
  String get modelDownloadFailed =>
      'The download did not finish. It continues where it stopped.';

  @override
  String get modelInUse => 'The model is in use. Close the phone test first.';

  @override
  String modelNoSpace(String gigabytes) {
    return 'Not enough free space: only $gigabytes GB is free.';
  }

  @override
  String get modelDeleteTitle => 'Delete this model?';

  @override
  String modelDeleteBody(String gigabytes) {
    return 'This frees $gigabytes GB. Your chats stay. You can download the model again later.';
  }

  @override
  String get modelsIntro =>
      'The model that writes the answers. Tap one that is on this phone to use it.';

  @override
  String get settingsModel => 'Model';

  @override
  String get settingsModelNone => 'Not chosen yet';

  @override
  String get settingsPhoneTest => 'Phone test';

  @override
  String get settingsPhoneTestHint =>
      'Model speed, typed commands and the \"Hey ZT\" listener. In English.';

  @override
  String get settingsHeyZt => '\"Hey ZT\" listener (test)';

  @override
  String get settingsHeyZtHint =>
      'Tries how well it hears \"Hey ZT\" and what listening costs. The always-on switch comes after this test. In English.';

  @override
  String get actionDo => 'Do it';

  @override
  String get actionCancel => 'Cancel';

  @override
  String actionMissing(String details) {
    return 'Missing: $details. Say it again with them.';
  }

  @override
  String get actionByModel =>
      'Read by the model. Check the details before you tap.';

  @override
  String get actionNotYet =>
      'ZT Assist can\'t answer this one yet. Today it reads ZT Notes, ZT Tasks, ZT Contacts and ZT Browser.';

  @override
  String actionGoesTo(String app) {
    return 'In $app';
  }

  @override
  String actionFinishThere(String app) {
    return '$app opens for you to finish there.';
  }

  @override
  String actionSavesThere(String app) {
    return '$app shows it before saving.';
  }

  @override
  String get chatActing => 'Working…';

  @override
  String get searchTitle => 'Search your apps';

  @override
  String get searchHint => 'Notes, tasks, contacts, pages';

  @override
  String get searchAll => 'All';

  @override
  String get searchEmpty =>
      'Type a few words. ZT Assist looks in the apps you switched on, on this phone only.';

  @override
  String get searchNothing => 'Nothing found.';

  @override
  String get searchNeedsAccount =>
      'Searching your apps needs a Zero-Trust account. Without one, each app keeps its data under a key of its own that ZT Assist cannot open.';

  @override
  String get searchNothingOn =>
      'No app is switched on yet. Choose which apps ZT Assist may read.';

  @override
  String get searchChoose => 'Choose apps';

  @override
  String get searchCloseInMeaning => 'Close in meaning';

  @override
  String get searchFailed =>
      'The search did not work. Check the connection and try again.';

  @override
  String searchOpenApp(String app) {
    return 'Open $app';
  }

  @override
  String get searchOpenPage => 'Open the page';

  @override
  String get searchCall => 'Call';

  @override
  String get searchText => 'Text';

  @override
  String get searchCopy => 'Copy';

  @override
  String get searchCopied => 'Copied';

  @override
  String searchDue(String when) {
    return 'Due $when';
  }

  @override
  String get searchDone => 'Done';

  @override
  String get searchKindBookmark => 'Bookmark';

  @override
  String get searchKindHistory => 'History';

  @override
  String get searchKindReading => 'Reading list';

  @override
  String get settingsSearch => 'Search your apps';

  @override
  String get settingsSearchHint =>
      'Which apps ZT Assist may read, and search by meaning';

  @override
  String get readIntro =>
      'ZT Assist can find things in your other Zero-Trust apps and answer questions about them, like \"find my note about the lease\" or \"what\'s Dana\'s number\". It only reads: it never changes or deletes anything there. Each app is off until you switch it on. What it reads is kept encrypted on this phone, and nothing is sent anywhere.';

  @override
  String get readNotesHint =>
      'Titles and text. Never locked, archived or deleted notes.';

  @override
  String get readTasksHint => 'Tasks, their notes and due days.';

  @override
  String get readContactsHint =>
      'Names, numbers and email addresses. Also lets \"call Dana\" find the number.';

  @override
  String get readBrowserHint =>
      'Bookmarks, history and the reading list. Never private tabs.';

  @override
  String get readNeedsAccount => 'Sign in to a Zero-Trust account to use this.';

  @override
  String get meaningTitle => 'Search by meaning';

  @override
  String get meaningIntro =>
      'Finds things by what they mean, not only by their words: \"car papers\" finds a note titled \"Vehicle licence\". It needs a search model on the phone. Still being tested in Hebrew.';

  @override
  String get meaningOff => 'Off';

  @override
  String meaningDownload(String gb) {
    return 'Download ($gb GB)';
  }

  @override
  String meaningDownloading(int percent) {
    return 'Downloading… $percent%';
  }

  @override
  String get meaningBuild => 'Prepare the search';

  @override
  String meaningBuilding(int done, int total) {
    return 'Preparing… $done of $total';
  }

  @override
  String meaningReady(int done, int total) {
    return '$done of $total things are ready for search by meaning.';
  }

  @override
  String get meaningStop => 'Stop';

  @override
  String get meaningClear => 'Delete what was prepared';

  @override
  String get meaningBuildHint =>
      'Takes about a minute per thousand things and warms the phone. You can stop and continue later.';

  @override
  String get chatSearch => 'Search your apps';

  @override
  String get speakAnswer => 'Read aloud';

  @override
  String get speakStop => 'Stop reading';

  @override
  String get speakNoEngine =>
      'This phone has no speech engine. On GrapheneOS, install Speech Services from the App Store.';

  @override
  String get speakNoVoice =>
      'The phone\'s speech engine has no voice for this language.';

  @override
  String get settingsSpeak => 'Read answers aloud';

  @override
  String get settingsSpeakHint =>
      'Says every answer with the phone\'s own speech engine. Nothing leaves the phone.';

  @override
  String get settingsSpeakNoHebrew =>
      'The phone\'s speech engine has no Hebrew voice, so Hebrew answers stay on screen.';

  @override
  String get settingsHome => 'Home model';

  @override
  String get settingsHomeHint => 'Bigger models, running on your own computer.';

  @override
  String settingsHomeOn(String model) {
    return 'On: $model';
  }

  @override
  String get settingsHomePaired => 'Paired, switched off';

  @override
  String get homeIntro =>
      'A computer can run much bigger models than a phone. ZT Assist talks to yours directly over an encrypted link. Nothing goes through any server, and only this phone can use it.';

  @override
  String get homeStep1 => '1. On the computer, install Ollama and get a model.';

  @override
  String get homeStep2 => '2. Run ZT Assist Home there. It shows a code.';

  @override
  String get homeStep3 => '3. Scan the code here.';

  @override
  String get homeGuide => 'Setup guide';

  @override
  String get homeScan => 'Scan the code';

  @override
  String get homePaste => 'Paste the code';

  @override
  String get homePasteHint => 'The line that starts with ztah1.';

  @override
  String get homePair => 'Pair';

  @override
  String get homeBadCode => 'This is not a ZT Assist Home code.';

  @override
  String get homeScanHint =>
      'Point the camera at the code in the ZT Assist Home window.';

  @override
  String get homeCameraRefused => 'Without the camera, paste the code instead.';

  @override
  String get homeChecking => 'Checking…';

  @override
  String homeReachable(String runner, int count) {
    return '$runner, $count models';
  }

  @override
  String get homeUnreachable =>
      'Not reachable right now. Until it is, the phone\'s own model answers.';

  @override
  String get homeRunnerDown =>
      'The computer answers, but its model runner (Ollama) is not running.';

  @override
  String get homeRefused =>
      'The computer did not accept this phone. Check that its clock is right, or pair again.';

  @override
  String get homeRefresh => 'Check again';

  @override
  String get homeUse => 'Answer with the home model';

  @override
  String get homeUseHint =>
      'When the computer is not reachable, the phone\'s own model answers and the answer says so.';

  @override
  String get homeModels => 'Model on the computer';

  @override
  String get homeNoModels =>
      'No models on the computer yet. In a terminal there, run: ollama pull gemma4:e4b';

  @override
  String get homeTry => 'Try it';

  @override
  String get homeTrying => 'Asking the computer…';

  @override
  String homeTryResult(String seconds, String speed) {
    return 'First word after $seconds s, then about $speed words a second.';
  }

  @override
  String get homeTryFailed => 'The computer did not answer.';

  @override
  String get homeWhatGoes =>
      'With the home model on, your chat messages go to your computer, sealed, and nowhere else. Searching your apps and requests from other apps stay on the phone.';

  @override
  String get homeUnpair => 'Unpair this computer';

  @override
  String get chatAskingHome =>
      'Asking your computer. A big model takes a while before its first word.';

  @override
  String answerFromHome(String model) {
    return 'Home · $model';
  }

  @override
  String get answerFromPhone => 'Phone';

  @override
  String get problemHomeUnreachable =>
      'Your computer does not answer, and no model is on the phone to answer in its place.';

  @override
  String get panelHint =>
      'Ask anything, or set a timer or an alarm. Your notes, tasks and contacts stay locked here: for those, open ZT Assist.';

  @override
  String get panelOpenApp => 'Continue in ZT Assist';

  @override
  String get panelClose => 'Close';

  @override
  String get settingsPanel => 'Ask over any screen';

  @override
  String get settingsPanelHint =>
      'Add the \"Ask ZT Assist\" tile to Quick Settings, or pick ZT Assist as the phone\'s digital assistant app. Tap to try it.';
}
