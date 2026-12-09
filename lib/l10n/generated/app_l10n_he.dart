// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_l10n.dart';

// ignore_for_file: type=lint

/// The translations for Hebrew (`he`).
class AppL10nHe extends AppL10n {
  AppL10nHe([String locale = 'he']) : super(locale);

  @override
  String get appName => 'ZT Assist';

  @override
  String get cancel => 'ביטול';

  @override
  String get close => 'סגירה';

  @override
  String get copy => 'העתקה';

  @override
  String get copied => 'הועתק';

  @override
  String get delete => 'מחיקה';

  @override
  String get save => 'שמירה';

  @override
  String get settings => 'הגדרות';

  @override
  String get chatNew => 'שיחה חדשה';

  @override
  String get chatHint => 'אפשר לשאול כל דבר';

  @override
  String get chatSend => 'שליחה';

  @override
  String get chatStop => 'עצירה';

  @override
  String get chatStopped => 'נעצר לפני הסוף';

  @override
  String get chatLoadingModel =>
      'המודל נטען. התשובה הראשונה לוקחת כמה שניות יותר.';

  @override
  String get chatThinking => 'חושב…';

  @override
  String get chatEmptyTitle => 'במה אפשר לעזור?';

  @override
  String get chatEmptyHint =>
      'התשובות נכתבות בטלפון הזה, בלי שרת. שום דבר שתכתבו לא יוצא ממנו.';

  @override
  String get chatDisclaimer =>
      'תשובות יכולות להיות שגויות. כדאי לבדוק כל דבר חשוב.';

  @override
  String get chatListEmpty =>
      'השיחות שלך יופיעו כאן. הן מוצפנות ומסונכרנות למכשירים האחרים שלך.';

  @override
  String get chatUntitled => 'שיחה';

  @override
  String get chatRename => 'שינוי שם';

  @override
  String get chatDeleteTitle => 'למחוק את השיחה?';

  @override
  String get chatDeleteBody =>
      'היא תימחק מכל המכשירים שלך ולא ניתן יהיה לשחזר אותה.';

  @override
  String get problemModelMissing =>
      'המודל לא נמצא בטלפון הזה. אפשר להוריד אותו שוב או לבחור במודל השני.';

  @override
  String get problemLoadFailed =>
      'לא ניתן היה לטעון את המודל. כדאי לסגור אפליקציות אחרות כדי לפנות זיכרון ולנסות שוב.';

  @override
  String get problemAnswerFailed => 'התשובה נעצרה בגלל שגיאה. אפשר לנסות שוב.';

  @override
  String get problemSaveFailed => 'לא ניתן היה לשמור את השיחה.';

  @override
  String get setupTitle => 'בחירת מודל';

  @override
  String get setupIntro =>
      'ZT Assist עונה בטלפון הזה, בלי שרת, ולכן מה שתכתבו לא יוצא ממנו. לשם כך הוא מוריד מודל פעם אחת. אפשר להחליף אחר כך בהגדרות.';

  @override
  String setupLowMemory(String gigabytes) {
    return 'בטלפון הזה יש $gigabytes ג״ב זיכרון. ZT Assist מיועד ל־8 ג״ב ומעלה, ולכן כאן הוא עלול להיות איטי או להיסגר מעצמו.';
  }

  @override
  String get setupSource =>
      'המודלים הם Gemma 4 של Google, חופשיים לשימוש (רישיון Apache 2.0). הם יורדים מ־huggingface.co ונבדקים לפני השימוש. מומלץ Wi-Fi: הקבצים גדולים.';

  @override
  String get setupStart => 'להתחיל לשוחח';

  @override
  String get modelSmall => 'מודל קטן';

  @override
  String get modelLarge => 'מודל גדול';

  @override
  String get modelSmallHint => 'מהיר יותר, ומספיק לרוב השאלות היומיומיות.';

  @override
  String get modelLargeHint =>
      'תשובות טובות יותר, אבל איטי יותר. לטלפונים עם 12 ג״ב זיכרון ומעלה.';

  @override
  String get modelRecommended => 'מתאים לטלפון הזה';

  @override
  String modelDetails(String name, String gigabytes) {
    return '$name, $gigabytes ג״ב';
  }

  @override
  String get modelDownload => 'הורדה';

  @override
  String get modelTryAgain => 'לנסות שוב';

