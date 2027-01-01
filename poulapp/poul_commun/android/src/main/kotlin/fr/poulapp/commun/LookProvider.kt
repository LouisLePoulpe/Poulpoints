package fr.poulapp.commun

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import org.json.JSONObject
import java.io.File
import java.io.IOException

/**
 * Gives the octopus of the person to the apps of the family that have no
 * PoulApp account, and the published versions of the apps, as they were last
 * read, to PoulPause, which has no Internet. Nothing else.
 */
class LookProvider : ContentProvider() {
    override fun onCreate() = true

    override fun query(uri: Uri, columns: Array<String>?, where: String?, values: Array<String>?, order: String?): Cursor? {
        val context = context ?: return null
        if (!Family.trusted(context, callingPackage)) return null
        if (uri.lastPathSegment == "versions") return versions(context)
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

    /** The text of the catalogue and when it was read. */
    private fun versions(context: Context): Cursor {
        val answer = MatrixCursor(arrayOf("versions", "read"))
        val file = versionsFile(context)
        try {
            if (file.exists()) answer.addRow(arrayOf<Any>(file.readText(), file.lastModified()))
        } catch (e: IOException) {
            return answer
        }
        return answer
    }

    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, where: String?, values: Array<String>?) = 0
    override fun update(uri: Uri, values: ContentValues?, where: String?, args: Array<String>?) = 0

    companion object {
        private fun versionsFile(context: Context) = File(context.filesDir, "partage/versions.json")

        /** Public information: the page of the apps, as it was just read. */
        fun keepVersions(context: Context, text: String) {
            val file = versionsFile(context)
            val next = File(file.path + ".tmp")
            try {
                file.parentFile?.mkdirs()
                next.writeText(text)
                next.renameTo(file)
            } catch (e: IOException) {
                next.delete()
            }
        }
    }
}
