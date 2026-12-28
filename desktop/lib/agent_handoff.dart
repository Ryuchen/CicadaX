import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'backend/workbench.dart';
import 'language.dart';
import 'journal_editor.dart' show StudyEditor, discardEdits;
import 'study_controller.dart';
import 'desk_controls.dart';
import 'visuals.dart';

Future<StudyTurn?> showAgentRequest(
  BuildContext context,
  StudyController session,
  AgentRequest packet, {
  ValueChanged<AgentRequest>? onSend,
}) => showDialog<StudyTurn>(
  context: context,
  builder: (_) => _AgentRequestDialog(session, packet, onSend),
);

class _AgentRequestDialog extends StatefulWidget {
  const _AgentRequestDialog(this.session, this.packet, this.onSend);
  final StudyController session;
  final AgentRequest packet;
  final ValueChanged<AgentRequest>? onSend;
  @override
  State<_AgentRequestDialog> createState() => _AgentRequestDialogState();
}

class _AgentRequestDialogState extends StudyEditor<_AgentRequestDialog> {
  @override
  StudyController get session => widget.session;
  @override
  bool get hasEdits =>
      saved &&
      imported == null &&
      (agent.text != session.store.externalAgentName ||
          response.text.isNotEmpty);
  final agentFocus = FocusNode(), responseFocus = FocusNode();
  bool validate = false;
  String? get nameError =>
      agent.text.trim().isEmpty ? tr.externalNameRequired : null;
  String? get replyError {
    if (response.text.trim().isEmpty) return tr.externalReplyRequired;
    if (validSourceLabels(response.text, selected.length)) return null;
    return selected.isEmpty ? tr.externalNoSources : tr.externalBadCitation;
  }

  void changed(String _) {
    if (validate || notice != null) setState(() => notice = null);
  }

  late final selected = {...widget.packet.sources};
  late bool withHistory = widget.packet.history.isNotEmpty;
  late bool saved = widget.session.store.handoffs.containsKey(widget.packet.id);
  late final agent = TextEditingController(
    text: widget.session.store.externalAgentName,
  );
  final response = TextEditingController();
  @override
  bool busy = false;
  String? notice;
  StudyTurn? imported;

  AgentRequest get request => widget.packet.select(
    widget.packet.sources.where(selected.contains).toList(),
    withHistory: withHistory,
  );

  Future<void> copy() async {
    final packet = request;
    setState(() {
      busy = true;
      notice = null;
    });
    var message = tr.materialCopied;
    try {
      await Clipboard.setData(ClipboardData(text: packet.material));
    } catch (_) {
      message = tr.copyFailed;
    }
    if (!saved) await session.keepHandoff(packet);
    if (mounted) {
      setState(() {
        busy = false;
        notice = saved ? message : session.storageError ?? message;
        saved = saved || session.storageError == null;
      });
    }
  }

  Future<void> bringBack() async {
    final packet = request;
    if (nameError != null || replyError != null) {
      setState(() {
        notice = null;
        validate = true;
      });
      (nameError != null ? agentFocus : responseFocus).requestFocus();
      return;
    }
    setState(() => busy = true);
    if (imported == null) {
      imported = await widget.session.importReply(
        packet,
        agent.text,
        response.text,
      );
    } else {
      await widget.session.saveChecked();
    }
    if (!mounted) return;
    if (imported == null || widget.session.storageError != null) {
      setState(() {
        busy = false;
        notice = widget.session.storageError ?? tr.agentParentLost;
      });
      return;
    }
    Navigator.pop(context, imported);
  }

