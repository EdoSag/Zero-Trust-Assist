import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_l10n_en.dart';
import 'app_l10n_he.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppL10n
/// returned by `AppL10n.of(context)`.
///
/// Applications need to include `AppL10n.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_l10n.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppL10n.localizationsDelegates,
///   supportedLocales: AppL10n.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppL10n.supportedLocales
/// property.
abstract class AppL10n {
  AppL10n(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppL10n of(BuildContext context) {
    return Localizations.of<AppL10n>(context, AppL10n)!;
  }

  static const LocalizationsDelegate<AppL10n> delegate = _AppL10nDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('he'),
  ];

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'ZT Assist'**
  String get appName;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @copy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copy;

  /// No description provided for @copied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get copied;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @chatNew.
  ///
  /// In en, this message translates to:
  /// **'New chat'**
  String get chatNew;

  /// No description provided for @chatHint.
  ///
  /// In en, this message translates to:
  /// **'Ask anything'**
  String get chatHint;

  /// No description provided for @chatSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get chatSend;

  /// No description provided for @chatStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get chatStop;

  /// No description provided for @chatStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped before the end'**
  String get chatStopped;

  /// No description provided for @chatLoadingModel.
  ///
  /// In en, this message translates to:
  /// **'Loading the model. The first answer takes a few seconds longer.'**
  String get chatLoadingModel;

  /// No description provided for @chatThinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking…'**
  String get chatThinking;

  /// No description provided for @chatEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'How can I help?'**
  String get chatEmptyTitle;

  /// No description provided for @chatEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Answers are written on this phone, without a server. Nothing you type leaves it.'**
  String get chatEmptyHint;

  /// No description provided for @chatDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'Answers can be wrong. Check anything important.'**
  String get chatDisclaimer;

  /// No description provided for @chatListEmpty.
  ///
  /// In en, this message translates to:
  /// **'Your chats will show here. They are encrypted and synced to your other devices.'**
  String get chatListEmpty;

  /// No description provided for @chatUntitled.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get chatUntitled;

  /// No description provided for @chatRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get chatRename;

  /// No description provided for @chatDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this chat?'**
  String get chatDeleteTitle;

  /// No description provided for @chatDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'It is deleted from all your devices and cannot be brought back.'**
  String get chatDeleteBody;

  /// No description provided for @problemModelMissing.
  ///
  /// In en, this message translates to:
  /// **'The model is not on this phone. Download it again or pick the other one.'**
  String get problemModelMissing;

  /// No description provided for @problemLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'The model could not be loaded. Close other apps to free memory and try again.'**
  String get problemLoadFailed;

  /// No description provided for @problemAnswerFailed.
  ///
  /// In en, this message translates to:
  /// **'The answer stopped because of an error. Try again.'**
  String get problemAnswerFailed;

  /// No description provided for @problemSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'This chat could not be saved.'**
  String get problemSaveFailed;

  /// No description provided for @setupTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose your model'**
  String get setupTitle;

  /// No description provided for @setupIntro.
  ///
  /// In en, this message translates to:
  /// **'ZT Assist answers on this phone, without a server, so what you write never leaves it. For that it downloads a model once. You can switch later in Settings.'**
  String get setupIntro;

  /// No description provided for @setupLowMemory.
  ///
  /// In en, this message translates to:
  /// **'This phone has {gigabytes} GB of memory. ZT Assist is made for 8 GB or more, so it may be slow or close by itself here.'**
  String setupLowMemory(String gigabytes);

  /// No description provided for @setupSource.
  ///
  /// In en, this message translates to:
  /// **'The models are Gemma 4 by Google, free to use (Apache 2.0 licence). They are downloaded from huggingface.co and checked before use. Use Wi-Fi: the files are large.'**
  String get setupSource;

  /// No description provided for @setupStart.
  ///
  /// In en, this message translates to:
  /// **'Start chatting'**
  String get setupStart;

  /// No description provided for @modelSmall.
  ///
  /// In en, this message translates to:
  /// **'Small model'**
  String get modelSmall;

  /// No description provided for @modelLarge.
  ///
  /// In en, this message translates to:
  /// **'Large model'**
  String get modelLarge;

  /// No description provided for @modelSmallHint.
  ///
  /// In en, this message translates to:
  /// **'Faster, and enough for most everyday questions.'**
  String get modelSmallHint;

  /// No description provided for @modelLargeHint.
  ///
  /// In en, this message translates to:
  /// **'Better answers, but slower. For phones with 12 GB of memory or more.'**
  String get modelLargeHint;

