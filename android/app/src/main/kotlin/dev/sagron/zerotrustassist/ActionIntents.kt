package dev.sagron.zerotrustassist

import android.app.Activity
import android.app.SearchManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.AlarmClock
import bz.zerotrust.core.ZtSameSigner

/**
 * Sends the standard Android requests behind ZT Assist's simple actions:
 * an alarm or a timer to ZT Clock, a number to ZT Phone's dialer, a filled
 * text to ZT Messages, a search to ZT Browser, or an app opened. Called from
 * lib/actions/action_runner.dart over the channel `zt_assist/actions`.
 *
 * Every request goes to a named Zero-Trust app, and only when that app is
 * signed with the same key as ZT Assist: the details (a time, a number, the
 * words of a text) never reach another app holding the name.
 *
 * Answers: "done" (finished, nothing on screen), "opened" (an app opened for
 * the user to finish), "needs_app", "needs_update", "untrusted", "failed".
 */
class ActionIntents(private val activity: Activity) {
    fun send(arguments: Map<*, *>): String {
        val target = arguments["package"] as? String ?: return "failed"
        if (!target.startsWith(SUITE_PREFIX)) return "failed"
        val packages = activity.packageManager
        try {
            packages.getPackageInfo(target, 0)
        } catch (missing: PackageManager.NameNotFoundException) {
            return "needs_app"
        }
        // Core's one check: exact current signers, false (untrusted) on any error.
        if (!ZtSameSigner.matches(activity, target)) {
            return "untrusted"
        }
        val (intent, finishes) = intentFor(arguments, target) ?: return "failed"
        if (intent.resolveActivity(packages) == null) {
            // On the phone, but too old to answer this request.
            return "needs_update"
        }
        return try {
            activity.startActivity(intent)
            if (finishes) "done" else "opened"
        } catch (error: ActivityNotFoundException) {
            "needs_update"
        } catch (error: SecurityException) {
            "failed"
        }
    }

    /** The request, and whether it finishes without showing anything. */
    private fun intentFor(arguments: Map<*, *>, target: String): Pair<Intent, Boolean>? {
        fun text(name: String) = (arguments[name] as? String)?.takeIf { it.isNotBlank() }
        fun whole(name: String) = (arguments[name] as? Number)?.toInt()
        val intent = when (arguments["action"]) {
            "clock.setAlarm" -> {
                val time = text("time") ?: return null
                val (hour, minute) = time.split(":").map { it.toInt() }
                Intent(AlarmClock.ACTION_SET_ALARM)
                    .putExtra(AlarmClock.EXTRA_HOUR, hour)
                    .putExtra(AlarmClock.EXTRA_MINUTES, minute)
                    .putExtra(AlarmClock.EXTRA_SKIP_UI, true)
                    .apply { text("label")?.let { putExtra(AlarmClock.EXTRA_MESSAGE, it) } }
                    .finishing(true)
            }
            "clock.setTimer" -> {
                val seconds = whole("seconds") ?: return null
                Intent(AlarmClock.ACTION_SET_TIMER)
                    .putExtra(AlarmClock.EXTRA_LENGTH, seconds)
                    .putExtra(AlarmClock.EXTRA_SKIP_UI, true)
                    .apply { text("label")?.let { putExtra(AlarmClock.EXTRA_MESSAGE, it) } }
                    .finishing(true)
            }
            "clock.stopAlarm" -> Intent(AlarmClock.ACTION_DISMISS_ALARM).finishing(true)
            "clock.snoozeAlarm" -> Intent(AlarmClock.ACTION_SNOOZE_ALARM).finishing(true)
            "clock.showAlarms" -> Intent(AlarmClock.ACTION_SHOW_ALARMS).finishing(false)
            "phone.call" -> {
                val number = text("number") ?: return null
                // The dialer opens with the number: the user taps Call.
                Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", number, null)).finishing(false)
            }
            "messages.text" -> {
                val number = text("number") ?: return null
                // ZT Messages opens with the text written: the user taps Send.
                Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", number, null))
                    .apply { text("body")?.let { putExtra("sms_body", it) } }
                    .finishing(false)
            }
            "browser.search" -> {
                val query = text("query") ?: return null
                Intent(Intent.ACTION_WEB_SEARCH).putExtra(SearchManager.QUERY, query).finishing(false)
            }
            "browser.open" -> {
                // A page ZT Assist found in ZT Browser's own bookmarks or
                // history, opened there. Only web addresses.
                val url = text("url")?.let(Uri::parse) ?: return null
                if (url.scheme != "https" && url.scheme != "http") return null
                Intent(Intent.ACTION_VIEW, url).finishing(false)
            }
            "suite.open" -> {
                val launch = activity.packageManager.getLaunchIntentForPackage(target) ?: return null
                return launch to false
            }
            else -> return null
        }
        intent.first.setPackage(target)
        return intent
    }

    private fun Intent.finishing(finishes: Boolean): Pair<Intent, Boolean> = Pair(this, finishes)

    companion object {
        const val SUITE_PREFIX = "dev.sagron.zerotrust"
    }
}