  @override
  void dispose() {
    agentFocus.dispose();
    responseFocus.dispose();
    agent.dispose();
    response.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outgoing = request;
    final packet = saved ? outgoing : widget.packet;
    String sourceTitle(Passage p) {
      final index = outgoing.sources.indexOf(p);
      return index < 0 ? p.title : '[S${index + 1}] ${p.title}';
    }

    final history = tr.agentHistory(
      packet.history.map((t) => '#${t.id}').join(' → '),
    );
    final missing = widget.session.missingParent(packet);
    final canSend = !busy && !missing;
    return guardEdits<StudyTurn>(
      child: DeskDialog(
        width: 580,
        title: Text(saved ? tr.returnAgentReply : tr.reviewAgentRequest),
        content: SizedBox(
          width: 490,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr.agentQuestion, style: context.desk.label),
              const SizedBox(height: 4),
              SelectionArea(
                child: Text(packet.question, style: context.desk.prose),
              ),
              if (packet.title.isNotEmpty &&
                  packet.title != packet.question) ...[
                const SizedBox(height: 8),
                Text(
                  '${tr.agentTopic} · ${packet.title}',
                  style: context.desk.help,
                ),
              ],
              if (missing)
                Text(
                  tr.agentParentLost,
                  style: context.desk.help.copyWith(
                    color: context.desk.errorInk,
                  ),
                ),
              for (final p in packet.sources)
                if (saved)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(sourceTitle(p), style: context.desk.itemTitle),
                    subtitle: Text(
                      p.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.desk.help,
                    ),
                  )
                else
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(sourceTitle(p)),
                    subtitle: Text(
                      p.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    value: selected.contains(p),
                    onChanged: busy
                        ? null
                        : (v) => setState(() {
                            if (v == true) {
                              selected.add(p);
                            } else {
                              selected.remove(p);
                            }
                          }),
                  ),
              if (selected.isEmpty) Text(tr.noAttachedEvidence),
              if (packet.history.isNotEmpty)
                if (saved)
                  Text(history, style: context.desk.help)
                else
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(history),
                    value: withHistory,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => withHistory = v == true),
                  ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(tr.outgoingMaterial),
                children: [SelectionArea(child: Text(outgoing.material))],
              ),
              if (saved) ...[
                DeskField(
                  tr.externalAgentName,
                  error: validate ? nameError : null,
                  child: TextField(
                    controller: agent,
                    focusNode: agentFocus,
                    onChanged: changed,
                    readOnly: busy || imported != null,
                    maxLength: 96,
                  ),
                ),
                const SizedBox(height: 12),
                DeskField(
                  tr.externalAgentReply,
                  help: selected.isEmpty ? null : tr.externalCitationHint,
                  error: validate && nameError == null ? replyError : null,
                  child: TextField(
                    controller: response,
                    focusNode: responseFocus,
                    onChanged: changed,
                    style: context.desk.prose,
                    readOnly: busy || imported != null,
                    minLines: 3,
                    maxLines: 7,
                  ),
                ),
              ] else
                Text(tr.handoffGuide),
              if (notice != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(notice!),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.maybePop(context),
            child: Text(tr.close),
          ),
          if (saved && imported == null)
            TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (!await discardEdits(
                            context,
                            title: tr.discardHandoffQuestion,
                            action: tr.discardHandoff,
                          ) ||
                          !mounted) {
                        return;
                      }
                      setState(() => busy = true);
                      try {
                        await session.discardHandoff(packet.id);
                        if (context.mounted) Navigator.pop(context);
                      } catch (error) {
                        if (!mounted) return;
                        setState(() {
                          busy = false;
                          notice =
                              session.describeStorageError?.call(error) ??
                              tr.storageFailed;
                        });
                      }
                    },
              child: Text(tr.discardHandoff),
            ),
          if (imported == null)
            OutlinedButton(
              onPressed: canSend ? copy : null,
              child: Text(tr.copyAgentMaterial),
            ),
          if (saved)
            FilledButton(
              onPressed: canSend ? bringBack : null,
              child: Text(tr.returnAgentReply),
            )
          else if (widget.onSend case final send?)
            FilledButton(
              onPressed: canSend && widget.session.workingLesson == null
                  ? () {
                      Navigator.pop(context);
                      send(outgoing);
                    }
                  : null,
              child: Text(tr.sendToAgent(widget.session.engine.providerLabel)),
            ),
        ],
      ),
    );
  }
}
