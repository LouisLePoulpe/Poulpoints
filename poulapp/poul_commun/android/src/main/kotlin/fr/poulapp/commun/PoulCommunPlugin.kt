package fr.poulapp.commun

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.PersistableBundle
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

class PoulCommunPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener, PluginRegistry.NewIntentListener {
    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private lateinit var store: MethodChannel
    private var binding: ActivityPluginBinding? = null
    private var waiting: MethodChannel.Result? = null
    private var item: String? = null
    private var familyAsked = false

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        context = b.applicationContext
        channel = MethodChannel(b.binaryMessenger, "fr.poulapp/family")
        channel.setMethodCallHandler(this)
        store = MethodChannel(b.binaryMessenger, "fr.poulapp/store")
        store.setMethodCallHandler(::onStoreCall)
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        store.setMethodCallHandler(null)
    }

    /** The versions on this phone, and installing others: lib/src/store.dart. */
    private fun onStoreCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "own" -> result.success(context.packageName)
            "versions" -> result.success(
                call.arguments<Map<String, String>>()!!.mapNotNull { (app, name) ->
                    Family.find(context, name)?.let { app to Family.version(context, it) }
                }.toMap(),
            )
            "install" -> {
                val activity = binding?.activity ?: return result.success("failed")
                PoulInstaller.install(
                    activity, call.argument("url")!!, call.argument("package")!!, call.argument("sha256")!!,
                    call.argument<Number>("size")!!.toLong(),
                    object : PoulInstaller.Follow {
                        override fun progress(done: Double) = store.invokeMethod("progress", done)
                        override fun end(problem: String?) = store.invokeMethod("end", problem)
                    },
                )
                result.success(null)
            }
            "keep" -> {
                LookProvider.keepVersions(context, call.arguments()!!)
                result.success(null)
            }
            "takeFamily" -> {
                result.success(familyAsked)
                familyAsked = false
            }
            else -> result.notImplemented()
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "installed" -> result.success(
                call.arguments<Map<String, String>>()!!
                    .filterValues { Family.find(context, it) != null }.keys.toList(),
            )
            "open" -> result.success(open(call.argument("package")!!, call.argument("item")))
            "takeItem" -> {
                result.success(item)
                item = null
            }
            "askAccount" -> askAccount(call.argument("package")!!, result)
            "copySecret" -> {
                copySecret(call.arguments()!!)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** Android 13 and later hide what is marked so from the preview of the copy. */
    private fun copySecret(text: String) {
        val clip = ClipData.newPlainText("PoulApp", text)
        clip.description.extras = PersistableBundle().apply {
            putBoolean("android.content.extra.IS_SENSITIVE", true)
        }
        context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
    }

    private fun open(name: String, item: String?): Boolean {
        val found = Family.find(context, name) ?: return false
        val intent = context.packageManager.getLaunchIntentForPackage(found) ?: return false
        if (item != null) intent.putExtra(ITEM, item)
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            (binding?.activity ?: context).startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    /** Gives the account, « none » when that app has none, null when refused. */
    private fun askAccount(name: String, result: MethodChannel.Result) {
        val activity = binding?.activity
        val found = Family.find(context, name)
        // An app that only borrowed the name could hand over its own account.
        if (activity == null || found == null || waiting != null || !Family.trusted(context, found)) {
            return result.success("none")
        }
        waiting = result
        val intent = Intent(ShareAccountActivity.ACTION)
            .setComponent(ComponentName(found, ShareAccountActivity::class.java.name))
        try {
            activity.startActivityForResult(intent, REQUEST)
        } catch (e: Exception) {
            // A version of the app that does not know accounts yet.
            waiting = null
            result.success("none")
        }
    }

    override fun onActivityResult(request: Int, code: Int, data: Intent?): Boolean {
        if (request != REQUEST) return false
        waiting?.success(
            if (code == Activity.RESULT_OK) data?.getStringExtra(ShareAccountActivity.ACCOUNT)
            else data?.getStringExtra(ShareAccountActivity.REASON),
        )
        waiting = null
        return true
    }

    override fun onNewIntent(intent: Intent): Boolean {
        val asked = intent.getStringExtra(ITEM) ?: return false
        intent.removeExtra(ITEM)
        if (asked == FAMILY) {
            familyAsked = true
            store.invokeMethod("family", null)
        } else {
            item = asked
            channel.invokeMethod("item", null)
        }
        return false
    }

    override fun onAttachedToActivity(b: ActivityPluginBinding) {
        binding = b
        b.addActivityResultListener(this)
        b.addOnNewIntentListener(this)
        b.activity.intent?.let {
            when (val asked = it.getStringExtra(ITEM)) {
                null -> {}
                FAMILY -> familyAsked = true
                else -> item = asked
            }
            it.removeExtra(ITEM)
        }
    }

    override fun onDetachedFromActivity() {
        binding?.removeActivityResultListener(this)
        binding?.removeOnNewIntentListener(this)
        binding = null
        waiting?.success(null)
        waiting = null
    }

    override fun onReattachedToActivityForConfigChanges(b: ActivityPluginBinding) = onAttachedToActivity(b)
    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    companion object {
        const val ITEM = "fr.poulapp.item"

        /** Not an item of the app: its screen of the family, asked by PoulPause. */
        private const val FAMILY = "famille"
        private const val REQUEST = 0x7055
    }
}
