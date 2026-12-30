package fr.poulapp.commun

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import org.json.JSONObject
import java.io.File

/**
 * Gives the octopus of the person, and nothing else, to the apps of the family
 * that have no PoulApp account: PoulPécule and PoulPause.
 */
class LookProvider : ContentProvider() {
    override fun onCreate() = true

    override fun query(uri: Uri, columns: Array<String>?, where: String?, values: Array<String>?, order: String?): Cursor? {
        val context = context ?: return null
        if (!Family.trusted(context, callingPackage)) return null
        val answer = MatrixCursor(arrayOf("look"))
        try {
            // Written by `openPoulAccount`; there is none without an account.
            val look = JSONObject(File(context.filesDir, "partage/look.json").readText()).getString("look")
            answer.addRow(arrayOf(look))
        } catch (e: Exception) {
            return answer
        }
        return answer
    }

    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, where: String?, values: Array<String>?) = 0
    override fun update(uri: Uri, values: ContentValues?, where: String?, args: Array<String>?) = 0
}