  @override
  String modelDownloading(String done, String total) {
    return 'מוריד: $done מתוך $total ג״ב';
  }

  @override
  String get modelChecking => 'בודק את הקובץ…';

  @override
  String get modelOnPhone => 'נמצא בטלפון';

  @override
  String get modelDownloadFailed =>
      'ההורדה לא הסתיימה. היא תמשיך מהמקום שבו נעצרה.';

  @override
  String get modelInUse => 'המודל בשימוש. יש לסגור קודם את בדיקת הטלפון.';

  @override
  String modelNoSpace(String gigabytes) {
    return 'אין מספיק מקום פנוי: רק $gigabytes ג״ב פנויים.';
  }

  @override
  String get modelDeleteTitle => 'למחוק את המודל?';

  @override
  String modelDeleteBody(String gigabytes) {
    return 'הפעולה תפנה $gigabytes ג״ב. השיחות שלך נשארות. אפשר להוריד את המודל שוב אחר כך.';
  }

  @override
  String get modelsIntro =>
      'המודל שכותב את התשובות. הקישו על מודל שנמצא בטלפון כדי להשתמש בו.';

  @override
  String get settingsModel => 'מודל';

  @override
  String get settingsModelNone => 'עדיין לא נבחר';

  @override
  String get settingsPhoneTest => 'בדיקת טלפון';

  @override
  String get settingsPhoneTestHint =>
      'מהירות המודלים, פקודות כתובות וההאזנה ל-\"Hey ZT\". באנגלית.';

  @override
  String get settingsHeyZt => 'האזנה ל-\"Hey ZT\" (בדיקה)';

  @override
  String get settingsHeyZtHint =>
      'בודקת כמה טוב היא שומעת \"Hey ZT\" וכמה סוללה זה עולה. המתג הקבוע יגיע אחרי הבדיקה. באנגלית.';

  @override
  String get actionDo => 'לבצע';

  @override
  String get actionCancel => 'ביטול';

  @override
  String actionMissing(String details) {
    return 'חסר: $details. אפשר לומר שוב עם הפרטים.';
  }

  @override
  String get actionByModel =>
      'נקרא על ידי המודל. כדאי לבדוק את הפרטים לפני הלחיצה.';

  @override
  String get actionNotYet =>
      'על זה ZT Assist עוד לא יודע לענות. הוא קורא כרגע את ZT Notes, ZT Tasks, ZT Contacts ו-ZT Browser.';

  @override
  String actionGoesTo(String app) {
    return 'ב-$app';
  }

  @override
  String actionFinishThere(String app) {
    return '$app תיפתח כדי לסיים שם.';
  }

  @override
  String actionSavesThere(String app) {
    return '$app תציג את זה לפני השמירה.';
  }

  @override
  String get chatActing => 'מבצע…';

  @override
  String get searchTitle => 'חיפוש באפליקציות שלך';

  @override
  String get searchHint => 'פתקים, משימות, אנשי קשר, דפים';

  @override
  String get searchAll => 'הכול';

  @override
  String get searchEmpty =>
      'הקלידו כמה מילים. ZT Assist מחפש באפליקציות שהפעלתם, בטלפון הזה בלבד.';

  @override
  String get searchNothing => 'לא נמצא דבר.';

  @override
  String get searchNeedsAccount =>
      'חיפוש באפליקציות דורש חשבון Zero-Trust. בלי חשבון כל אפליקציה שומרת את הנתונים שלה תחת מפתח משלה, ש-ZT Assist לא יכול לפתוח.';

  @override
  String get searchNothingOn =>
      'אף אפליקציה עוד לא מופעלת. בחרו אילו אפליקציות ZT Assist רשאי לקרוא.';

  @override
  String get searchChoose => 'בחירת אפליקציות';

  @override
  String get searchCloseInMeaning => 'קרוב במשמעות';

  @override
  String get searchFailed => 'החיפוש לא הצליח. בדקו את החיבור ונסו שוב.';

  @override
  String searchOpenApp(String app) {
    return 'פתיחת $app';
  }

  @override
  String get searchOpenPage => 'פתיחת הדף';

  @override
  String get searchCall => 'שיחה';

  @override
  String get searchText => 'הודעה';

  @override
  String get searchCopy => 'העתקה';

