import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

/// Only connection failures may wait for a network. HTTP, storage, TLS and
/// integrity errors retain their identity even if connectivity changes too.
bool isTransferConnectionFailure(Object error) {
  if (error is HandshakeException || error is FileSystemException) return false;
  if (error is SocketException || error is TimeoutException) return true;
  if (error is HttpException) {
    return error.message.contains('Connection closed') ||
        error.message.contains('Incomplete download body');
  }
  if (error is DioException) {
    if (error.response != null ||
        error.type == DioExceptionType.badCertificate) {
      return false;
    }
    if (error.error != null && error.error is! String) {
      return isTransferConnectionFailure(error.error!);
    }
    return const {
      DioExceptionType.connectionError,
      DioExceptionType.connectionTimeout,
      DioExceptionType.receiveTimeout,
      DioExceptionType.sendTimeout,
    }.contains(error.type);
  }
  return false;
}

String phoneTransferFailureMessage(Object error) {
  if (error is DioException) {
    if (error.error is FileSystemException) {
      return phoneTransferFailureMessage(error.error!);
    }
    if (error.response?.statusCode case final int code) {
      return '下载失败 · HTTP $code';
    }
  }
  if (error is HandshakeException ||
      error is DioException && error.type == DioExceptionType.badCertificate) {
    return '下载失败 · 证书校验失败';
  }
  if (error is FileSystemException) {
    return error.osError?.errorCode == 28 ||
            error.message.toLowerCase().contains('no space left')
        ? '下载失败 · 存储空间不足'
        : '下载失败 · 无法读写下载文件';
  }
  return '下载失败 · 文件或分段校验未通过';
}
