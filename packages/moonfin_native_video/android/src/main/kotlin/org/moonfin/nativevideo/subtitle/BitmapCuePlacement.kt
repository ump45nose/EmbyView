package org.moonfin.nativevideo.subtitle

import androidx.media3.common.text.Cue

/** Parts of the subtitle view that something else covers, in pixels. */
internal data class CoveredEdges(
    val left: Int = 0,
    val top: Int = 0,
    val right: Int = 0,
    val bottom: Int = 0,
)

/**
 * Moves a picture subtitle (PGS, VobSub, DVB) clear of [covered] at its own size.
 *
 * Such a cue is sized as a share of its view, so it has to stay in a full view:
 * a view shortened for the controls would shrink the picture with it. Only a
 * side panel that leaves less room than the picture is wide still scales it.
 */
internal fun placeBitmapCue(cue: Cue, width: Int, height: Int, covered: CoveredEdges): Cue {
    val bitmap = cue.bitmap ?: return cue
    if (width <= 0 || height <= 0 || covered == CoveredEdges()) return cue
    if (cue.size == Cue.DIMEN_UNSET || cue.position == Cue.DIMEN_UNSET ||
        cue.line == Cue.DIMEN_UNSET || cue.lineType != Cue.LINE_TYPE_FRACTION
    ) return cue

    val cueWidth = cue.size * width
    val cueHeight = if (cue.bitmapHeight != Cue.DIMEN_UNSET) cue.bitmapHeight * height
        else cueWidth * bitmap.height / bitmap.width
    val left = cue.position * width - anchorShift(cue.positionAnchor, cueWidth)
    val top = cue.line * height - anchorShift(cue.lineAnchor, cueHeight)

    val room = (width - covered.left - covered.right).coerceAtLeast(1).toFloat()
    val scale = (room / cueWidth).coerceAtMost(1f)
    val newWidth = cueWidth * scale
    val newHeight = cueHeight * scale
    val minLeft = covered.left.toFloat()
    // Keep the picture's place in the row: centred stays centred in what is left.
    val slack = width - cueWidth
    val share = if (slack > 1f) (left / slack).coerceIn(0f, 1f) else 0.5f
    val newLeft = when {
        left >= minLeft && left + cueWidth <= width - covered.right -> left
        else -> minLeft + (room - newWidth) * share
    }
    val bottom = top + cueHeight
    val newTop = if (top + cueHeight / 2f > height / 2f)
        minOf(bottom, (height - covered.bottom).toFloat()) - newHeight
    else maxOf(top, covered.top.toFloat())

    return cue.buildUpon()
        .setPosition(newLeft / width)
        .setPositionAnchor(Cue.ANCHOR_TYPE_START)
        .setLine(newTop / height, Cue.LINE_TYPE_FRACTION)
        .setLineAnchor(Cue.ANCHOR_TYPE_START)
        .setSize(newWidth / width)
        .setBitmapHeight(newHeight / height)
        .build()
}

private fun anchorShift(anchor: Int, extent: Float): Float = when (anchor) {
    Cue.ANCHOR_TYPE_MIDDLE -> extent / 2f
    Cue.ANCHOR_TYPE_END -> extent
    else -> 0f
}