  @override
  String get searchCopied => 'הועתק';

  @override
  String searchDue(String when) {
    return 'עד $when';
  }

  @override
  String get searchDone => 'בוצע';

  @override
  String get searchKindBookmark => 'סימנייה';

  @override
  String get searchKindHistory => 'היסטוריה';

  @override
  String get searchKindReading => 'רשימת קריאה';

  @override
  String get settingsSearch => 'חיפוש באפליקציות שלך';

  @override
  String get settingsSearchHint =>
      'אילו אפליקציות ZT Assist רשאי לקרוא, וחיפוש לפי משמעות';

  @override
  String get readIntro =>
      'ZT Assist יכול למצוא דברים באפליקציות Zero-Trust האחרות שלך ולענות על שאלות עליהם, כמו \"מצא את הפתק על חוזה השכירות\" או \"מה המספר של דנה\". הוא רק קורא: הוא לעולם לא משנה או מוחק שם דבר. כל אפליקציה כבויה עד שמפעילים אותה. מה שהוא קורא נשמר מוצפן בטלפון הזה, ושום דבר לא נשלח לשום מקום.';

  @override
  String get readNotesHint =>
      'כותרות וטקסט. לעולם לא פתקים נעולים, בארכיון או מחוקים.';

  @override
  String get readTasksHint => 'משימות, ההערות שלהן ותאריכי היעד.';

  @override
  String get readContactsHint =>
      'שמות, מספרים וכתובות אימייל. מאפשר גם ל\"התקשר לדנה\" למצוא את המספר.';

  @override
  String get readBrowserHint =>
      'סימניות, היסטוריה ורשימת הקריאה. לעולם לא לשוניות פרטיות.';

  @override
  String get readNeedsAccount => 'כדי להשתמש בזה יש להתחבר לחשבון Zero-Trust.';

  @override
  String get meaningTitle => 'חיפוש לפי משמעות';

  @override
  String get meaningIntro =>
      'מוצא דברים לפי המשמעות שלהם, לא רק לפי המילים: \"מסמכי הרכב\" ימצא פתק בשם \"רישיון רכב\". דורש מודל חיפוש בטלפון. עדיין בבדיקה בעברית.';

  @override
  String get meaningOff => 'כבוי';

  @override
  String meaningDownload(String gb) {
    return 'הורדה ($gb GB)';
  }

  @override
  String meaningDownloading(int percent) {
    return 'מוריד… $percent%';
  }

  @override
  String get meaningBuild => 'הכנת החיפוש';

  @override
  String meaningBuilding(int done, int total) {
    return 'מכין… $done מתוך $total';
  }

  @override
  String meaningReady(int done, int total) {
    return '$done מתוך $total פריטים מוכנים לחיפוש לפי משמעות.';
  }

  @override
  String get meaningStop => 'עצירה';

  @override
  String get meaningClear => 'מחיקת מה שהוכן';

  @override
  String get meaningBuildHint =>
      'לוקח בערך דקה לכל אלף פריטים ומחמם את הטלפון. אפשר לעצור ולהמשיך אחר כך.';

  @override
  String get chatSearch => 'חיפוש באפליקציות שלך';

  @override
  String get speakAnswer => 'הקראה';

  @override
  String get speakStop => 'עצירת ההקראה';

  @override
  String get speakNoEngine =>
      'בטלפון הזה אין מנוע דיבור. ב-GrapheneOS מתקינים את Speech Services מחנות האפליקציות.';

  @override
  String get speakNoVoice => 'למנוע הדיבור של הטלפון אין קול לשפה הזאת.';

  @override
  String get settingsSpeak => 'הקראת התשובות';

  @override
  String get settingsSpeakHint =>
      'מקריא כל תשובה בעזרת מנוע הדיבור של הטלפון. שום דבר לא יוצא מהטלפון.';

  @override
  String get settingsSpeakNoHebrew =>
      'למנוע הדיבור של הטלפון אין קול בעברית, ולכן תשובות בעברית נשארות על המסך.';

  @override
  String get settingsHome => 'מודל ביתי';

  @override
  String get settingsHomeHint => 'מודלים גדולים יותר, שרצים במחשב שלך.';

  @override
  String settingsHomeOn(String model) {
    return 'פועל: $model';
  }

  @override
  String get settingsHomePaired => 'מצומד, כבוי';

