import 'package:flutter_test/flutter_test.dart';
import 'package:luna/models/luna_models.dart';
import 'package:luna/services/luna_bridge.dart';
import 'package:luna/services/openai_agent.dart';

void main() {
  test('ApiConfig serialization and defaults', () {
    const cfg = ApiConfig(
      baseUrl: 'https://api.openai.com/v1',
      apiKey: 'sk-test',
      model: 'gpt-4o',
    );
    expect(cfg.isConfigured, isTrue);
    expect(cfg.effectiveVisionModel, 'gpt-4o');
    final roundtrip = ApiConfig.fromJson(cfg.toJson());
    expect(roundtrip.baseUrl, cfg.baseUrl);
    expect(roundtrip.model, cfg.model);
  });

  test('OpenAiAgent parses tool_calls and reasoning_content', () {
    final agent = OpenAiAgent(LunaBridge());

    // Single tool call + reasoning_content
    final single = agent.parseAssistantMessage({
      'role': 'assistant',
      'content': null,
      'reasoning_content': 'The user wants to open Clock.',
      'tool_calls': [
        {
          'id': 'call_1',
          'type': 'function',
          'function': {
            'name': 'open_app',
            'arguments': '{"package":"com.android.deskclock"}',
          },
        }
      ],
    });
    expect(single['action'], 'open_app');
    expect(single['package'], 'com.android.deskclock');
    expect(single['_reasoning'], 'The user wants to open Clock.');

    // Parallel tool calls batch
    final batch = agent.parseAssistantMessage({
      'role': 'assistant',
      'tool_calls': [
        {
          'id': 'call_1',
          'type': 'function',
          'function': {'name': 'click', 'arguments': '{"x":200,"y":300}'},
        },
        {
          'id': 'call_2',
          'type': 'function',
          'function': {'name': 'type', 'arguments': '{"text":"hello"}'},
        },
      ],
    });
    expect((batch['actions'] as List).length, 2);
    expect((batch['actions'] as List)[0]['action'], 'click');
    expect((batch['actions'] as List)[1]['text'], 'hello');

    // <think> tag stripped before JSON extraction
    final think = agent.parseAssistantMessage({
      'role': 'assistant',
      'content':
          '<think>Checking screen coordinates {not json}</think>{"action":"done","result":"All set"}',
    });
    expect(think['action'], 'done');
    expect(think['result'], 'All set');

    // Parallel update_todo + open_app tool calls
    final todoBatch = agent.parseAssistantMessage({
      'role': 'assistant',
      'tool_calls': [
        {
          'id': 'call_todo',
          'type': 'function',
          'function': {
            'name': 'update_todo',
            'arguments':
                '{"items":[{"id":"1","task":"Open Clock","status":"in_progress"},{"id":"2","task":"Set timer","status":"pending"}]}',
          },
        },
        {
          'id': 'call_open',
          'type': 'function',
          'function': {
            'name': 'open_app',
            'arguments': '{"package":"com.android.deskclock"}',
          },
        },
      ],
    });
    final acts = todoBatch['actions'] as List;
    expect(acts.length, 2);
    expect(acts[0]['action'], 'update_todo');
    expect((acts[0]['items'] as List).length, 2);
    expect(acts[1]['action'], 'open_app');
  });
}
