package org.moonfin.androidtv

import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File
import java.util.concurrent.Executors

class AnkiClipFileProvider : FileProvider()

/** The permission callback belongs to the plugin, not MainActivity. */
internal class AnkiDroidChannel : FlutterPlugin, ActivityAware,
    PluginRegistry.RequestPermissionsResultListener {
    companion object {
        private const val ANKI = "com.ichi2.anki"
        private const val PERMISSION = "$ANKI.permission.READ_WRITE_DATABASE"
        private const val REQUEST = 6124
        private const val DECK = "EmbyView 生词"
        private const val MODEL = "EmbyView 生词 v1"
        private const val SEPARATOR = "\u001f"
        private val BASE = Uri.parse("content://$ANKI.flashcards")

        fun register(activity: Activity, engine: FlutterEngine) {
            if (activity.packageName == "io.github.ump45nose.embyview" &&
                isTelevisionOrNull(activity) == false &&
                !engine.plugins.has(AnkiDroidChannel::class.java)
            ) engine.plugins.add(AnkiDroidChannel())
        }
    }

    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private val executor = Executors.newSingleThreadExecutor()
    private var binding: ActivityPluginBinding? = null
    private var permissionResult: MethodChannel.Result? = null
    private val resolver get() = context.contentResolver
    private var deckId: Long? = null
    private var modelId: Long? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "embyview/ankidroid")
        channel.setMethodCallHandler { call, result ->
            if (call.method == "requestPermission") requestPermission(result)
            else execute(result) { handle(call) }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        executor.shutdown()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = detachActivity()

    override fun onDetachedFromActivity() = detachActivity()

    private fun detachActivity() {
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
        permissionResult?.error("ANKI_INTERRUPTED", "授权中断", null)
        permissionResult = null
    }

    private fun execute(result: MethodChannel.Result, work: () -> Any?) {
        executor.execute {
            try {
                result.success(work())
            } catch (error: AnkiModelFieldsException) {
                // Only our own schema validation messages, never provider/user data.
                result.error("ANKI_MODEL_FIELDS", error.message, null)
            } catch (error: Exception) {
                // Never return provider error messages containing private data.
                result.error("ANKI_FAILED", "AnkiDroid 操作失败", null)
            }
        }
    }

    private fun installed(): Boolean = try {
        context.packageManager.getPackageInfo(ANKI, 0)
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    private fun authorized(): Boolean =
        context.checkSelfPermission(PERMISSION) == PackageManager.PERMISSION_GRANTED

    private fun status(): String {
        if (!installed()) return "notInstalled"
        if (!authorized()) return "notAuthorized"
        return try {
            // An initialized collection always has at least the Default deck.
            // Before storage setup completes, the provider can return null.
            val hasDeck = resolver.query(uri("decks"), null, null, null, null)
                ?.use { it.moveToFirst() } == true
            if (hasDeck) "available" else "needsSetup"
        } catch (e: SecurityException) {
            if (!authorized()) "notAuthorized" else "needsSetup"
        } catch (e: Exception) {
            "needsSetup"
        }
    }

    private fun requestPermission(result: MethodChannel.Result) {
        val activity = binding?.activity
        if (!installed() || authorized()) {
            execute(result) { status() }
        } else if (activity == null || permissionResult != null) {
            result.error("ANKI_PERMISSION", "无法请求授权", null)
        } else {
            permissionResult = result
            try {
                activity.requestPermissions(arrayOf(PERMISSION), REQUEST)
            } catch (_: Exception) {
                permissionResult = null
                result.error("ANKI_PERMISSION", "无法请求授权", null)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST) return false
        permissionResult?.let { result -> execute(result) { status() } }
        permissionResult = null
        return true
    }

    private fun uri(path: String): Uri = Uri.parse("$BASE/$path")

    private fun values(vararg fields: Pair<String, String>): ContentValues =
        ContentValues().apply { fields.forEach { (key, value) -> put(key, value) } }

    private fun findNamed(path: String, nameColumn: String, idColumn: String, name: String): Long? {
        checkNotNull(resolver.query(uri(path), null, null, null, null)).use { cursor ->
            while (cursor.moveToNext()) {
                if (cursor.getString(cursor.getColumnIndexOrThrow(nameColumn)) == name)
                    return cursor.getLong(cursor.getColumnIndexOrThrow(idColumn))
            }
        }
        return null
    }

    private fun ensureDeckAndModel() {
        val existing = findNamed("models", "name", "_id", MODEL)
        // An incompatible existing model must not trigger any writes.
        if (existing != null) readFieldLayout(existing)
        val did = findNamed("decks", "deck_name", "deck_id", DECK)
            ?: checkNotNull(resolver.insert(uri("decks"), values("deck_name" to DECK)))
                .lastPathSegment!!.toLong()
        val mid = existing ?: run {
            val model = values(
                "name" to MODEL,
                "field_names" to AnkiFieldLayout.requiredNames.joinToString(SEPARATOR),
                "css" to ".card{font-family:sans-serif;text-align:center;font-size:18px}.w{font-size:46px;font-weight:700}.m{color:#888}",
            ).apply {
                put("num_cards", 1)
                put("deck_id", did)
                put("sort_field_index", 1)
            }
            checkNotNull(resolver.insert(uri("models"), model)).lastPathSegment!!.toLong()
        }
        if (existing == null) {
            readFieldLayout(mid)
            val template = values(
                "name" to "识词",
                "question_format" to "<div class=w>{{Word}}</div><div>{{Sentence}}</div>",
                "answer_format" to "<div class=w>{{Word}}</div><div class=m>{{Phonetic}}</div><div>{{Meaning}}</div><hr>{{Sentence}}<div class=m>{{Translation}}</div>{{#Audio}}{{Audio}}{{/Audio}}{{^Audio}}{{tts en_US:Word}}{{/Audio}}<div class=m>{{Source}}</div>",
            )
            check(resolver.update(uri("models/$mid/templates/0"), template, null, null) > 0)
        }
        deckId = did
        modelId = mid
    }

    private fun readFieldLayout(mid: Long = checkNotNull(modelId)): AnkiFieldLayout {
        val cursor = checkNotNull(resolver.query(
            uri("models/$mid"), arrayOf("field_names"), null, null, null,
        ))
        return cursor.use {
            if (!it.moveToFirst()) {
                throw AnkiModelFieldsException("AnkiDroid 生词模板不可用，请检查模板后重试")
            }
            AnkiFieldLayout(it.getString(it.getColumnIndexOrThrow("field_names")).orEmpty().split(SEPARATOR))
        }
    }

    private fun findNote(key: String): Long? {
        val mid = checkNotNull(modelId)
        val layout = readFieldLayout(mid)
        // notes_v2 returns a real cursor for zero hits. Prefilter for a whole
        // field anywhere in flds, then compare the actual named Key field.
        // A matching value in any other field is not a matching note.
        val cursor = checkNotNull(resolver.query(
            uri("notes_v2"), arrayOf("_id", "flds"),
            "mid = ? AND instr(char(31) || flds || char(31), char(31) || ? || char(31)) > 0",
            arrayOf(mid.toString(), key), null,
        ))
        return cursor.use {
            var found: Long? = null
            while (it.moveToNext()) {
                val fields = it.getString(it.getColumnIndexOrThrow("flds")).split(SEPARATOR)
                if (layout.key(fields) == key) {
                    check(found == null) { "Duplicate Anki key" }
                    found = it.getLong(it.getColumnIndexOrThrow("_id"))
                }
            }
            found
        }
    }

    private fun noteExists(id: Long, key: String): Boolean {
        val mid = checkNotNull(modelId)
        val layout = readFieldLayout(mid)
        val cursor = checkNotNull(resolver.query(
            uri("notes/$id"), arrayOf("mid", "flds"), null, null, null,
        ))
        return cursor.use {
            if (!it.moveToFirst()) false
            else {
                // An identity mismatch is not evidence of a deleted note.
                // Refuse to update another note and leave the record retryable.
                check(
                    it.getLong(it.getColumnIndexOrThrow("mid")) == mid &&
                        layout.key(it.getString(it.getColumnIndexOrThrow("flds")).split(SEPARATOR)) == key
                ) { "Recorded Anki note identity mismatch" }
                true
            }
        }
    }

    private fun noteTags(id: Long): Set<String> =
        resolver.query(uri("notes/$id"), null, null, null, null)?.use { cursor ->
            check(cursor.moveToFirst())
            cursor.getString(cursor.getColumnIndexOrThrow("tags")).orEmpty()
                .split(Regex("\\s+")).filter { it.isNotBlank() }.toSet()
        } ?: error("Note unavailable")

    private fun upsertNote(noteId: Long?, fields: List<String>, tags: List<String>): Long {
        require(fields.size == AnkiFieldLayout.requiredNames.size && fields.none { SEPARATOR in it })
        val mid = checkNotNull(modelId)
        val layout = readFieldLayout(mid)
        if (noteId != null) {
            // Read fields and tags immediately before updating. Refuse to
            // overwrite a different/malformed note or write on a failed read.
            val (mergedFields, mergedTags) = checkNotNull(resolver.query(
                uri("notes/$noteId"), arrayOf("mid", "flds", "tags"), null, null, null,
            )).use { cursor ->
                check(cursor.moveToFirst())
                check(cursor.getLong(cursor.getColumnIndexOrThrow("mid")) == mid)
                val existing = cursor.getString(cursor.getColumnIndexOrThrow("flds")).split(SEPARATOR)
                val existingTags = cursor.getString(cursor.getColumnIndexOrThrow("tags")).orEmpty()
                    .split(Regex("\\s+")).filter { it.isNotBlank() }.toSet()
                layout.update(existing, fields) to ((existingTags + tags) - "embyview-deleted")
            }
            check(resolver.update(uri("notes/$noteId"),
                values("flds" to mergedFields.joinToString(SEPARATOR),
                    "tags" to mergedTags.joinToString(" ")), null, null) > 0)
            return noteId
        }
        val note = values("flds" to layout.insert(fields).joinToString(SEPARATOR), "tags" to tags.joinToString(" ")).apply {
            put("mid", mid)
        }
        val target = uri("notes").buildUpon()
            .appendQueryParameter("deckId", checkNotNull(deckId).toString()).build()
        return checkNotNull(resolver.insert(target, note)).lastPathSegment!!.toLong()
    }

    private fun addTag(noteId: Long, tag: String) {
        readFieldLayout()
        val tags = noteTags(noteId) + tag
        check(resolver.update(uri("notes/$noteId"),
            values("tags" to tags.joinToString(" ")), null, null) > 0)
    }

    private fun storeMedia(bytes: ByteArray): String {
        require(bytes.isNotEmpty())
        val directory = File(context.cacheDir, "anki-clips").apply { mkdirs() }
        val file = File.createTempFile("embyview_", ".m4a", directory)
        var fileUri: Uri? = null
        try {
            file.writeBytes(bytes)
            val granted = FileProvider.getUriForFile(context, "${context.packageName}.anki-files", file)
            fileUri = granted
            context.grantUriPermission(ANKI, granted, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            val media = resolver.insert(uri("media"), values(
                "file_uri" to granted.toString(),
                "preferred_name" to file.nameWithoutExtension,
            ))
            return checkNotNull(media?.lastPathSegment)
        } finally {
            fileUri?.let { context.revokeUriPermission(it, Intent.FLAG_GRANT_READ_URI_PERMISSION) }
            file.delete()
        }
    }

    private fun handle(call: MethodCall): Any? {
        if (call.method == "status") return status()
        check(installed() && authorized())
        return when (call.method) {
            "ensureDeckAndModel" -> { ensureDeckAndModel(); null }
            "findNote" -> findNote(checkNotNull(call.argument<String>("key")))
            "noteExists" -> noteExists(
                checkNotNull(call.argument<Number>("noteId")).toLong(),
                checkNotNull(call.argument<String>("key")),
            )
            "upsertNote" -> upsertNote(
                call.argument<Number>("noteId")?.toLong(),
                checkNotNull(call.argument<List<String>>("fields")),
                checkNotNull(call.argument<List<String>>("tags")),
            )
            "storeMedia" -> storeMedia(checkNotNull(call.argument<ByteArray>("bytes")))
            "addTag" -> {
                addTag(checkNotNull(call.argument<Number>("noteId")).toLong(),
                    checkNotNull(call.argument<String>("tag")))
                null
            }
            else -> error("Unknown AnkiDroid method")
        }
    }
}