  /// No description provided for @modelRecommended.
  ///
  /// In en, this message translates to:
  /// **'Suits this phone'**
  String get modelRecommended;

  /// No description provided for @modelDetails.
  ///
  /// In en, this message translates to:
  /// **'{name}, {gigabytes} GB'**
  String modelDetails(String name, String gigabytes);

  /// No description provided for @modelDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get modelDownload;

  /// No description provided for @modelTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get modelTryAgain;

  /// No description provided for @modelDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading: {done} of {total} GB'**
  String modelDownloading(String done, String total);

  /// No description provided for @modelChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking the file…'**
  String get modelChecking;

  /// No description provided for @modelOnPhone.
  ///
  /// In en, this message translates to:
  /// **'On this phone'**
  String get modelOnPhone;

  /// No description provided for @modelDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'The download did not finish. It continues where it stopped.'**
  String get modelDownloadFailed;

  /// No description provided for @modelInUse.
  ///
  /// In en, this message translates to:
  /// **'The model is in use. Close the phone test first.'**
  String get modelInUse;

  /// No description provided for @modelNoSpace.
  ///
  /// In en, this message translates to:
  /// **'Not enough free space: only {gigabytes} GB is free.'**
  String modelNoSpace(String gigabytes);

  /// No description provided for @modelDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this model?'**
  String get modelDeleteTitle;

  /// No description provided for @modelDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'This frees {gigabytes} GB. Your chats stay. You can download the model again later.'**
  String modelDeleteBody(String gigabytes);

  /// No description provided for @modelsIntro.
  ///
  /// In en, this message translates to:
  /// **'The model that writes the answers. Tap one that is on this phone to use it.'**
  String get modelsIntro;

  /// No description provided for @settingsModel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get settingsModel;

  /// No description provided for @settingsModelNone.
  ///
  /// In en, this message translates to:
  /// **'Not chosen yet'**
  String get settingsModelNone;

  /// No description provided for @settingsPhoneTest.
  ///
  /// In en, this message translates to:
  /// **'Phone test'**
  String get settingsPhoneTest;

  /// No description provided for @settingsPhoneTestHint.
  ///
  /// In en, this message translates to:
  /// **'Model speed, typed commands and the \"Hey ZT\" listener. In English.'**
  String get settingsPhoneTestHint;

  /// No description provided for @settingsHeyZt.
  ///
  /// In en, this message translates to:
  /// **'\"Hey ZT\" listener (test)'**
  String get settingsHeyZt;

  /// No description provided for @settingsHeyZtHint.
  ///
  /// In en, this message translates to:
  /// **'Tries how well it hears \"Hey ZT\" and what listening costs. The always-on switch comes after this test. In English.'**
  String get settingsHeyZtHint;

  /// No description provided for @actionDo.
  ///
  /// In en, this message translates to:
  /// **'Do it'**
  String get actionDo;

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionMissing.
  ///
  /// In en, this message translates to:
  /// **'Missing: {details}. Say it again with them.'**
  String actionMissing(String details);

  /// No description provided for @actionByModel.
  ///
  /// In en, this message translates to:
  /// **'Read by the model. Check the details before you tap.'**
  String get actionByModel;

  /// No description provided for @actionNotYet.
  ///
  /// In en, this message translates to:
  /// **'ZT Assist can\'t answer this one yet. Today it reads ZT Notes, ZT Tasks, ZT Contacts and ZT Browser.'**
  String get actionNotYet;

  /// No description provided for @actionGoesTo.
  ///
  /// In en, this message translates to:
  /// **'In {app}'**
  String actionGoesTo(String app);

  /// No description provided for @actionFinishThere.
  ///
  /// In en, this message translates to:
  /// **'{app} opens for you to finish there.'**
  String actionFinishThere(String app);

  /// No description provided for @actionSavesThere.
  ///
  /// In en, this message translates to:
  /// **'{app} shows it before saving.'**
  String actionSavesThere(String app);

  /// No description provided for @chatActing.
  ///
  /// In en, this message translates to:
  /// **'Working…'**
  String get chatActing;

  /// No description provided for @searchTitle.
  ///
  /// In en, this message translates to:
  /// **'Search your apps'**
  String get searchTitle;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Notes, tasks, contacts, pages'**
  String get searchHint;

  /// No description provided for @searchAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get searchAll;

  /// No description provided for @searchEmpty.
  ///
  /// In en, this message translates to:
  /// **'Type a few words. ZT Assist looks in the apps you switched on, on this phone only.'**
  String get searchEmpty;

  /// No description provided for @searchNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing found.'**
  String get searchNothing;

