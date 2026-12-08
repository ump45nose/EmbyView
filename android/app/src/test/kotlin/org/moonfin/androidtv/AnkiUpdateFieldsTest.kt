package org.moonfin.androidtv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class AnkiUpdateFieldsTest {
    private val existing = listOf(
        "key", "word", "phonetic", "meaning", "sentence",
        "<b>手动修改的中文译文</b>", "audio", "source",
    )
    private val incoming = listOf(
        "key", "word", "phonetic", "new meaning", "sentence",
        "", "new audio", "source",
    )
    private val canonical = AnkiFieldLayout(AnkiFieldLayout.requiredNames)
    // Exchange Key/Word and Translation/Audio, including an optional user field.
    private val reordered = AnkiFieldLayout(listOf(
        "Word", "Key", "Phonetic", "Meaning", "Sentence",
        "Audio", "Translation", "Source", "MyNote",
    ))

    @Test
    fun emptyIncomingTranslationPreservesExistingNoteTranslation() {
        val merged = canonical.update(existing, incoming)
        assertEquals(incoming.toMutableList().apply { this[5] = existing[5] }, merged)
    }

    @Test
    fun nonemptyIncomingTranslationReplacesExistingNoteTranslation() {
        val withTranslation = incoming.toMutableList().apply { this[5] = "新的中文译文" }
        assertEquals(withTranslation, canonical.update(existing, withTranslation))
    }

    @Test
    fun newNoteUsesModelFieldNamesNotWireOrder() {
        val values = reordered.insert(existing)
        assertEquals(listOf(
            "word", "key", "phonetic", "meaning", "sentence",
            "audio", "<b>手动修改的中文译文</b>", "source", "",
        ), values)
        assertEquals("key", reordered.key(values))
    }

    @Test
    fun updateUsesNamedFieldsAndPreservesUserAddedField() {
        val providerFields = reordered.insert(existing).dropLast(1) + "private note"
        val merged = reordered.update(providerFields, incoming)
        assertEquals(listOf(
            "word", "key", "phonetic", "new meaning", "sentence",
            "new audio", "<b>手动修改的中文译文</b>", "source", "private note",
        ), merged)
        val withTranslation = incoming.toMutableList().apply { this[5] = "新的中文译文" }
        assertEquals(listOf(
            "word", "key", "phonetic", "new meaning", "sentence",
            "new audio", "新的中文译文", "source", "private note",
        ), reordered.update(providerFields, withTranslation))
    }

    @Test
    fun lookupAndIdentityCheckOnlyMatchNamedKey() {
        // A candidate matching the search Key in its Word field must not
        // be treated as a match or have its content overwritten.
        val other = reordered.insert(existing.toMutableList().apply {
            this[0] = "other-key"
            this[1] = "key"
        })
        assertEquals("other-key", reordered.key(other))
        assertFalse(reordered.key(other) == "key")
        assertThrows(IllegalArgumentException::class.java) {
            reordered.update(other, incoming)
        }
    }

    @Test
    fun missingRequiredFieldRejectsLayoutBeforeInsertOrUpdate() {
        val error = assertThrows(AnkiModelFieldsException::class.java) {
            AnkiFieldLayout(AnkiFieldLayout.requiredNames - "Translation")
        }
        assertTrue(error.message!!.contains("Translation"))
        val keyError = assertThrows(AnkiModelFieldsException::class.java) {
            AnkiFieldLayout(AnkiFieldLayout.requiredNames - "Key")
        }
        assertTrue(keyError.message!!.contains("Key"))
    }

    @Test
    fun malformedLayoutOrProviderFieldCountRejectsUpdate() {
        assertThrows(AnkiModelFieldsException::class.java) {
            AnkiFieldLayout(AnkiFieldLayout.requiredNames + "Audio")
        }
        assertThrows(AnkiModelFieldsException::class.java) {
            reordered.update(existing, incoming)
        }
    }
}
