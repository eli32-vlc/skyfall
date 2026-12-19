import 'dart:convert';

import 'package:http/http.dart' as http;

/// How much of a step Jev owns.
enum JevMode {
  off,
  runner;

  static JevMode decode(Object? raw, {Object? legacyEnabled}) {
    final name = raw?.toString().toLowerCase();
    if (name == 'off') return JevMode.off;
    // Older configs used `enabled` or an assistant mode. Both mean Jev runs.
    if (name == 'runner' || name == 'assistant') return JevMode.runner;
    return legacyEnabled == true ? JevMode.runner : JevMode.off;
  }

  String get label => this == JevMode.runner ? 'Runner' : 'Off';
}

class JevConfig {
  final String endpoint;
  final String model;
  final String apiKey;
  final JevMode mode;
  final bool images;
  final bool openRouter;

  /// Minimum probability on the chosen option before Jev acts on it.
  final double minConfidence;

  const JevConfig({
    this.endpoint = 'https://api.typesafe.ai/v1/systemone',
    this.model = 'jev-latest',
    this.apiKey = '',
    this.mode = JevMode.off,
    this.images = false,
    this.openRouter = false,
    this.minConfidence = .65,
  });

  bool get enabled => mode != JevMode.off;
  bool get runsGoals => mode == JevMode.runner;

  factory JevConfig.decode(String encoded) {
    final data = jsonDecode(encoded);
    if (data is! Map) throw const FormatException('Invalid Jev settings');
    const fallback = JevConfig();
    return JevConfig(
      endpoint: data['endpoint']?.toString() ?? fallback.endpoint,
      model: data['model']?.toString() ?? fallback.model,
      apiKey: data['apiKey']?.toString() ?? '',
      mode: JevMode.decode(data['mode'], legacyEnabled: data['enabled']),
      images: data['images'] == true,
      openRouter: data['openRouter'] == true,
      minConfidence:
          ((data['minConfidence'] as num?)?.toDouble() ??
                  fallback.minConfidence)
              .clamp(.3, .95)
              .toDouble(),
    );
  }

  String encode() => jsonEncode({
    'endpoint': endpoint,
    'model': model,
    'apiKey': apiKey,
    'mode': mode.name,
    'images': images,
    'openRouter': openRouter,
    'minConfidence': minConfidence,
  });

  JevConfig copyWith({
    String? endpoint,
    String? model,
    String? apiKey,
    JevMode? mode,
    bool? images,
    bool? openRouter,
    double? minConfidence,
  }) => JevConfig(
    endpoint: endpoint ?? this.endpoint,
    model: model ?? this.model,
    apiKey: apiKey ?? this.apiKey,
    mode: mode ?? this.mode,
    images: images ?? this.images,
    openRouter: openRouter ?? this.openRouter,
    minConfidence: minConfidence ?? this.minConfidence,
  );

  String? get validationError {
    final uri = Uri.tryParse(endpoint);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        !(uri.scheme == 'https' ||
            (uri.scheme == 'http' &&
                const {
                  'localhost',
                  '127.0.0.1',
                  '::1',
                  '10.0.2.2',
                }.contains(uri.host)))) {
      return 'Use a full HTTPS endpoint or a local test server.';
    }
    if (uri.path.endsWith('/chat/completions')) {
      return 'Use a Decisions endpoint, not Chat Completions.';
    }
    if (model.isEmpty || apiKey.isEmpty) return 'Enter a model ID and API key.';
    return null;
  }
}

class JevFailure implements Exception {
  final String message;
  const JevFailure(this.message);
}

/// One typed answer from Jev.
class JevAnswer {
  final Map<String, dynamic> raw;

  const JevAnswer(this.raw);

  String? get choice => raw['choice']?.toString();

  double? get confidence => (raw['confidence'] as num?)?.toDouble();

  double? get noul => (raw['noul'] as num?)?.toDouble();

  Map<String, double> get probabilities {
    final raw = this.raw['probabilities'];
    if (raw is! Map) return const {};
    return {
      for (final entry in raw.entries)
        entry.key.toString(): (entry.value as num?)?.toDouble() ?? 0,
    };
  }

