import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'backend/workbench.dart';
import 'language.dart';
import 'study_controller.dart';
import 'visuals.dart';

Future<StudyTurn?> showAgentRequest(
  BuildContext context,
  StudyController session,
  AgentRequest packet, {
  Lesson? lesson,
}) => showDialog<StudyTurn>(
  context: context,
  builder: (_) => _AgentRequestDialog(session, packet, lesson),
);

class _AgentRequestDialog extends StatefulWidget {
  const _AgentRequestDialog(this.session, this.packet, this.lesson);
  final StudyController session;
  final AgentRequest packet;
  final Lesson? lesson;
  @override
  State<_AgentRequestDialog> createState() => _AgentRequestDialogState();
}

class _AgentRequestDialogState extends State<_AgentRequestDialog> {
  late final selected = {...widget.packet.sources};
  late bool withHistory = widget.packet.history.isNotEmpty;
  late bool saved = widget.session.store.handoffs.containsKey(widget.packet.id);
  late final agent = TextEditingController(
    text: widget.session.store.externalAgentName,
  );
  final response = TextEditingController();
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
    await widget.session.keepHandoff(packet);
    if (mounted) {
      setState(() {
        busy = false;
        saved = widget.session.storageError == null;
        notice = widget.session.storageError ?? message;
      });
    }
  }

  Future<void> bringBack() async {
    final packet = request;
    if (agent.text.trim().isEmpty || response.text.trim().isEmpty) {
      setState(() => notice = tr.externalReplyRequired);
      return;
    }
    if (!validSourceLabels(response.text, packet.sources.length)) {
      setState(() => notice = tr.externalBadCitation);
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
    if (widget.session.storageError != null) {
      setState(() {
        busy = false;
        notice = widget.session.storageError;
      });
      return;
    }
    Navigator.pop(context, imported);
  }

  @override
  void dispose() {
    agent.dispose();
    response.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final packet = widget.packet;
    final canSend = !busy;
    return AlertDialog(
      scrollable: true,
      title: Text(saved ? tr.returnAgentReply : tr.reviewAgentRequest),
      content: SizedBox(
        width: 490,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(packet.title, style: heading(18)),
            SelectionArea(child: Text(packet.question)),
            for (final p in packet.sources)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(p.title),
                subtitle: Text(
                  p.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                value: selected.contains(p),
                onChanged: saved || busy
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
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  tr.agentHistory(
                    packet.history.map((t) => '#${t.id}').join(' → '),
                  ),
                ),
                value: withHistory,
                onChanged: saved || busy
                    ? null
                    : (v) => setState(() => withHistory = v == true),
              ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(tr.outgoingMaterial),
              children: [SelectionArea(child: Text(request.material))],
            ),
            if (saved) ...[
              TextField(
                controller: agent,
                readOnly: imported != null,
                maxLength: 96,
                decoration: InputDecoration(labelText: tr.externalAgentName),
              ),
              TextField(
                controller: response,
                readOnly: imported != null,
                minLines: 3,
                maxLines: 7,
                decoration: InputDecoration(
                  labelText: tr.externalAgentReply,
                  helperText: tr.externalCitationHint,
                  helperMaxLines: 3,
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
          onPressed: busy ? null : () => Navigator.pop(context),
          child: Text(tr.close),
        ),
        if (saved && imported == null)
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    setState(() => busy = true);
                    await widget.session.discardHandoff(packet.id);
                    if (!context.mounted) return;
                    if (widget.session.storageError == null) {
                      Navigator.pop(context);
                    } else {
                      setState(() {
                        busy = false;
                        notice = widget.session.storageError;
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
            onPressed: busy ? null : bringBack,
            child: Text(tr.returnAgentReply),
          )
        else if (widget.lesson != null)
          FilledButton(
            onPressed: canSend && widget.session.workingLesson == null
                ? () async {
                    setState(() => busy = true);
                    final reply = await widget.session.answer(
                      widget.lesson!,
                      request,
                    );
                    if (context.mounted) Navigator.pop(context, reply);
                  }
                : null,
            child: Text(tr.sendToAgent(widget.session.engine.providerLabel)),
          ),
      ],
    );
  }
}
