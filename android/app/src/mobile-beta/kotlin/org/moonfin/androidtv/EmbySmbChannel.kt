package org.moonfin.androidtv

import io.flutter.embedding.engine.FlutterEngine

// EmbyView-only service; upstream Moonfin has no SMB transport.
@Suppress("UNUSED_PARAMETER")
internal fun installEmbySmbChannel(engine: FlutterEngine) = Unit