  /// No description provided for @searchNeedsAccount.
  ///
  /// In en, this message translates to:
  /// **'Searching your apps needs a Zero-Trust account. Without one, each app keeps its data under a key of its own that ZT Assist cannot open.'**
  String get searchNeedsAccount;

  /// No description provided for @searchNothingOn.
  ///
  /// In en, this message translates to:
  /// **'No app is switched on yet. Choose which apps ZT Assist may read.'**
  String get searchNothingOn;

  /// No description provided for @searchChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose apps'**
  String get searchChoose;

  /// No description provided for @searchCloseInMeaning.
  ///
  /// In en, this message translates to:
  /// **'Close in meaning'**
  String get searchCloseInMeaning;

  /// No description provided for @searchFailed.
  ///
  /// In en, this message translates to:
  /// **'The search did not work. Check the connection and try again.'**
  String get searchFailed;

  /// No description provided for @searchOpenApp.
  ///
  /// In en, this message translates to:
  /// **'Open {app}'**
  String searchOpenApp(String app);

  /// No description provided for @searchOpenPage.
  ///
  /// In en, this message translates to:
  /// **'Open the page'**
  String get searchOpenPage;

  /// No description provided for @searchCall.
  ///
  /// In en, this message translates to:
  /// **'Call'**
  String get searchCall;

  /// No description provided for @searchText.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get searchText;

  /// No description provided for @searchCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get searchCopy;

  /// No description provided for @searchCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get searchCopied;

  /// No description provided for @searchDue.
  ///
  /// In en, this message translates to:
  /// **'Due {when}'**
  String searchDue(String when);

  /// No description provided for @searchDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get searchDone;

  /// No description provided for @searchKindBookmark.
  ///
  /// In en, this message translates to:
  /// **'Bookmark'**
  String get searchKindBookmark;

  /// No description provided for @searchKindHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get searchKindHistory;

  /// No description provided for @searchKindReading.
  ///
  /// In en, this message translates to:
  /// **'Reading list'**
  String get searchKindReading;

  /// No description provided for @settingsSearch.
  ///
  /// In en, this message translates to:
  /// **'Search your apps'**
  String get settingsSearch;

  /// No description provided for @settingsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Which apps ZT Assist may read, and search by meaning'**
  String get settingsSearchHint;

  /// No description provided for @readIntro.
  ///
  /// In en, this message translates to:
  /// **'ZT Assist can find things in your other Zero-Trust apps and answer questions about them, like \"find my note about the lease\" or \"what\'s Dana\'s number\". It only reads: it never changes or deletes anything there. Each app is off until you switch it on. What it reads is kept encrypted on this phone, and nothing is sent anywhere.'**
  String get readIntro;

  /// No description provided for @readNotesHint.
  ///
  /// In en, this message translates to:
  /// **'Titles and text. Never locked, archived or deleted notes.'**
  String get readNotesHint;

  /// No description provided for @readTasksHint.
  ///
  /// In en, this message translates to:
  /// **'Tasks, their notes and due days.'**
  String get readTasksHint;

  /// No description provided for @readContactsHint.
  ///
  /// In en, this message translates to:
  /// **'Names, numbers and email addresses. Also lets \"call Dana\" find the number.'**
  String get readContactsHint;

  /// No description provided for @readBrowserHint.
  ///
  /// In en, this message translates to:
  /// **'Bookmarks, history and the reading list. Never private tabs.'**
  String get readBrowserHint;

  /// No description provided for @readNeedsAccount.
  ///
  /// In en, this message translates to:
  /// **'Sign in to a Zero-Trust account to use this.'**
  String get readNeedsAccount;

  /// No description provided for @meaningTitle.
  ///
  /// In en, this message translates to:
  /// **'Search by meaning'**
  String get meaningTitle;

  /// No description provided for @meaningIntro.
  ///
  /// In en, this message translates to:
  /// **'Finds things by what they mean, not only by their words: \"car papers\" finds a note titled \"Vehicle licence\". It needs a search model on the phone. Still being tested in Hebrew.'**
  String get meaningIntro;

  /// No description provided for @meaningOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get meaningOff;

  /// No description provided for @meaningDownload.
  ///
  /// In en, this message translates to:
  /// **'Download ({gb} GB)'**
  String meaningDownload(String gb);

  /// No description provided for @meaningDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading… {percent}%'**
  String meaningDownloading(int percent);

  /// No description provided for @meaningBuild.
  ///
  /// In en, this message translates to:
  /// **'Prepare the search'**
  String get meaningBuild;

