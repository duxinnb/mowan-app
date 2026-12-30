import 'chat_message.dart';

/// Persists per-group parent message pointers inside [Conversation.extras]
/// (`extras['branchParents']: Map<String, String>`, mapping
/// `childGroupId -> parentMessageId`) so editing an earlier message creates an
/// isolated conversation branch and switching `< 1/2 >` restores the entire
/// subtree beneath that version.
///
/// Conversations without `branchParents` (or groups without an entry) fall back
/// seamlessly to linear order, preserving full compatibility with existing
/// chat history without any SQLite schema migration.
final class ConversationBranchTree {
  static const String extrasKey = 'branchParents';

  const ConversationBranchTree._();

  static Map<String, String> fromExtras(Map<String, dynamic>? extras) {
    final raw = extras?[extrasKey];
    if (raw is! Map) return const <String, String>{};
    final out = <String, String>{};
    for (final entry in raw.entries) {
      final k = entry.key?.toString() ?? '';
      final v = entry.value?.toString() ?? '';
      if (k.isNotEmpty && v.isNotEmpty) {
        out[k] = v;
      }
    }
    return out;
  }

  static Map<String, dynamic> writeToExtras(
    Map<String, dynamic> current,
    Map<String, String> parents,
  ) {
    final next = Map<String, dynamic>.from(current);
    if (parents.isEmpty) {
      next.remove(extrasKey);
    } else {
      next[extrasKey] = Map<String, String>.from(parents);
    }
    return next;
  }

  /// Filters a version-collapsed list of messages to only those reachable from
  /// the root through the currently selected versions.
  static List<ChatMessage> filterCollapsed(
    List<ChatMessage> collapsed,
    Map<String, String> branchParents,
  ) {
    if (branchParents.isEmpty || collapsed.isEmpty) return collapsed;
    final out = <ChatMessage>[];
    final activeIds = <String>{};
    for (final msg in collapsed) {
      final gid = msg.groupId ?? msg.id;
      final parentId = branchParents[gid];
      if (parentId == null ||
          parentId.isEmpty ||
          activeIds.contains(parentId)) {
        out.add(msg);
        activeIds.add(msg.id);
      }
    }
    return out;
  }

  /// Anchors any unlinked linear tail messages following [branchGroupId] to
  /// [previousBranchMessageId] so that switching away from the old version
  /// hides the old tail and switching back restores it.
  static Map<String, String> linkExistingTail({
    required List<ChatMessage> collapsedBeforeBranch,
    required String branchGroupId,
    required String previousBranchMessageId,
    required Map<String, String> existingParents,
  }) {
    final idx = collapsedBeforeBranch.indexWhere(
      (m) => (m.groupId ?? m.id) == branchGroupId,
    );
    if (idx < 0 || idx >= collapsedBeforeBranch.length - 1) {
      return Map<String, String>.from(existingParents);
    }
    final next = Map<String, String>.from(existingParents);
    var prevId = previousBranchMessageId;
    for (var i = idx + 1; i < collapsedBeforeBranch.length; i++) {
      final m = collapsedBeforeBranch[i];
      final gid = m.groupId ?? m.id;
      next.putIfAbsent(gid, () => prevId);
      prevId = m.id;
    }
    return next;
  }

  /// When a single message is deleted without deleting its descendants,
  /// reparents any direct children to the deleted message's own parent so they
  /// remain visible.
  static Map<String, String> reparentOnSingleDelete({
    required Map<String, String> existingParents,
    required String deletedGroupId,
    required Set<String> deletedMessageIds,
  }) {
    if (existingParents.isEmpty || deletedMessageIds.isEmpty) {
      return Map<String, String>.from(existingParents);
    }
    final next = Map<String, String>.from(existingParents);
    final grandParent = next.remove(deletedGroupId);
    final childKeys = [
      for (final entry in next.entries)
        if (deletedMessageIds.contains(entry.value)) entry.key,
    ];
    for (final childKey in childKeys) {
      if (grandParent != null && grandParent.isNotEmpty) {
        next[childKey] = grandParent;
      } else {
        next.remove(childKey);
      }
    }
    return next;
  }
}
