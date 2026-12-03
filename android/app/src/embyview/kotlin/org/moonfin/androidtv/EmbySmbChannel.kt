package org.moonfin.androidtv

import com.hierynomus.msdtyp.AccessMask
import com.hierynomus.msdtyp.AccessMask.*
import com.hierynomus.msfscc.FileAttributes.*
import com.hierynomus.mssmb2.SMB2CreateDisposition.*
import com.hierynomus.mssmb2.SMB2CreateOptions.*
import com.hierynomus.mssmb2.SMB2ShareAccess
import com.hierynomus.mssmb2.SMBApiException
import com.hierynomus.mserref.NtStatus
import com.hierynomus.smbj.SMBClient
import com.hierynomus.smbj.SmbConfig
import com.hierynomus.smbj.auth.AuthenticationContext
import com.hierynomus.smbj.share.DiskEntry
import com.hierynomus.smbj.share.DiskShare
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.UUID
import java.util.concurrent.TimeUnit
import java.util.concurrent.Executors

internal fun installEmbySmbChannel(engine: FlutterEngine) {
    if (!engine.plugins.has(EmbySmbPlugin::class.java)) engine.plugins.add(EmbySmbPlugin())
}

private class EmbySmbPlugin : FlutterPlugin {
    private var channel: EmbySmbChannel? = null
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = EmbySmbChannel(binding.binaryMessenger)
    }
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.close()
        channel = null
    }
}