  /// No description provided for @meaningBuilding.
  ///
  /// In en, this message translates to:
  /// **'Preparing… {done} of {total}'**
  String meaningBuilding(int done, int total);

  /// No description provided for @meaningReady.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} things are ready for search by meaning.'**
  String meaningReady(int done, int total);

  /// No description provided for @meaningStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get meaningStop;

  /// No description provided for @meaningClear.
  ///
  /// In en, this message translates to:
  /// **'Delete what was prepared'**
  String get meaningClear;

  /// No description provided for @meaningBuildHint.
  ///
  /// In en, this message translates to:
  /// **'Takes about a minute per thousand things and warms the phone. You can stop and continue later.'**
  String get meaningBuildHint;

  /// No description provided for @chatSearch.
  ///
  /// In en, this message translates to:
  /// **'Search your apps'**
  String get chatSearch;

  /// No description provided for @speakAnswer.
  ///
  /// In en, this message translates to:
  /// **'Read aloud'**
  String get speakAnswer;

  /// No description provided for @speakStop.
  ///
  /// In en, this message translates to:
  /// **'Stop reading'**
  String get speakStop;

  /// No description provided for @speakNoEngine.
  ///
  /// In en, this message translates to:
  /// **'This phone has no speech engine. On GrapheneOS, install Speech Services from the App Store.'**
  String get speakNoEngine;

  /// No description provided for @speakNoVoice.
  ///
  /// In en, this message translates to:
  /// **'The phone\'s speech engine has no voice for this language.'**
  String get speakNoVoice;

  /// No description provided for @settingsSpeak.
  ///
  /// In en, this message translates to:
  /// **'Read answers aloud'**
  String get settingsSpeak;

  /// No description provided for @settingsSpeakHint.
  ///
  /// In en, this message translates to:
  /// **'Says every answer with the phone\'s own speech engine. Nothing leaves the phone.'**
  String get settingsSpeakHint;

  /// No description provided for @settingsSpeakNoHebrew.
  ///
  /// In en, this message translates to:
  /// **'The phone\'s speech engine has no Hebrew voice, so Hebrew answers stay on screen.'**
  String get settingsSpeakNoHebrew;

  /// No description provided for @settingsHome.
  ///
  /// In en, this message translates to:
  /// **'Home model'**
  String get settingsHome;

  /// No description provided for @settingsHomeHint.
  ///
  /// In en, this message translates to:
  /// **'Bigger models, running on your own computer.'**
  String get settingsHomeHint;

  /// No description provided for @settingsHomeOn.
  ///
  /// In en, this message translates to:
  /// **'On: {model}'**
  String settingsHomeOn(String model);

  /// No description provided for @settingsHomePaired.
  ///
  /// In en, this message translates to:
  /// **'Paired, switched off'**
  String get settingsHomePaired;

  /// No description provided for @homeIntro.
  ///
  /// In en, this message translates to:
  /// **'A computer can run much bigger models than a phone. ZT Assist talks to yours directly over an encrypted link. Nothing goes through any server, and only this phone can use it.'**
  String get homeIntro;

  /// No description provided for @homeStep1.
  ///
  /// In en, this message translates to:
  /// **'1. On the computer, install Ollama and get a model.'**
  String get homeStep1;

  /// No description provided for @homeStep2.
  ///
  /// In en, this message translates to:
  /// **'2. Run ZT Assist Home there. It shows a code.'**
  String get homeStep2;

  /// No description provided for @homeStep3.
  ///
  /// In en, this message translates to:
  /// **'3. Scan the code here.'**
  String get homeStep3;

  /// No description provided for @homeGuide.
  ///
  /// In en, this message translates to:
  /// **'Setup guide'**
  String get homeGuide;

  /// No description provided for @homeScan.
  ///
  /// In en, this message translates to:
  /// **'Scan the code'**
  String get homeScan;

  /// No description provided for @homePaste.
  ///
  /// In en, this message translates to:
  /// **'Paste the code'**
  String get homePaste;

  /// No description provided for @homePasteHint.
  ///
  /// In en, this message translates to:
  /// **'The line that starts with ztah1.'**
  String get homePasteHint;

  /// No description provided for @homePair.
  ///
  /// In en, this message translates to:
  /// **'Pair'**
  String get homePair;

  /// No description provided for @homeBadCode.
  ///
  /// In en, this message translates to:
  /// **'This is not a ZT Assist Home code.'**
  String get homeBadCode;

  /// No description provided for @homeScanHint.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the code in the ZT Assist Home window.'**
  String get homeScanHint;

