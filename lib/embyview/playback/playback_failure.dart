import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

import '../contracts/common.dart';
import 'source_resolution.dart';

enum PlaybackFailureStage {
  playbackInfo('播放信息解析失败'),
  redirect('片源地址获取失败'),
  opening('无法打开媒体');

  const PlaybackFailureStage(this.label);
  final String label;
}

/// Retains the stage on the shared playback snapshot without changing the
/// generic failure contract or the existing error page/retry controls.
class PlaybackStartFailure extends EmbyViewFailure {
  const PlaybackStartFailure(
    super.reason, {
    required this.stage,
    required super.code,
    super.httpStatus,
    super.sourceLabel,
    super.isRateLimited,
  }) : super(retryable: true);

  final PlaybackFailureStage stage;
}

/// Only bounded, structured diagnostics are retained. Never copy the exception
/// message, response body, URL, headers, or native event into an app log.
class PlaybackFailureCause {
  const PlaybackFailureCause(
    this.stage,
    this.description,
    this.diagnostic, {
    this.httpStatus,
  });

  final PlaybackFailureStage stage;
  final String description;
  final String diagnostic;
  final int? httpStatus;

  String get reason => '${stage.label} · $description';

  factory PlaybackFailureCause.fromError(
    PlaybackFailureStage stage,
    Object? error,
  ) {
    final event = error is Map ? error : null;
    final rawMessage =
        (event == null ? error : event['message'])?.toString() ?? '';
    // Do not mistake digits or words inside a URL for an HTTP/decoder error.
    final message = rawMessage.replaceAll(
      RegExp(r'https?://\S+', caseSensitive: false),
      '',
    );
    final status = error is DioException
        ? error.response?.statusCode
        : error is PlaybackAddressException
        ? error.status
        : extractPlaybackHttpStatus(
            event == null
                ? message
                : {
                    'status': event['status'],
                    'statusCode': event['statusCode'],
                    'httpStatus': event['httpStatus'],
                    'message': message,
                  },
          );
    final type = error == null ? 'MediaNotReady' : error.runtimeType.toString();
    final code =
        event?['errorCode'] ??
        event?['code'] ??
        (error is PlatformException ? error.code : null) ??
        (event == null && error is String &&
                RegExp(r'^ERROR_CODE_[A-Z0-9_]{1,64}$').hasMatch(error)
            ? error
            : null);
    final codeName = event?['errorCodeName'] ?? code;
    // Media3's generic error event often has only errorCodeName; recoverable
    // playerError events instead carry a numeric code. Accept both shapes.
    final nativeCode =
        codeName is String &&
            RegExp(r'^ERROR_CODE_[A-Z0-9_]{1,64}$').hasMatch(codeName)
        ? codeName
        : null;
    final numericCode = code is int
        ? code
        : (code is String ? int.tryParse(code) : null) ??
              _media3Codes[nativeCode];
    final kind = event?['kind'];
    final diagnostic = [
      type,
      if (numericCode != null) 'errorCode=$numericCode',
      if (nativeCode != null) 'errorCodeName=$nativeCode',
      if (kind == 'video_decoder_failure' || kind == 'unsupported_video')
        'kind=$kind',
    ].join(' ');
    if (status != null && status >= 400 && status <= 599) {
      return PlaybackFailureCause(
        stage,
        stage == PlaybackFailureStage.opening
            ? '片源返回错误状态 · $status'
            : '$status',
        diagnostic,
        httpStatus: status,
      );
    }
    if (error is TimeoutException ||
        (error is DioException &&
            const {
              DioExceptionType.connectionTimeout,
              DioExceptionType.sendTimeout,
              DioExceptionType.receiveTimeout,
            }.contains(error.type)) ||
        message == 'mediaNotReady' ||
        error == null) {
      return PlaybackFailureCause(stage, '等待超时', '$diagnostic timeout');
    }
    if (error is HttpException && error.message == 'Missing media redirect') {
      return PlaybackFailureCause(
        stage,
        '跳转缺少地址',
        '$diagnostic missingLocation',
      );
    }
    if (error is HttpException &&
        error.message == 'Unsupported media redirect') {
      return PlaybackFailureCause(
        stage,
        '跳转地址不受支持',
        '$diagnostic unsupportedRedirect',
      );
    }
    final nativeReason = _media3Reason(numericCode);
    if (nativeReason != null) {
      return PlaybackFailureCause(stage, nativeReason, diagnostic);
    }
    if (kind == 'unsupported_video' ||
        RegExp(
          r'decoder.*(unsupported|not supported)|unsupported.*decoder',
          caseSensitive: false,
        ).hasMatch(message)) {
      return PlaybackFailureCause(
        stage,
        '解码器不支持',
        '$diagnostic decoderFailure',
      );
    }
    if (kind == 'video_decoder_failure') {
      return PlaybackFailureCause(stage, '解码失败', '$diagnostic decoderFailure');
    }
    if (message.contains('No media sources available')) {
      return PlaybackFailureCause(
        stage,
        '没有可用片源',
        '$diagnostic noMediaSources',
      );
    }
    if (error is SocketException ||
        (error is DioException &&
            error.type == DioExceptionType.connectionError)) {
      return PlaybackFailureCause(
        stage,
        '网络连接失败',
        '$diagnostic connectionError',
      );
    }
    if (stage == PlaybackFailureStage.playbackInfo) {
      final serverError = switch (message) {
        'Exception: Playback error: PlaybackErrorCode.noCompatibleStream' => (
          '没有兼容片源',
          'noCompatibleStream',
        ),
        'Exception: Playback error: PlaybackErrorCode.notAllowed' => (
          '没有播放权限',
          'notAllowed',
        ),
        'Exception: Playback error: PlaybackErrorCode.rateLimitExceeded' => (
          '服务器限制了播放',
          'rateLimitExceeded',
        ),
        _ => null,
      };
      if (serverError != null) {
        return PlaybackFailureCause(
          stage,
          serverError.$1,
          '$diagnostic playbackError=${serverError.$2}',
        );
      }
    }
    // Do not copy arbitrary plugin messages/codes into a user-visible reason.
    final errorCode = numericCode?.toString() ?? nativeCode;
    return PlaybackFailureCause(
      stage,
      stage == PlaybackFailureStage.opening
          ? (errorCode == null ? '播放器异常' : '播放器异常 · $errorCode')
          : '请求或解析异常',
      diagnostic,
    );
  }

