package org.moonfin.androidtv

/** Only messages constructed here may be shown to the user. */
internal class AnkiModelFieldsException(message: String) : IllegalStateException(message)

/** Maps our stable method-channel field order to the provider's current order. */
internal class AnkiFieldLayout(private val names: List<String>) {
    companion object {
        val requiredNames = listOf(
            "Key", "Word", "Phonetic", "Meaning", "Sentence", "Translation", "Audio", "Source",
        )
    }

    init {
        val missing = requiredNames.filterNot { it in names }
        if (missing.isNotEmpty()) {
            throw AnkiModelFieldsException("AnkiDroid 生词模板缺少字段：${missing.joinToString("、")}，请恢复字段后重试")
        }
        if (names.any { it.isBlank() } || names.distinct().size != names.size) {
            throw AnkiModelFieldsException("AnkiDroid 生词模板字段名无效，请检查模板后重试")
        }
    }

    private fun decode(fields: List<String>): Map<String, String> {
        if (fields.size != names.size) {
            throw AnkiModelFieldsException("AnkiDroid 卡片字段与模板不一致，请检查模板后重试")
        }
        return names.zip(fields).toMap()
    }

    private fun incomingByName(fields: List<String>): Map<String, String> {
        require(fields.size == requiredNames.size)
        return requiredNames.zip(fields).toMap()
    }

    fun key(fields: List<String>): String = decode(fields).getValue("Key")

    fun insert(fields: List<String>): List<String> {
        val incoming = incomingByName(fields)
        return names.map { incoming[it].orEmpty() }
    }

    fun update(existing: List<String>, fields: List<String>): List<String> {
        val previous = decode(existing)
        val incoming = incomingByName(fields)
        require(previous.getValue("Key") == incoming.getValue("Key")) {
            "Recorded Anki note identity mismatch"
        }
        // No new translation is not a request to erase a user's translation.
        // Preserve any extra fields added to their model as well.
        return names.map { name ->
            val value = incoming[name]
            if (value == null || (name == "Translation" && value.isEmpty())) {
                previous.getValue(name)
            } else value
        }
    }
}