  /// No description provided for @homeCameraRefused.
  ///
  /// In en, this message translates to:
  /// **'Without the camera, paste the code instead.'**
  String get homeCameraRefused;

  /// No description provided for @homeChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get homeChecking;

  /// No description provided for @homeReachable.
  ///
  /// In en, this message translates to:
  /// **'{runner}, {count} models'**
  String homeReachable(String runner, int count);

  /// No description provided for @homeUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Not reachable right now. Until it is, the phone\'s own model answers.'**
  String get homeUnreachable;

  /// No description provided for @homeRunnerDown.
  ///
  /// In en, this message translates to:
  /// **'The computer answers, but its model runner (Ollama) is not running.'**
  String get homeRunnerDown;

  /// No description provided for @homeRefused.
  ///
  /// In en, this message translates to:
  /// **'The computer did not accept this phone. Check that its clock is right, or pair again.'**
  String get homeRefused;

  /// No description provided for @homeRefresh.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get homeRefresh;

  /// No description provided for @homeUse.
  ///
  /// In en, this message translates to:
  /// **'Answer with the home model'**
  String get homeUse;

  /// No description provided for @homeUseHint.
  ///
  /// In en, this message translates to:
  /// **'When the computer is not reachable, the phone\'s own model answers and the answer says so.'**
  String get homeUseHint;

  /// No description provided for @homeModels.
  ///
  /// In en, this message translates to:
  /// **'Model on the computer'**
  String get homeModels;

  /// No description provided for @homeNoModels.
  ///
  /// In en, this message translates to:
  /// **'No models on the computer yet. In a terminal there, run: ollama pull gemma4:e4b'**
  String get homeNoModels;

  /// No description provided for @homeTry.
  ///
  /// In en, this message translates to:
  /// **'Try it'**
  String get homeTry;

  /// No description provided for @homeTrying.
  ///
  /// In en, this message translates to:
  /// **'Asking the computer…'**
  String get homeTrying;

  /// No description provided for @homeTryResult.
  ///
  /// In en, this message translates to:
  /// **'First word after {seconds} s, then about {speed} words a second.'**
  String homeTryResult(String seconds, String speed);

  /// No description provided for @homeTryFailed.
  ///
  /// In en, this message translates to:
  /// **'The computer did not answer.'**
  String get homeTryFailed;

  /// No description provided for @homeWhatGoes.
  ///
  /// In en, this message translates to:
  /// **'With the home model on, your chat messages go to your computer, sealed, and nowhere else. Searching your apps and requests from other apps stay on the phone.'**
  String get homeWhatGoes;

  /// No description provided for @homeUnpair.
  ///
  /// In en, this message translates to:
  /// **'Unpair this computer'**
  String get homeUnpair;

  /// No description provided for @chatAskingHome.
  ///
  /// In en, this message translates to:
  /// **'Asking your computer. A big model takes a while before its first word.'**
  String get chatAskingHome;

  /// No description provided for @answerFromHome.
  ///
  /// In en, this message translates to:
  /// **'Home · {model}'**
  String answerFromHome(String model);

  /// No description provided for @answerFromPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get answerFromPhone;

  /// No description provided for @problemHomeUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Your computer does not answer, and no model is on the phone to answer in its place.'**
  String get problemHomeUnreachable;

  /// No description provided for @panelHint.
  ///
  /// In en, this message translates to:
  /// **'Ask anything, or set a timer or an alarm. Your notes, tasks and contacts stay locked here: for those, open ZT Assist.'**
  String get panelHint;

  /// No description provided for @panelOpenApp.
  ///
  /// In en, this message translates to:
  /// **'Continue in ZT Assist'**
  String get panelOpenApp;

  /// No description provided for @panelClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get panelClose;

  /// No description provided for @settingsPanel.
  ///
  /// In en, this message translates to:
  /// **'Ask over any screen'**
  String get settingsPanel;

  /// No description provided for @settingsPanelHint.
  ///
  /// In en, this message translates to:
  /// **'Add the \"Ask ZT Assist\" tile to Quick Settings, or pick ZT Assist as the phone\'s digital assistant app. Tap to try it.'**
  String get settingsPanelHint;
}

class _AppL10nDelegate extends LocalizationsDelegate<AppL10n> {
  const _AppL10nDelegate();

  @override
  Future<AppL10n> load(Locale locale) {
    return SynchronousFuture<AppL10n>(lookupAppL10n(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'he'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppL10nDelegate old) => false;
}

AppL10n lookupAppL10n(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppL10nEn();
    case 'he':
      return AppL10nHe();
  }

  throw FlutterError(
    'AppL10n.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
