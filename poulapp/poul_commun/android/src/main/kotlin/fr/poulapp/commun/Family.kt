package fr.poulapp.commun

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build

/** The apps of the family on this phone, and how to recognise them. */
object Family {
    private val packages = listOf(
        "org.poulapp.poulplan", "org.poulapp.poulpoints", "fr.poulpitance.app",
        "fr.louislepoulpe.mescomptes", "fr.louis.focus", "org.poulapp.poulpicto",
    )

    /** Separate copies used for trials: they go together. */
    private val trials = listOf(".essai", ".dev", ".debug")

    /** SHA-256 of the certificates that sign the apps. Public information. */
    private val certificates = listOf(
        "80facaddac1351694b1e8ecff53d734eab1f9a1114d22c7bdeca9b1e6f06448e",
        "1b165da1ef3b21bda27f09fe5c5a2ec00b1bba46bec4f6d8276ed48728fad922",
        "90de77778ee013f9a66c8fa9a64dda1b9a5c7b25e8c779b997a46fe1385d2857",
    )

    /**
     * The copy of [name] to use from this app: a trial prefers trials. The
     * PoulPause in daily use is the « .debug » one on some phones: changing
     * its identifier would lose the limits and the permissions.
     */
    fun find(context: Context, name: String): String? {
        val trial = trials.any { context.packageName.endsWith(it) }
        val candidates = if (trial) trials.map { name + it } + name else listOf(name, "$name.debug")
        return candidates.firstOrNull { installed(context, it) }
    }

    private fun installed(context: Context, name: String) = try {
        context.packageManager.getPackageInfo(name, 0)
        true
    } catch (e: PackageManager.NameNotFoundException) {
        false
    }

    /** What the catalogue is compared with. */
    @Suppress("DEPRECATION")
    fun version(context: Context, name: String): Map<String, Any?> {
        val info = context.packageManager.getPackageInfo(name, 0)
        val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
        return mapOf("package" to name, "version" to info.versionName, "code" to code)
    }

    /**
     * Whether [name] really is an app of the family: anybody can take a
     * package name, nobody else can sign with these keys.
     */
    fun trusted(context: Context, name: String?): Boolean {
        if (name == null) return false
        if (packages.none { name == it || trials.any { t -> name == it + t } }) return false
        val manager = context.packageManager
        if (manager.checkSignatures(context.packageName, name) == PackageManager.SIGNATURE_MATCH) return true
        if (Build.VERSION.SDK_INT < 28) return false
        return certificates.any {
            val digest = it.chunked(2).map { b -> b.toInt(16).toByte() }.toByteArray()
            manager.hasSigningCertificate(name, digest, PackageManager.CERT_INPUT_SHA256)
        }
    }

    fun label(context: Context, name: String): String = try {
        val manager = context.packageManager
        manager.getApplicationLabel(manager.getApplicationInfo(name, 0)).toString()
    } catch (e: PackageManager.NameNotFoundException) {
        name
    }
}
