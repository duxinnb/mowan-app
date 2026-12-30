import 'package:Kelivo/core/models/chat_message.dart';
import 'package:Kelivo/core/models/conversation_branch_tree.dart';
import 'package:Kelivo/core/models/message_part.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage _msg(
  String id,
  String role,
  String text, {
  String? groupId,
  int version = 0,
}) => ChatMessage(
  id: id,
  role: role,
  parts: [TextPart(text)],
  conversationId: 'c1',
  groupId: groupId ?? id,
  version: version,
);

void main() {
  test('switching < 1/2 > and < 2/2 > switches entire subtree cleanly', () {
    final u1 = _msg('u1', 'user', '好的', groupId: 'g_u1', version: 0);
    final a1 = _msg('a1', 'assistant', '回答1', groupId: 'g_a1');
    final u2 = _msg('u2', 'user', '继续', groupId: 'g_u2');
    final a2 = _msg('a2', 'assistant', '回答1-2', groupId: 'g_a2');

    // Old linear conversation gets retroactively linked when user edits u1 -> u1_v2
    final linked = ConversationBranchTree.linkExistingTail(
      collapsedBeforeBranch: [u1, a1, u2, a2],
      branchGroupId: 'g_u1',
      previousBranchMessageId: 'u1',
      existingParents: const {},
    );
    expect(linked, {'g_a1': 'u1', 'g_u2': 'a1', 'g_a2': 'u2'});

    // Now branch 2 is created under u1_v2
    final u1v2 = _msg('u1_v2', 'user', '嗯', groupId: 'g_u1', version: 1);
    final a1b2 = _msg('a1_b2', 'assistant', '回答2', groupId: 'g_a1_b2');
    final parents = {...linked, 'g_a1_b2': 'u1_v2'};

    // When version 2/2 (u1_v2) is selected -> only Branch 2 is visible
    final viewBranch2 = ConversationBranchTree.filterCollapsed(
      [u1v2, a1, u2, a2, a1b2],
      parents,
    );
    expect(viewBranch2.map((m) => m.id).toList(), ['u1_v2', 'a1_b2']);

    // When switching back to version 1/2 (u1) -> entire Branch 1 returns!
    final viewBranch1 = ConversationBranchTree.filterCollapsed(
      [u1, a1, u2, a2, a1b2],
      parents,
    );
    expect(viewBranch1.map((m) => m.id).toList(), ['u1', 'a1', 'u2', 'a2']);
  });

  test('reparentOnSingleDelete keeps children visible when single parent deleted', () {
    final parents = {'g_a1': 'u1', 'g_u2': 'a1'};
    final next = ConversationBranchTree.reparentOnSingleDelete(
      existingParents: parents,
      deletedGroupId: 'g_u1',
      deletedMessageIds: {'u1'},
    );
    expect(next.containsKey('g_a1'), isFalse);
    expect(next['g_u2'], 'a1');
  });
}
