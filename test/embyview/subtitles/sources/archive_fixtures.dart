import 'dart:convert';

// Self-created unencrypted archives: E01 is a distractor; E02 is Latin-1 SRT.
final subtitleArchiveFixtures = <String, List<int>>{
  'rar': base64Decode(
    'UmFyIRoHAM+QcwAADQAAAAAAAAA2pXQAgDYADQAAAA0AAAADlzgyjQAAAAAUMBYApIEAAEZyaWVyZW4uUzAxRTAxLmNocy5zcnR3cm9uZyBlcGlzb2RlK150AIA2ACUAAAAlAAAAA9PRyvoAAAAAFDAWAKSBAABGcmllcmVuLlMwMUUwMi5jaHMuc3J0MQowMDowMDowMCwwMTAgLS0+IDAwOjAwOjAxLDAwMApjYWbpCgSwewAABwA=',
  ),
  '7z': base64Decode(
    'N3q8ryccAAOAv3YGuAAAAAAAAAAiAAAAAAAAAEzW/U0AO5yKIofzLsnNNNlc5d8LeUE56RzN4tVegkoj/XRbPiLW2iY/BRp8YpPWB/v//7TYAAAAAIEzB64P0S47sKCQoHew/pOH4aofJ2otTVFhopCqw8oAjD2DIZZcRxLL2f5xj29Qz2N7shqsB4ijAssEaICPuG0/f3FFFGvDlVMM2+MKwM1uJR0DWZs1s9ppSKN7vq+eEyP++ElOryiOKA1c8KmyUzOvl3mbgGu2JyR6M7iERX/++s6AFwYzAQmAhQAHCwEAASMDAQEFXQAAgAAMgNYKAZBXorYAAA==',
  ),
};
