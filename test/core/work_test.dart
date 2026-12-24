import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/work.dart';

void main() {
  test('new steps join the ones the app has', () {
    const before = Work(
      run: '1',
      steps: [WorkStep(StepKind.stage, 'a'), WorkStep(StepKind.think, 'b')],
    );
    final after = Work.fromJson({
      'run': '1',
      'by': 'Claude',
      'seconds': 9,
      'from': 1,
      'steps': [
        const WorkStep(StepKind.think, 'b2', text: 't', at: 3).toJson(),
        {'kind': 'from a newer PC', 'line': 'c'},
      ],
    }, before);
    expect(after.steps.map((s) => s.line), ['a', 'b2', 'c']);
    expect(after.steps.map((s) => s.kind), [
      StepKind.stage,
      StepKind.think,
      StepKind.stage,
    ]);
    expect((after.by, after.seconds), ('Claude', 9));
    expect((after.steps[1].text, after.steps[1].at), ('t', 3));
  });

  test('a model is named as people say it', () {
    expect(modelName('claude-opus-5-6'), 'Claude Opus 5.6');
    expect(modelName('claude-haiku-4-5-20251001'), 'Claude Haiku 4.5');
    expect(modelName('claude-opus-6'), 'Claude Opus 6');
    expect(modelName('opus'), 'opus');
  });
}
