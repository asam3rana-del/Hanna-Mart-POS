import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// tools/deploy_rules_live.sh ke andar device-roles rules ki copy == firebase/firestore.device-roles.rules.
/// (Pehle script mein purani copy thi — live par branch_sync aur role-spelling fix kabhi nahi pahunche.)
void main() {
  test('deploy script ki rules copy repo file jaisi hai', () {
    final script = File('tools/deploy_rules_live.sh').readAsLinesSync();
    final elseAt = script.indexOf('else');
    expect(elseAt, greaterThan(0));
    final start = script.indexWhere((l) => l.startsWith("cat > firestore.rules <<'AHRULES_EOF'"), elseAt) + 1;
    final end = script.indexOf('AHRULES_EOF', start);
    expect(start, greaterThan(0));
    expect(end, greaterThan(start));
    final embedded = script.sublist(start, end).join('\n').trimRight();
    final repo = File('firebase/firestore.device-roles.rules').readAsStringSync().trimRight();
    expect(embedded, repo);
  });
}
