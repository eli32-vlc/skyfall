import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:luna/services/jev.dart';

void main() {
  test('config decodes current and legacy modes', () {
    expect(
      JevConfig.decode(jsonEncode({'enabled': true})).mode,
      JevMode.runner,
    );
    expect(
      JevConfig.decode(jsonEncode({'mode': 'assistant'})).mode,
      JevMode.runner,
    );
    expect(
      JevConfig.decode(jsonEncode({'mode': 'off', 'enabled': true})).mode,
      JevMode.off,
    );
    const config = JevConfig(
      mode: JevMode.runner,
      minConfidence: .8,
      images: true,
      apiKey: 'key',
      model: 'jev-latest',
    );
    final decoded = JevConfig.decode(config.encode());
    expect(decoded.mode, JevMode.runner);
    expect(decoded.minConfidence, .8);
    expect(decoded.images, isTrue);
  });

  test('validation rejects bad endpoints', () {
    expect(
      const JevConfig(
        endpoint: 'http://example.com/x',
        apiKey: 'k',
        model: 'm',
      ).validationError,
      contains('HTTPS'),
    );
    expect(
      const JevConfig(
        endpoint: 'https://example.com/chat/completions',
        apiKey: 'k',
        model: 'm',
      ).validationError,
      contains('Decisions'),
    );
    expect(
      const JevConfig(
        endpoint: 'https://example.com/v1/systemone',
        apiKey: 'k',
        model: 'm',
      ).validationError,
      isNull,
    );
  });

  for (final router in [false, true]) {
    test('images and answers use the documented shape: $router', () async {
      late http.Request sent;
      final client = MockClient((request) async {
        sent = request;
        return http.Response(
          jsonEncode({
            'answers': {
              'done': {'type': 'noul', 'noul': .1},
              'next': {
                'type': 'choice',
                'choice': 'tap_1',
                'confidence': .9,
                'probabilities': {'tap_1': .9},
              },
              'target_box': {
                'type': 'box',
                'box': {'top': .2, 'bottom': .4, 'left': .1, 'right': .3},
                'confidence': null,
              },
            },
          }),
          200,
        );
      });
      final jev = Jev(
        JevConfig(
          endpoint: 'https://api.typesafe.ai/v1/systemone',
          model: 'jev-latest',
          apiKey: 'key',
          images: true,
          openRouter: router,
        ),
        client,
      );
      final answers = await jev.ask(
        {
          'goal': 'Open alarms',
          'screen': router
              ? {
                  'type': 'image_url',
                  'image_url': {'url': 'data:image/jpeg;base64,c2NyZWVu'},
                }
              : 'luna_screen_snapshot',
        },
        {
          'next': JevQuestion.choice('Pick', {'tap_1': 'Alarms'}),
          'done': JevQuestion.noul('Done?'),
          'target_box': JevQuestion.box('Target'),
        },
        image: 'c2NyZWVu',
      );

      final body = jsonDecode(sent.body) as Map;
      expect(body['model'], 'jev-latest');
      expect(body['questions']['next']['criteria']['tap_1'], 'Alarms');
      final headers = sent.headers.keys.map((key) => key.toLowerCase()).toSet();
      expect(headers.contains('typesafe-danger-zone-images'), !router);
      expect(body.containsKey('assets'), !router);
      if (router) {
        expect(
          body['state']['screen']['image_url']['url'],
          startsWith('data:image/jpeg;base64,'),
        );
      } else {
        final asset = body['assets']['luna_screen_snapshot'] as Map;
        expect(asset['type'], 'image');
        expect(asset['format'], 'jpg');
        expect(asset['data_base64'], 'c2NyZWVu');
        expect(body['state']['screen'], 'luna_screen_snapshot');
      }

      expect(answers.choice('next'), 'tap_1');
      expect(answers.chosen('next'), .9);
      expect(answers.noul('done'), .1);
      expect(answers['target_box']?.box?['top'], .2);
      expect(answers['target_box']?.confidence, isNull);
    });
  }

  test('a non-decision response fails', () async {
    final client = MockClient((request) async => http.Response('nope', 200));
    final jev = Jev(
      const JevConfig(
        endpoint: 'https://api.typesafe.ai/v1/systemone',
        apiKey: 'k',
        model: 'm',
      ),
      client,
    );
    expect(
      () => jev.ask('x', {'done': JevQuestion.noul('Done?')}),
      throwsA(isA<JevFailure>()),
    );
  });
}
