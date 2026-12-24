import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/features/deadlines/deadline_rules.dart';

void main() {
  test('civil appeal counts from the next day, across a year end', () {
    expect(deadlineRules[0].lastDay(DateTime(2026, 12, 24)), DateTime(2027, 1, 8));
  });
  test('criminal appeal is counted conservatively', () {
    expect(deadlineRules[2].lastDay(DateTime(2027, 1, 1)), DateTime(2027, 1, 15));
  });
}