/** Device-owned SMB2/3 session, all IO on a serial background task queue. */
internal class EmbySmbChannel(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "embyview/smb")
    private val queue = Executors.newSingleThreadExecutor()
    private val roots = mutableMapOf<String, Root>()

    init {
        channel.setMethodCallHandler { call, result ->
          queue.execute {
            try {
                fun string(name: String) = requireNotNull(call.argument<String>(name))
                if (call.method == "open") {
                    val host = string("host")
                    val port = requireNotNull(call.argument<Int>("port"))
                    val share = string("share")
                    require(host.isNotBlank() && !host.contains(Regex("[/\\\\@\\s]")) && port in 1..65535)
                    require(parts(share).size == 1 && share != ".")
                    val root = Root(host, port, share, parts(string("directory")), string("username"), string("password"))
                    try {
                        root.list("")
                        val writable = root.isWritable("")
                        val handle = UUID.randomUUID().toString()
                        roots[handle] = root
                        result.success(mapOf("handle" to handle, "writable" to writable))
                    } catch (e: Exception) { root.close(); throw e }
                } else if (call.method == "close") {
                    roots.remove(string("handle"))?.close()
                    result.success(null)
                } else {
                    val root = roots[string("handle")] ?: throw Failure("closed")
                    val path = string("path")
                    val output = when (call.method) {
                        "type" -> root.type(path)
                        "list" -> root.list(path)
                        "read" -> root.read(path, call.argument<Int>("maxBytes"))
                        "isWritable" -> root.isWritable(path)
                        "mkdir" -> root.mkdir(path)
                        "writeAtomic" -> root.writeAtomic(path, requireNotNull(call.argument<ByteArray>("bytes")))
                        "rename" -> root.rename(path, string("to"), call.argument<Boolean>("replace") == true)
                        "delete" -> root.delete(path)
                        else -> { result.notImplemented(); return@execute }
                    }
                    result.success(if (output == Unit) null else output)
                }
            } catch (e: Exception) {
                // Do not propagate exception text: SMB exceptions can contain addresses or account names.
                val code = when (e) {
                    is Failure -> e.code
                    is IllegalArgumentException -> "path"
                    is SMBApiException -> when (e.statusCode) {
                        NtStatus.STATUS_ACCESS_DENIED.value, NtStatus.STATUS_LOGON_FAILURE.value -> "denied"
                        0xc00000a2L -> "read_only"
                        NtStatus.STATUS_STOPPED_ON_SYMLINK.value, 0xc0000280L -> "path"
                        else -> "unavailable"
                    }
                    else -> "unavailable"
                }
                // Only the operation and status code; never connection metadata or credentials.
                val detail = if (e is SMBApiException) java.lang.Long.toHexString(e.statusCode) else e.javaClass.simpleName
                android.util.Log.w("EmbySmb", "${call.method}: $code ($detail)")
                result.error(code, null, null)
            }
          }
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        queue.execute { roots.values.forEach { it.close() }; roots.clear() }
        queue.shutdown()
    }

    private class Failure(val code: String) : Exception()
    companion object {
        private fun parts(path: String): List<String> {
            if (path.isEmpty() || path == ".") return emptyList()
            return path.split('/').also { pieces ->
                require(pieces.all { it.isNotEmpty() && it != "." && it != ".." &&
                    it.none { c -> c == '\\' || c == ':' || c.code < 32 } &&
                    !it.endsWith('.') && !it.endsWith(' ') })
            }
        }
        private fun kind(attrs: Long): String = when {
            attrs and FILE_ATTRIBUTE_REPARSE_POINT.value != 0L -> "other"
            attrs and FILE_ATTRIBUTE_DIRECTORY.value != 0L -> "directory"
            else -> "file"
        }
        private fun missing(e: SMBApiException) = e.statusCode == NtStatus.STATUS_OBJECT_NAME_NOT_FOUND.value ||
            e.statusCode == NtStatus.STATUS_OBJECT_PATH_NOT_FOUND.value || e.statusCode == NtStatus.STATUS_NO_SUCH_FILE.value
    }

    private class Root(host: String, port: Int, shareName: String, private val base: List<String>, user: String, password: String) {
        private val client = SMBClient(SmbConfig.builder().withDfsEnabled(false)
            .withTimeout(15, TimeUnit.SECONDS).withSoTimeout(15, TimeUnit.SECONDS).build())
        private val share: DiskShare
        init {
            try {
                val connection = client.connect(host, port)
                val domain = user.substringBefore('\\', "")
                val account = user.substringAfter('\\')
                val secret = password.toCharArray()
                try {
                    share = connection.authenticate(AuthenticationContext(account, secret, domain))
                        .connectShare(shareName) as DiskShare
                } finally { secret.fill('\u0000') }
            } catch (e: Exception) { client.close(); throw e }
        }
        fun close() { runCatching { share.close() }; runCatching { client.close() } }
        private val openReparse = setOf(FILE_OPEN_REPARSE_POINT)
        // Hold non-delete-sharing handles for ancestors while operating. Do not
        // follow reparse points or DFS, even within the configured share.
        private fun <T> within(path: String, operation: (String) -> T): T {
            val all = base + parts(path)
            val handles = mutableListOf<DiskEntry>()
            try {
                for (i in 1 until all.size) {
                    val dir = share.openDirectory(all.take(i).joinToString("\\"), setOf(FILE_READ_ATTRIBUTES),
                        null, setOf(SMB2ShareAccess.FILE_SHARE_READ, SMB2ShareAccess.FILE_SHARE_WRITE), FILE_OPEN, openReparse)
                    handles.add(dir)
                    verify(dir, "directory", all.take(i).joinToString("\\"))
                }
                return operation(all.joinToString("\\"))
            } finally { handles.asReversed().forEach { runCatching { it.close() } } }
        }
        private fun entry(path: String, access: Set<AccessMask> = setOf(FILE_READ_ATTRIBUTES)): DiskEntry =
            share.open(path, access, null, SMB2ShareAccess.ALL, FILE_OPEN, openReparse)
        private fun verifyPath(entry: DiskEntry, wire: String) {
            // Reject any client-side path resolution as well as server reparse attributes.
            if (entry.diskShare !== share || (entry.path ?: "") != wire) throw Failure("path")
        }
        private fun verify(entry: DiskEntry, expected: String, wire: String) {
            verifyPath(entry, wire)
            if (kind(entry.fileInformation.basicInformation.fileAttributes) != expected) throw Failure("path")
        }
        fun type(path: String): String = try {
            within(path) { wire ->
                entry(wire).use { verifyPath(it, wire); kind(it.fileInformation.basicInformation.fileAttributes) }
            }
        } catch (e: SMBApiException) { if (missing(e)) "missing" else throw e }
        fun list(path: String): List<Map<String, String>> = within(path) { wire ->
            share.openDirectory(wire, setOf(FILE_LIST_DIRECTORY, FILE_READ_ATTRIBUTES), null,
                SMB2ShareAccess.ALL, FILE_OPEN, openReparse).use { dir ->
                verify(dir, "directory", wire)
                dir.list().filter { it.fileName != "." && it.fileName != ".." }
                    .map { mapOf("name" to it.fileName, "kind" to kind(it.fileAttributes)) }
            }
        }
        fun read(path: String, maxBytes: Int?): ByteArray = within(path) { wire ->
            require(maxBytes == null || maxBytes >= 0)
            share.openFile(wire, setOf(FILE_READ_DATA, FILE_READ_ATTRIBUTES), null, SMB2ShareAccess.ALL,
                FILE_OPEN, openReparse).use { file ->
                verifyPath(file, wire)
                val info = file.fileInformation
                if (kind(info.basicInformation.fileAttributes) != "file") throw Failure("path")
                val length = minOf(info.standardInformation.endOfFile, maxBytes?.toLong() ?: Long.MAX_VALUE)
                val out = ByteArrayOutputStream()
                val buffer = ByteArray(65536)
                while (out.size().toLong() < length) {
                    val count = file.read(buffer, out.size().toLong(), 0,
                        minOf(buffer.size.toLong(), length - out.size()).toInt())
                    if (count <= 0) break
                    out.write(buffer, 0, count)
                }
                out.toByteArray()
            }
        }
        fun mkdir(path: String) = within(path) { wire ->
            require(parts(path).isNotEmpty())
            share.openDirectory(wire, setOf(FILE_READ_ATTRIBUTES), setOf(FILE_ATTRIBUTE_DIRECTORY),
                SMB2ShareAccess.ALL, FILE_OPEN_IF, openReparse).use { verify(it, "directory", wire) }
        }
        fun rename(from: String, to: String, replace: Boolean) {
            val fromParts = parts(from); val toParts = parts(to)
            require(fromParts.isNotEmpty() && toParts.isNotEmpty() && fromParts.dropLast(1) == toParts.dropLast(1))
            within(from) { source ->
                val destination = (base + toParts).joinToString("\\")
                val dest = type(to)
                if (dest != "missing" && dest != "file") throw Failure("path")
                entry(source, setOf(DELETE, FILE_READ_ATTRIBUTES)).use { file ->
                    verify(file, "file", source); file.rename(destination, replace)
                }
            }
        }
        fun delete(path: String) = within(path) { wire ->
            require(parts(path).isNotEmpty())
            entry(wire, setOf(DELETE, FILE_READ_ATTRIBUTES)).use { file ->
                verify(file, "file", wire); file.deleteOnClose()
            }
        }
        fun writeAtomic(path: String, bytes: ByteArray) = within(path) { target ->
            require(parts(path).isNotEmpty())
            val kind = type(path)
            if (kind != "file" && kind != "missing") throw Failure("path")
            val temporary = (target.substringBeforeLast('\\', "").takeIf { it.isNotEmpty() }?.plus("\\") ?: "") +
                ".embyview-${UUID.randomUUID()}.tmp"
            share.openFile(temporary, setOf(FILE_WRITE_DATA, FILE_READ_ATTRIBUTES, DELETE), setOf(FILE_ATTRIBUTE_NORMAL),
                SMB2ShareAccess.ALL, FILE_CREATE, openReparse).use { file ->
                var committed = false
                try {
                    verify(file, "file", temporary)
                    file.write(bytes, 0)
                    file.flush()
                    file.rename(target, true)
                    committed = true
                } finally { if (!committed) runCatching { file.deleteOnClose() } }
            }
        }
        fun isWritable(dir: String): Boolean {
            val path = (parts(dir) + ".embyview-${UUID.randomUUID()}.tmp").joinToString("/")
            return try { writeAtomic(path, byteArrayOf(1)); delete(path); true }
            catch (e: SMBApiException) {
                if (e.statusCode == NtStatus.STATUS_ACCESS_DENIED.value || e.statusCode == 0xc00000a2L) false else throw e
            }
        }
    }
}