  double probability(String option) => probabilities[option] ?? 0;

  Map<String, double>? get box {
    final raw = this.raw['box'];
    if (raw is! Map) return null;
    final top = (raw['top'] as num?)?.toDouble();
    final bottom = (raw['bottom'] as num?)?.toDouble();
    final left = (raw['left'] as num?)?.toDouble();
    final right = (raw['right'] as num?)?.toDouble();
    if (top == null || bottom == null || left == null || right == null) {
      return null;
    }
    return {'top': top, 'bottom': bottom, 'left': left, 'right': right};
  }
}

class JevAnswers {
  final Map<String, JevAnswer> _answers;

  const JevAnswers(this._answers);

  JevAnswer? operator [](String id) => _answers[id];

  double noul(String id) => _answers[id]?.noul ?? 0;

  String? choice(String id) => _answers[id]?.choice;

  /// Probability of the option Jev picked. Falls back to confidence for
  /// responses that omit the distribution.
  double chosen(String id) {
    final answer = _answers[id];
    if (answer == null) return 0;
    final pick = answer.choice;
    if (pick == null) return 0;
    final probabilities = answer.probabilities;
    if (probabilities.isEmpty) return answer.confidence ?? 0;
    return answer.probability(pick);
  }
}

/// Small helpers so every request uses the documented question shapes.
class JevQuestion {
  const JevQuestion._();

  static Map<String, dynamic> choice(
    String instructions,
    Map<String, String?> criteria,
  ) => {'type': 'choice', 'instructions': instructions, 'criteria': criteria};

  static Map<String, dynamic> noul(String instructions) => {
    'type': 'noul',
    'instructions': instructions,
  };

  static Map<String, dynamic> box(String instructions) => {
    'type': 'box',
    'instructions': instructions,
  };
}

class Jev {
  final JevConfig config;
  final http.Client client;

  /// Jev is a decision model: one request, many questions, all evaluated in
  /// parallel. Keep the wait short because this sits in the action loop.
  static const defaultTimeout = Duration(seconds: 12);

  Jev(this.config, this.client);

  Future<JevAnswers> ask(
    Object state,
    Map<String, Map<String, dynamic>> questions, {
    String? image,
    Duration timeout = defaultTimeout,
  }) async {
    final answers = await _request(
      state,
      questions,
      image: image,
      timeout: timeout,
    );
    return JevAnswers({
      for (final entry in answers.entries)
        if (entry.value is Map)
          entry.key.toString(): JevAnswer(
            Map<String, dynamic>.from(entry.value as Map),
          ),
    });
  }

  Future<Map> _request(
    Object state,
    Map questions, {
    String? image,
    Duration timeout = defaultTimeout,
  }) async {
    if (config.validationError case final String error) throw JevFailure(error);
    final nativeImage = image != null && image.isNotEmpty && !config.openRouter;
    final request = http.Request('POST', Uri.parse(config.endpoint))
      ..followRedirects = false
      ..headers.addAll({
        'Authorization': 'Bearer ${config.apiKey}',
        'Content-Type': 'application/json',
        if (nativeImage) 'TypeSafe-Danger-Zone-Images': 'true',
      })
      ..body = jsonEncode({
        'model': config.model,
        'state': state,
        'questions': questions,
        if (nativeImage)
          'assets': {
            'luna_screen_snapshot': {
              'type': 'image',
              'format': 'jpg',
              'data_base64': image,
            },
          },
      });
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw JevFailure(
        'HTTP ${response.statusCode} · Check endpoint, key and model ID.',
      );
    }
    final Object? data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const JevFailure('Expected a Decisions API response.');
    }
    if (data is! Map || data['answers'] is! Map) {
      throw const JevFailure('Expected a Decisions API response.');
    }
    return data['answers'];
  }

  Future<void> test() async {
    final answers = await ask('The button is blue.', {
      'color': JevQuestion.choice('What color is the button?', {
        'blue': 'Blue',
        'red': 'Red',
      }),
    });
    if (answers.choice('color') != 'blue') {
      throw const JevFailure('The model didn’t return the expected choice.');
    }
  }
}