  @override
  String get homeIntro =>
      'מחשב יכול להריץ מודלים גדולים בהרבה מטלפון. ZT Assist מדבר עם המחשב שלך ישירות בקישור מוצפן. שום דבר לא עובר דרך שרת, ורק הטלפון הזה יכול להשתמש בו.';

  @override
  String get homeStep1 => '1. במחשב, התקן Ollama והורד מודל.';

  @override
  String get homeStep2 => '2. הפעל שם את ZT Assist Home. הוא מציג קוד.';

  @override
  String get homeStep3 => '3. סרוק את הקוד כאן.';

  @override
  String get homeGuide => 'מדריך התקנה';

  @override
  String get homeScan => 'סריקת הקוד';

  @override
  String get homePaste => 'הדבקת הקוד';

  @override
  String get homePasteHint => 'השורה שמתחילה ב-ztah1.';

  @override
  String get homePair => 'צימוד';

  @override
  String get homeBadCode => 'זה לא קוד של ZT Assist Home.';

  @override
  String get homeScanHint => 'כוון את המצלמה אל הקוד בחלון של ZT Assist Home.';

  @override
  String get homeCameraRefused => 'בלי המצלמה אפשר להדביק את הקוד.';

  @override
  String get homeChecking => 'בודק…';

  @override
  String homeReachable(String runner, int count) {
    return '$runner, $count מודלים';
  }

  @override
  String get homeUnreachable =>
      'לא זמין כרגע. עד שיהיה זמין, המודל שבטלפון עונה.';

  @override
  String get homeRunnerDown =>
      'המחשב עונה, אבל מריץ המודלים שלו (Ollama) לא פועל.';

  @override
  String get homeRefused =>
      'המחשב לא קיבל את הטלפון הזה. בדוק שהשעון שלו מכוון, או צמד מחדש.';

  @override
  String get homeRefresh => 'בדיקה חוזרת';

  @override
  String get homeUse => 'לענות עם המודל הביתי';

  @override
  String get homeUseHint =>
      'כשהמחשב לא זמין, המודל שבטלפון עונה והתשובה מציינת זאת.';

  @override
  String get homeModels => 'המודל במחשב';

  @override
  String get homeNoModels =>
      'אין עדיין מודלים במחשב. בטרמינל שם, הרץ: ollama pull gemma4:e4b';

  @override
  String get homeTry => 'ניסיון';

  @override
  String get homeTrying => 'שואל את המחשב…';

  @override
  String homeTryResult(String seconds, String speed) {
    return 'מילה ראשונה אחרי $seconds שנ׳, ואז בערך $speed מילים בשנייה.';
  }

  @override
  String get homeTryFailed => 'המחשב לא ענה.';

  @override
  String get homeWhatGoes =>
      'כשהמודל הביתי פועל, הודעות הצ׳אט שלך נשלחות למחשב שלך, חתומות, ולשום מקום אחר. חיפוש באפליקציות שלך ובקשות מאפליקציות אחרות נשארים בטלפון.';

  @override
  String get homeUnpair => 'ביטול הצימוד למחשב הזה';

  @override
  String get chatAskingHome =>
      'שואל את המחשב שלך. למודל גדול לוקח זמן עד המילה הראשונה.';

  @override
  String answerFromHome(String model) {
    return 'בית · $model';
  }

  @override
  String get answerFromPhone => 'טלפון';

  @override
  String get problemHomeUnreachable =>
      'המחשב שלך לא עונה, ואין בטלפון מודל שיענה במקומו.';

  @override
  String get panelHint =>
      'אפשר לשאול כל דבר, או לכוון טיימר או שעון מעורר. הפתקים, המשימות ואנשי הקשר שלך נשארים נעולים כאן: בשבילם פותחים את ZT Assist.';

  @override
  String get panelOpenApp => 'להמשיך ב-ZT Assist';

  @override
  String get panelClose => 'סגירה';

  @override
  String get settingsPanel => 'לשאול מעל כל מסך';

  @override
  String get settingsPanelHint =>
      'מוסיפים את האריח \"לשאול את ZT Assist\" להגדרות המהירות, או בוחרים ב-ZT Assist כאפליקציית העוזר הדיגיטלי של הטלפון. הקשה כאן מנסה אותו.';
}
