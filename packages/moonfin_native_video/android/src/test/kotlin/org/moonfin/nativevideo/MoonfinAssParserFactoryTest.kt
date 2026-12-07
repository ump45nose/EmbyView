package org.moonfin.nativevideo

import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.Consumer
import androidx.media3.extractor.text.CuesWithTiming
import androidx.media3.extractor.text.SubtitleParser
import io.github.peerless2012.ass.media.AssHandler
import io.github.peerless2012.ass.media.parser.AssNoOpSubtitleParser
import io.github.peerless2012.ass.media.type.AssRenderType
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class MoonfinAssParserFactoryTest {

    private val assHandler = AssHandler(AssRenderType.OVERLAY_CANVAS)
    private var parsedUnderLock: Boolean? = null

    private val lockProbe = object : SubtitleParser {
        override fun getCueReplacementBehavior(): Int = Format.CUE_REPLACEMENT_BEHAVIOR_MERGE

        override fun parse(
            data: ByteArray,
            offset: Int,
            length: Int,
            outputOptions: SubtitleParser.OutputOptions,
            output: Consumer<CuesWithTiming>,
        ) {
            parsedUnderLock = Thread.holdsLock(assHandler)
        }
    }

    private val factory = MoonfinAssParserFactory(
        object : SubtitleParser.Factory {
            override fun supportsFormat(format: Format): Boolean = true

            override fun getCueReplacementBehavior(format: Format): Int =
                Format.CUE_REPLACEMENT_BEHAVIOR_MERGE

            override fun create(format: Format): SubtitleParser = lockProbe
        },
        assHandler,
    )

    private fun parsesUnderLock(mimeType: String): Boolean {
        factory.create(Format.Builder().setSampleMimeType(mimeType).build())
            .parse(ByteArray(0), SubtitleParser.OutputOptions.allCues()) {}
        return parsedUnderLock!!
    }

    @Test
    fun `an ASS parse holds the libass lock`() {
        assertTrue(parsesUnderLock(MimeTypes.TEXT_SSA))
    }

    @Test
    fun `embedded MKV dialogue parses without it`() {
        val noOp = AssNoOpSubtitleParser()
        val factory = MoonfinAssParserFactory(
            object : SubtitleParser.Factory {
                override fun supportsFormat(format: Format): Boolean = true

                override fun getCueReplacementBehavior(format: Format): Int =
                    Format.CUE_REPLACEMENT_BEHAVIOR_REPLACE

                override fun create(format: Format): SubtitleParser = noOp
            },
            assHandler,
        )
        assertSame(noOp, factory.create(Format.Builder().setSampleMimeType(MimeTypes.TEXT_SSA).build()))
    }

    @Test
    fun `other formats parse without it`() {
        assertFalse(parsesUnderLock(MimeTypes.TEXT_VTT))
        assertFalse(parsesUnderLock(MimeTypes.APPLICATION_SUBRIP))
        assertFalse(parsesUnderLock(MimeTypes.APPLICATION_PGS))
    }

    @Test
    fun `fallback fonts load once under lock after creating the first ASS track`() {
        val events = mutableListOf<String>()
        val factory = MoonfinAssParserFactory(
            object : SubtitleParser.Factory {
                override fun supportsFormat(format: Format): Boolean = true

                override fun getCueReplacementBehavior(format: Format): Int =
                    Format.CUE_REPLACEMENT_BEHAVIOR_MERGE

                override fun create(format: Format): SubtitleParser {
                    if (format.sampleMimeType == MimeTypes.TEXT_SSA) {
                        assertTrue(Thread.holdsLock(assHandler))
                        events.add("ASS track")
                    } else {
                        assertFalse(Thread.holdsLock(assHandler))
                    }
                    return lockProbe
                }
            },
            assHandler,
            onAssFontsNeeded = {
                assertTrue(Thread.holdsLock(assHandler))
                events.add("fonts")
            },
        )

        fun create(mimeType: String) =
            factory.create(Format.Builder().setSampleMimeType(mimeType).build())

        for (mimeType in listOf(MimeTypes.APPLICATION_SUBRIP, MimeTypes.TEXT_VTT, MimeTypes.APPLICATION_PGS)) {
            create(mimeType)
        }
        assertTrue(events.isEmpty())

        create(MimeTypes.TEXT_SSA)
        assertEquals(listOf("ASS track", "fonts"), events)
        create(MimeTypes.TEXT_SSA)
        assertEquals(listOf("ASS track", "fonts", "ASS track"), events)
    }

}
