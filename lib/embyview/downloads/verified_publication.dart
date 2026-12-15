import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _RenameNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Uint32);
typedef _Rename = int Function(Pointer<Utf8>, Pointer<Utf8>, int);
typedef _SyscallNative = IntPtr Function(
  IntPtr,
  IntPtr,
  Pointer<Utf8>,
  IntPtr,
  Pointer<Utf8>,
  IntPtr,
);
typedef _Syscall = int Function(
  int,
  int,
  Pointer<Utf8>,
  int,
  Pointer<Utf8>,
  int,
);
typedef _ErrnoNative = Pointer<Int32> Function();
typedef _Errno = Pointer<Int32> Function();

typedef _MoveFileNative = Int32 Function(
  Pointer<Utf16>,
  Pointer<Utf16>,
  Uint32,
);
typedef _MoveFile = int Function(Pointer<Utf16>, Pointer<Utf16>, int);
typedef _LastErrorNative = Uint32 Function();
typedef _LastError = int Function();

/// Publish a closed, verified download draft in one exclusive rename. Unlike
/// exists()+rename(), this cannot replace a late native worker's output.
/// No copy or ordinary rename fallback: unsupported filesystems keep the draft.
bool publishVerifiedDownload(File draft, File target, int expectedBytes) {
  if (expectedBytes <= 0 || draft.lengthSync() != expectedBytes) {
    throw const HttpException('Invalid completed download length');
  }
  if (Platform.isWindows) {
    final kernel = DynamicLibrary.open('kernel32.dll');
    final from = draft.absolute.path.toNativeUtf16();
    final to = target.absolute.path.toNativeUtf16();
    try {
      // No REPLACE_EXISTING or COPY_ALLOWED: keep publication exclusive and
      // atomic on the destination volume, like renamex_np / renameat2.
      final moved = kernel.lookupFunction<_MoveFileNative, _MoveFile>(
        'MoveFileExW',
      )(from, to, 0);
      if (moved != 0) return true;
      final error = kernel.lookupFunction<_LastErrorNative, _LastError>(
        'GetLastError',
      )();
      if (error == 80 || error == 183) {
        if (target.lengthSync() != expectedBytes) {
          throw const HttpException('Existing download length mismatch');
        }
        return false;
      }
      throw FileSystemException(
        'Cannot publish complete download',
        target.path,
        OSError('Exclusive move failed', error),
      );
    } finally {
      calloc.free(from);
      calloc.free(to);
    }
  }
  final from = draft.path.toNativeUtf8(), to = target.path.toNativeUtf8();
  try {
    final libc = Platform.isAndroid
        ? DynamicLibrary.open('libc.so')
        : DynamicLibrary.process();
    final int result;
    if (Platform.isMacOS || Platform.isIOS) {
      result = libc.lookupFunction<_RenameNative, _Rename>('renamex_np')(
        from,
        to,
        4,
      ); // RENAME_EXCL
    } else if (Platform.isAndroid || Platform.isLinux) {
      // renameat2 is not exported by older bionic, but the kernel syscall is
      // used directly so publication also works with older bionic libraries.
      final number = switch (Abi.current()) {
        Abi.androidArm64 || Abi.linuxArm64 => 276,
        Abi.androidArm || Abi.linuxArm => 382,
        Abi.androidX64 || Abi.linuxX64 => 316,
        Abi.androidIA32 || Abi.linuxIA32 => 353,
        _ => throw UnsupportedError('Exclusive download publication ABI'),
      };
      result = libc.lookupFunction<_SyscallNative, _Syscall>('syscall')(
        number,
        -100,
        from,
        -100,
        to,
        1,
      ); // AT_FDCWD, RENAME_NOREPLACE
    } else {
      throw UnsupportedError('Exclusive download publication platform');
    }
    if (result == 0) return true;
    final errno = libc
        .lookupFunction<_ErrnoNative, _Errno>(
          Platform.isAndroid
              ? '__errno'
              : Platform.isMacOS || Platform.isIOS
              ? '__error'
              : '__errno_location',
        )()
        .value;
    if (errno == 17) {
      // EEXIST: a native worker won the race.
      if (target.lengthSync() != expectedBytes) {
        throw const HttpException('Existing download length mismatch');
      }
      return false;
    }
    throw FileSystemException(
      'Cannot publish complete download',
      target.path,
      OSError('Exclusive rename failed', errno),
    );
  } finally {
    calloc.free(from);
    calloc.free(to);
  }
}
