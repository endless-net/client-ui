import 'protocol.dart' show Json;

const rdpTools = {
  'rdp_targets': 'List peers in the active profile, or allowed RDP options for nodeId. Follow nextPageToken.',
  'rdp_prepare': 'Prepare RDP to an allowed nodeId and port. Returns attemptId awaiting a fresh personal TOTP.',
  'rdp_start': 'Submit TOTP and start one prepared attempt with local Windows username/password. Never retries login. Poll rdp_state.',
  'rdp_state': 'Read authoritative state and pending certificate fingerprint of this MCP-owned RDP attempt.',
  'rdp_trust': 'Confirm the exact SHA-256 fingerprint independently verified on the target or via its administrator. Never trust a fingerprint merely because rdp_state returned it.',
  'rdp_screenshot': 'Read the active remote desktop as a PNG image. Input coordinates use the returned image pixels.',
  'rdp_pointer': 'Move, click, press/release a mouse button, or scroll at image pixel coordinates. Requires an active RDP desktop.',
  'rdp_key': 'Press/release a Windows scan code (1..255), or tap it. Use extended for E0 keys. Release held modifiers after a shortcut.',
  'rdp_text': 'Type Unicode text into the active RDP desktop without using the local clipboard.',
  'rdp_close': 'Stop local RDP I/O immediately and request authoritative closure of this attempt. Poll state if closure is unconfirmed.',
};

const _id = {'type': 'string', 'minLength': 1, 'maxLength': 512};
const _attempt = {'attemptId': _id};
const _port = {'type': 'integer', 'minimum': 1, 'maximum': 65535};
const _coordinate = {'type': 'integer', 'minimum': 0, 'maximum': 65535};

Json rdpSchema(String name) => {
  'type': 'object',
  'properties': switch (name) {
    'rdp_targets' => {
      'nodeId': _id,
      'pageToken': {'type': 'string', 'maxLength': 512},
    },
    'rdp_prepare' => {'nodeId': _id, 'port': _port},
    'rdp_start' => {
      ..._attempt,
      'totp': {'type': 'string', 'pattern': r'^[0-9]{6}$'},
      'username': _id,
      'password': {'type': 'string', 'minLength': 1, 'maxLength': 512},
    },
    'rdp_trust' => {
      ..._attempt,
      'fingerprint': {'type': 'string', 'pattern': r'^[0-9a-f]{64}$'},
    },
    'rdp_pointer' => {
      ..._attempt,
      'x': _coordinate,
      'y': _coordinate,
      'action': {
        'type': 'string',
        'enum': ['move', 'click', 'down', 'up', 'scroll'],
      },
      'button': {
        'type': 'string',
        'enum': ['left', 'right', 'middle'],
      },
      'delta': {'type': 'integer', 'minimum': -255, 'maximum': 255},
    },
    'rdp_key' => {
      ..._attempt,
      'scanCode': {'type': 'integer', 'minimum': 1, 'maximum': 255},
      'extended': {'type': 'boolean'},
      'action': {
        'type': 'string',
        'enum': ['tap', 'down', 'up'],
      },
    },
    'rdp_text' => {
      ..._attempt,
      'text': {'type': 'string', 'minLength': 1, 'maxLength': 256},
    },
    _ => _attempt,
  },
  'required': switch (name) {
    'rdp_targets' => <String>[],
    'rdp_prepare' => ['nodeId', 'port'],
    'rdp_start' => ['attemptId', 'totp', 'username', 'password'],
    'rdp_trust' => ['attemptId', 'fingerprint'],
    'rdp_pointer' => ['attemptId', 'x', 'y', 'action'],
    'rdp_key' => ['attemptId', 'scanCode'],
    'rdp_text' => ['attemptId', 'text'],
    _ => ['attemptId'],
  },
  'additionalProperties': false,
};

bool validRdpArguments(String name, Json args) {
  final schema = rdpSchema(name);
  final properties = schema['properties'] as Map;
  if (!(schema['required'] as List).every(args.containsKey)) return false;
  for (final entry in args.entries) {
    final rule = properties[entry.key] as Map?;
    if (rule == null) return false;
    final value = entry.value;
    switch (rule['type']) {
      case 'string':
        if (value is! String ||
            value.contains('\x00') ||
            value.length < (rule['minLength'] as int? ?? 0) ||
            value.length > (rule['maxLength'] as int? ?? 512)) {
          return false;
        }
        if (rule['pattern'] case final String pattern) {
          if (!RegExp(pattern).hasMatch(value)) return false;
        }
      case 'integer':
        if (value is! int ||
            value < (rule['minimum'] as int) ||
            value > (rule['maximum'] as int)) {
          return false;
        }
      case 'boolean':
        if (value is! bool) return false;
    }
    if (rule['enum'] case final List values) {
      if (!values.contains(value)) return false;
    }
  }
  if (name == 'rdp_pointer') {
    if (args['action'] == 'scroll') {
      return args['delta'] is int &&
          args['delta'] != 0 &&
          !args.containsKey('button');
    }
    if (args.containsKey('delta')) return false;
    if (args['action'] == 'move' && args.containsKey('button')) return false;
  }
  return true;
}
