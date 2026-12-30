package fr.poulapp.commun

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.os.Bundle
import org.json.JSONObject
import java.io.File

/**
 * Another app of the family asks for the account of this one. It gets it only
 * if it is really one of them, and if the person agrees.
 */
class ShareAccountActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        setResult(RESULT_CANCELED)
        val asker = callingActivity?.packageName
        if (!Family.trusted(this, asker)) return finish()
        val account = read()
        if (account == null) {
            setResult(RESULT_CANCELED, Intent().putExtra(REASON, "none"))
            return finish()
        }
        AlertDialog.Builder(this)
            .setTitle("Utiliser le même compte ?")
            .setMessage(
                "${Family.label(this, asker!!)} veut se connecter avec ton compte PoulApp " +
                    "${account.getString("email")}. Elle verra ton poulpe et ce que tes applis partagent.",
            )
            .setPositiveButton("Autoriser") { _, _ ->
                val handover = JSONObject()
                    .put("v", 1)
                    .put("email", account.getString("email"))
                    .put("key", account.getString("key"))
                setResult(RESULT_OK, Intent().putExtra(ACCOUNT, handover.toString()))
            }
            .setNegativeButton("Refuser", null)
            .setOnDismissListener { finish() }
            .show()
    }

    /** Written by `FileAccountStore`, in the support folder of the app. */
    private fun read(): JSONObject? = try {
        JSONObject(File(filesDir, "partage/account.json").readText())
    } catch (e: Exception) {
        null
    }

    companion object {
        const val ACTION = "fr.poulapp.SHARE_ACCOUNT"
        const val ACCOUNT = "account"
        const val REASON = "reason"
    }
}