  // PlaybackException constants from the pinned Android Media3 1.10.1.
  // Keep name lookup alongside numeric grouping because native events may
  // carry either, and the generic event omits the numeric code.
  static const _media3Codes = <String, int>{
    'ERROR_CODE_TIMEOUT': 1003,
    'ERROR_CODE_IO_UNSPECIFIED': 2000,
    'ERROR_CODE_IO_NETWORK_CONNECTION_FAILED': 2001,
    'ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT': 2002,
    'ERROR_CODE_IO_INVALID_HTTP_CONTENT_TYPE': 2003,
    'ERROR_CODE_IO_BAD_HTTP_STATUS': 2004,
    'ERROR_CODE_IO_FILE_NOT_FOUND': 2005,
    'ERROR_CODE_IO_NO_PERMISSION': 2006,
    'ERROR_CODE_IO_CLEARTEXT_NOT_PERMITTED': 2007,
    'ERROR_CODE_IO_READ_POSITION_OUT_OF_RANGE': 2008,
    'ERROR_CODE_PARSING_CONTAINER_MALFORMED': 3001,
    'ERROR_CODE_PARSING_MANIFEST_MALFORMED': 3002,
    'ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED': 3003,
    'ERROR_CODE_PARSING_MANIFEST_UNSUPPORTED': 3004,
    'ERROR_CODE_DECODER_INIT_FAILED': 4001,
    'ERROR_CODE_DECODER_QUERY_FAILED': 4002,
    'ERROR_CODE_DECODING_FAILED': 4003,
    'ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES': 4004,
    'ERROR_CODE_DECODING_FORMAT_UNSUPPORTED': 4005,
    'ERROR_CODE_DECODING_RESOURCES_RECLAIMED': 4006,
    'ERROR_CODE_AUDIO_TRACK_INIT_FAILED': 5001,
    'ERROR_CODE_AUDIO_TRACK_WRITE_FAILED': 5002,
    'ERROR_CODE_AUDIO_TRACK_OFFLOAD_WRITE_FAILED': 5003,
    'ERROR_CODE_AUDIO_TRACK_OFFLOAD_INIT_FAILED': 5004,
    'ERROR_CODE_DRM_UNSPECIFIED': 6000,
    'ERROR_CODE_DRM_SCHEME_UNSUPPORTED': 6001,
    'ERROR_CODE_DRM_PROVISIONING_FAILED': 6002,
    'ERROR_CODE_DRM_CONTENT_ERROR': 6003,
    'ERROR_CODE_DRM_LICENSE_ACQUISITION_FAILED': 6004,
    'ERROR_CODE_DRM_DISALLOWED_OPERATION': 6005,
    'ERROR_CODE_DRM_SYSTEM_ERROR': 6006,
    'ERROR_CODE_DRM_DEVICE_REVOKED': 6007,
    'ERROR_CODE_DRM_LICENSE_EXPIRED': 6008,
    'ERROR_CODE_VIDEO_FRAME_PROCESSOR_INIT_FAILED': 7000,
    'ERROR_CODE_VIDEO_FRAME_PROCESSING_FAILED': 7001,
  };

  static String? _media3Reason(int? code) => switch (code) {
    1003 || 2002 => '网络连接超时',
    2000 => '片源读取失败',
    2001 => '网络连接失败',
    2003 => '片源返回的内容类型不受支持',
    2004 => '片源返回错误状态',
    2005 => '文件不存在',
    2006 => '无权访问文件',
    2007 => '不允许明文网络连接',
    2008 => '片源读取位置无效',
    3001 || 3002 => '媒体格式或播放清单损坏',
    3003 || 3004 => '媒体格式不支持',
    4001 || 4002 || 4003 || 4006 => '解码失败',
    4004 || 4005 => '解码器不支持',
    5001 || 5002 || 5003 || 5004 => '音频输出失败',
    6001 => 'DRM 加密格式不支持',
    6002 || 6004 => 'DRM 授权获取失败',
    6005 || 6007 => 'DRM 无权播放',
    6008 => 'DRM 授权已过期',
    6000 || 6003 || 6006 => 'DRM 播放失败',
    7000 || 7001 => '视频画面处理失败',
    _ => null,
  };
}
