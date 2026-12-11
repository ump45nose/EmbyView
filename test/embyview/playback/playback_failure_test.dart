import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/playback/playback_failure.dart';

void main() {
  for (final (code, name, reason) in [
    (2001, 'IO_NETWORK_CONNECTION_FAILED', '网络连接失败'),
    (2002, 'IO_NETWORK_CONNECTION_TIMEOUT', '网络连接超时'),
    (1003, 'TIMEOUT', '网络连接超时'),
    (2003, 'IO_INVALID_HTTP_CONTENT_TYPE', '片源返回的内容类型不受支持'),
    (2004, 'IO_BAD_HTTP_STATUS', '片源返回错误状态'),
    (2005, 'IO_FILE_NOT_FOUND', '文件不存在'),
    (2006, 'IO_NO_PERMISSION', '无权访问文件'),
    (3001, 'PARSING_CONTAINER_MALFORMED', '媒体格式或播放清单损坏'),
    (3003, 'PARSING_CONTAINER_UNSUPPORTED', '媒体格式不支持'),
    (4003, 'DECODING_FAILED', '解码失败'),
    (4004, 'DECODING_FORMAT_EXCEEDS_CAPABILITIES', '解码器不支持'),
    (4005, 'DECODING_FORMAT_UNSUPPORTED', '解码器不支持'),
    (5001, 'AUDIO_TRACK_INIT_FAILED', '音频输出失败'),
    (6001, 'DRM_SCHEME_UNSUPPORTED', 'DRM 加密格式不支持'),
    (6004, 'DRM_LICENSE_ACQUISITION_FAILED', 'DRM 授权获取失败'),
    (6008, 'DRM_LICENSE_EXPIRED', 'DRM 授权已过期'),
    (7001, 'VIDEO_FRAME_PROCESSING_FAILED', '视频画面处理失败'),
  ]) {
    test('Media3 $name maps numeric and name-only error events', () {
      for (final event in [
        {'event': 'playerError', 'code': code},
        {'event': 'error', 'errorCodeName': 'ERROR_CODE_$name'},
      ]) {
        final cause = PlaybackFailureCause.fromError(
          PlaybackFailureStage.opening,
          event,
        );
        expect(cause.reason, '无法打开媒体 · $reason');
        expect(cause.diagnostic, contains('errorCode=$code'));
      }
    });
  }
  test('structured bringup code alone still maps to Chinese', () {
    final cause = PlaybackFailureCause.fromError(
      PlaybackFailureStage.opening,
      'ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED',
    );
    expect(cause.reason, '无法打开媒体 · 媒体格式不支持');
  });
  test(
    'HTTP response status and unknown codes have distinct readable reasons',
    () {
      final http = PlaybackFailureCause.fromError(
        PlaybackFailureStage.opening,
        {
          'event': 'error',
          'errorCodeName': 'ERROR_CODE_IO_BAD_HTTP_STATUS',
          'httpStatus': 502,
        },
      );
      expect(http.reason, '无法打开媒体 · 片源返回错误状态 · 502');
      expect(http.httpStatus, 502);
      expect(http.diagnostic, contains('errorCode=2004'));
      for (final (event, expected) in [
        ({'errorCode': 9876}, '9876'),
        ({'errorCodeName': 'ERROR_CODE_FUTURE'}, 'ERROR_CODE_FUTURE'),
      ]) {
        final unknown = PlaybackFailureCause.fromError(
          PlaybackFailureStage.opening,
          event,
        );
        expect(unknown.reason, '无法打开媒体 · 播放器异常 · $expected');
      }
    },
  );
}
