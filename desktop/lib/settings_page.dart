import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'backend/model_api.dart';
import 'backend/workbench.dart';
import 'language.dart';
import 'journal_editor.dart' show StudyEditor, discardEdits;
import 'study_controller.dart';
import 'appearance.dart';
import 'desk_controls.dart';
import 'visuals.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.session});
  final StudyController session;
  LocalTutor get engine => session.engine;
  Directory? get directory => session.store.directory;
  @override
  State<SettingsPage> createState() => SettingsPageState();
}

class SettingsPageState extends StudyEditor<SettingsPage> {
  @override
  StudyController get session => widget.session;
  final base = TextEditingController(),
      model = TextEditingController(),
      keyInput = TextEditingController();
  ModelSettings settings = const ModelSettings();
  ModelProfile get saved => settings.forProvider(provider);
  @override
  bool busy = true;
  bool remote = false, loaded = false;
  String? status, catalogMessage;
  NoticeTone statusTone = NoticeTone.information;
  bool catalogFailed = false;
  ApiProvider provider = ApiProvider.openAI;
  List<String> models = [];
  int catalogRevision = 0;
  bool listing = false, keyEdited = false;
  final keyFocus = FocusNode(),
      endpointFocus = FocusNode(),
      modelFocus = FocusNode();
  FocusNode? invalid;
  String? fieldError;
  @override
  bool get hasEdits =>
      loaded &&
      (provider != settings.selected ||
          remote != settings.forProvider(settings.selected).enabled ||
          model.text.trim() != saved.model ||
          keyInput.text.isNotEmpty ||
          (base.text != (saved.base.isEmpty ? provider.base : saved.base) &&
              !sameBase));

  Future<bool> requestClose() async {
    if (busy) return false;
    if (!hasEdits) return true;
    keyEdited = false;
    return discardEdits(context);
  }

  void clearError() {
    invalid = null;
    fieldError = null;
    status = null;
  }

  @override
  void initState() {
    super.initState();
    keyFocus.addListener(onKeyFocus);
    reload();
  }

  @override
  void dispose() {
    keyFocus.dispose();
    endpointFocus.dispose();
    modelFocus.dispose();
    base.dispose();
    model.dispose();
    keyInput.dispose();
    super.dispose();
  }

  void displayProvider(ApiProvider next) {
    invalidateCatalog();
    provider = next;
    base.text = saved.base.isEmpty ? next.base : saved.base;
    model.text = saved.model;
    keyInput.clear();
    clearError();
  }

  void display(ModelSettings next) {
    settings = next;
    widget.engine.profile = next.active;
    remote = next.forProvider(next.selected).enabled;
    displayProvider(next.selected);
    loaded = true;
  }

  Future<void> reload() async {
    setState(() {
      busy = true;
      status = null;
    });
    try {
      final p = await ModelSettings.read();
      if (mounted) setState(() => display(p));
    } on PlatformException {
      if (mounted) {
        setState(() {
          status = tr.keychainFailed;
          statusTone = NoticeTone.error;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (mounted && loaded && remote) autoList();
  }

  void invalidateCatalog() {
    catalogRevision++;
    models = [];
    listing = false;
    keyEdited = false;
    catalogFailed = false;
    catalogMessage = null;
  }

  void onKeyFocus() {
    if (!keyFocus.hasFocus && keyEdited && !busy && remote) {
      keyEdited = false;
      autoList();
    }
  }

  bool get needsCredential =>
      provider.needsKey &&
      keyInput.text.trim().isEmpty &&
      !(saved.hasKey && sameBase);

  void autoList() {
    if (base.text.trim().isNotEmpty && !needsCredential) {
      unawaited(fetchModels());
    }
  }

  void selectProvider(ApiProvider next) {
    if (next == provider) return;
    setState(() => displayProvider(next));
    autoList();
  }

  Future<void> fetchModels() async {
    if (listing || busy || !remote || needsCredential) return;
    final revision = ++catalogRevision;
    setState(() {
      listing = true;
      keyEdited = false;
      catalogFailed = false;
      catalogMessage = null;
    });
    try {
      final result = await ModelApi.listModels(
        provider: provider,
        base: base.text,
        newKey: keyInput.text.trim(),
      );
      if (!mounted || revision != catalogRevision) return;
      setState(() {
        models = result;
        if (result.isEmpty) catalogMessage = tr.modelListEmpty;
      });
    } on ApiFailure catch (e) {
      if (mounted && revision == catalogRevision) {
        setState(() {
          models = [];
          catalogFailed = true;
          catalogMessage = e.message;
        });
      }
    } finally {
      if (mounted && revision == catalogRevision) {
        setState(() => listing = false);
      }
    }
  }

  bool get sameBase {
    try {
      return ModelProfile.normalizeBase(base.text) == saved.base;
    } on ApiFailure {
      return false;
    }
  }

  Future<void> run(Future<String?> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = null;
    });
    FocusScope.of(context).focusedChild?.unfocus();
    try {
      final message = await task();
      if (mounted) {
        setState(() {
          status = message;
          statusTone = NoticeTone.success;
        });
      }
    } on ApiFailure catch (e) {
      if (mounted) {
        setState(() {
          status = e.message;
          statusTone = NoticeTone.error;
        });
      }
    } on PlatformException {
      if (mounted) {
        setState(() {
          status = tr.keychainFailed;
          statusTone = NoticeTone.error;
        });
      }
    } on FileSystemException {
      if (mounted) {
        setState(() {
          status = tr.storageFailed;
          statusTone = NoticeTone.error;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit({required bool probe}) async {
    if (busy) return;
    final id = model.text.trim();
    final token = keyInput.text.trim();
    var endpoint = saved.base;
    void reject(FocusNode focus, String message) {
      setState(() {
        clearError();
        invalid = focus;
        fieldError = message;
      });
      focus.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && focus.context != null) {
          Scrollable.ensureVisible(focus.context!, alignment: .4);
        }
      });
    }

    if (remote) {
      try {
        endpoint = ModelProfile.normalizeBase(base.text);
      } on ApiFailure catch (e) {
        reject(endpointFocus, e.message);
        return;
      }
      if (needsCredential || token.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
        reject(keyFocus, needsCredential ? tr.keyRequired : tr.invalidKey);
        return;
      }
      if (id.isEmpty) {
        reject(modelFocus, tr.modelRequired);
        return;
      }
    } else if (token.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      setState(() {
        statusTone = NoticeTone.error;
        status = tr.invalidKey;
      });
      return;
    }
    clearError();
    await run(() async {
      if (probe) {
        await ModelApi.complete(
          provider: provider,
          base: endpoint,
          model: id,
          newKey: token,
          messages: const [
            {'role': 'user', 'content': 'Reply OK.'},
          ],
        );
        return tr.probeSuccess;
      }
      final p = await ModelSettings.save(
        provider: provider,
        enabled: remote,
        base: endpoint,
        model: id,
        newKey: token,
      );
      widget.engine.profile = p.active;
      session.refreshViews();
      if (mounted) {
        if (remote) {
          settings = p;
          keyInput.clear();
          keyEdited = false;
        } else {
          display(p);
        }
      }
      return tr.settingsSaved;
    });
  }

  Future<void> forget() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => DeskDialog(
        title: Text(tr.forgetProfile),
        content: Text(tr.forgetDetail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr.forgetProfile),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await run(() async {
      final next = await ModelSettings.forget(provider);
      widget.engine.profile = next.active;
      session.refreshViews();
      if (mounted) {
        settings = next;
        if (provider == next.selected) remote = false;
        displayProvider(provider);
      }
      return tr.settingsSaved;
    });
  }

  Widget languageControl() => DeskSelect<String>(
    value: language.value.languageCode,
    options: const {'zh': '简体中文', 'en': 'English'},
    onChanged: busy
        ? null
        : (v) => run(() async {
            await changeLanguage(widget.directory, Locale(v));
            await widget.engine.initialize();
            return null;
          }),
  );

  Widget modeControl() => DeskTabs<bool>(
    value: remote,
    labels: {false: tr.onDevice, true: tr.modelApi},
    onChanged: busy || !loaded
        ? null
        : (v) {
            if (v == remote) return;
            setState(() {
              invalidateCatalog();
              remote = v;
              clearError();
            });
            if (remote) autoList();
          },
  );

  Widget pair(bool wide, Widget first, Widget second) => wide
      ? Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 16),
            Expanded(child: second),
          ],
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, const SizedBox(height: 16), second],
        );

  Widget apiFields(bool wide) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      pair(
        wide,
        DeskField(
          tr.provider,
          help: tr.providerRestore,
          child: DeskSelect<ApiProvider>(
            value: provider,
            options: {
              ApiProvider.openAI: 'OpenAI',
              ApiProvider.deepSeek: 'DeepSeek',
              ApiProvider.ollama: tr.localOllama,
              ApiProvider.custom: tr.customProvider,
            },
            onChanged: busy ? null : selectProvider,
          ),
        ),
        DeskField(
          tr.apiBase,
          error: invalid == endpointFocus ? fieldError : null,
          child: TextField(
            controller: base,
            focusNode: endpointFocus,
            enabled: !busy,
            autocorrect: false,
            decoration: const InputDecoration(
              hintText: 'https://example.com/v1',
            ),
            onChanged: (_) => setState(() {
              invalidateCatalog();
              keyInput.clear();
              model.clear();
              clearError();
            }),
          ),
        ),
      ),
      if (provider == ApiProvider.custom) ...[
        const SizedBox(height: 12),
        Text(tr.customAgentGuide, style: context.desk.help),
      ],
      const SizedBox(height: 16),
      DeskField(
        tr.apiKey,
        error: invalid == keyFocus ? fieldError : null,
        help: widget.directory != null && !Platform.isMacOS
            ? tr.desktopKey
            : saved.hasKey && sameBase
            ? tr.savedKey
            : widget.directory == null
            ? tr.webKey
            : tr.optionalKey,
        child: TextField(
          controller: keyInput,
          focusNode: keyFocus,
          enabled: !busy,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() {
            invalidateCatalog();
            keyEdited = true;
            clearError();
          }),
          onSubmitted: (_) {
            keyEdited = false;
            autoList();
          },
        ),
      ),
      const SizedBox(height: 16),
      pair(
        wide,
        DeskField(
          tr.availableModels,
          child: Row(
            children: [
              Expanded(
                child: DeskSelect<String>(
                  value: models.contains(model.text) ? model.text : null,
                  hint: listing ? tr.loadingModels : tr.selectModel,
                  options: {for (final id in models) id: id},
                  onChanged: busy || models.isEmpty
                      ? null
                      : (id) => setState(() {
                          model.text = id;
                          clearError();
                        }),
                ),
              ),
              const SizedBox(width: 4),
              deskIconButton(
                tooltip: tr.refreshModels,
                icon: listing
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
                onPressed:
                    busy ||
                        listing ||
                        needsCredential ||
                        base.text.trim().isEmpty
                    ? null
                    : fetchModels,
              ),
            ],
          ),
        ),
        DeskField(
          tr.modelId,
          help: tr.manualModel,
          error: invalid == modelFocus ? fieldError : null,
          child: TextField(
            controller: model,
            focusNode: modelFocus,
            enabled: !busy,
            autocorrect: false,
            decoration: InputDecoration(hintText: tr.modelHint),
            onChanged: (_) => setState(clearError),
          ),
        ),
      ),
      if (needsCredential || catalogMessage != null) ...[
        const SizedBox(height: 12),
        DeskNotice(
          needsCredential ? tr.keyForList : catalogMessage!,
          tone: catalogFailed ? NoticeTone.error : NoticeTone.information,
        ),
      ],
    ],
  );

  Widget actions() => DecoratedBox(
    decoration: BoxDecoration(
      color: context.desk.paper,
      border: Border(top: BorderSide(color: context.desk.line)),
    ),
    child: SafeArea(
      top: false,
      child: Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 896),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: widget.directory == null ? 16 : 24,
              vertical: 12,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (busy) const LinearProgressIndicator(minHeight: 2),
                if (status != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: DeskNotice(status!, tone: statusTone),
                  ),
                if (remote && loaded)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(tr.probeDetail, style: context.desk.help),
                  ),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (remote && saved.base.isNotEmpty)
                      TextButton(
                        onPressed: busy ? null : forget,
                        child: Text(tr.forgetProfile),
                      ),
                    if (remote && loaded)
                      OutlinedButton.icon(
                        onPressed: busy ? null : () => submit(probe: true),
                        icon: const Icon(Icons.sync, size: 16),
                        label: Text(tr.testConnection),
                      ),
                    if (loaded)
                      FilledButton(
                        onPressed: busy ? null : () => submit(probe: false),
                        child: Text(tr.saveSettings),
                      )
                    else
                      TextButton(
                        onPressed: busy ? null : reload,
                        child: Text(tr.retry),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: ModalRoute.of(context)?.isFirst == true,
    onPopInvokedWithResult: (popped, _) async {
      if (!popped &&
          Navigator.canPop(context) &&
          await requestClose() &&
          context.mounted) {
        Navigator.pop(context);
      }
    },
    child: Scaffold(
      appBar: ModalRoute.of(context)?.isFirst == false
          ? AppBar(
              title: Text(tr.settings),
              leading: ModalRoute.of(context) is PopupRoute
                  ? const CloseButton()
                  : null,
            )
          : null,
      bottomNavigationBar: actions(),
      body: LayoutBuilder(
        builder: (ctx, box) {
          final wide =
              box.maxWidth >= 720 &&
              MediaQuery.textScalerOf(ctx).scale(16) <= 21;
          return SingleChildScrollView(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 896),
                child: Padding(
                  padding: EdgeInsets.all(wide ? 24 : 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              tr.deskAppearance,
                              style: ctx.desk.sectionTitle,
                            ),
                          ),
                          const AppearanceSwitch(),
                        ],
                      ),
                      const SizedBox(height: 16),
                      pair(
                        wide,
                        DeskField(
                          tr.interfaceLanguage,
                          child: languageControl(),
                        ),
                        DeskField(tr.tutorProvider, child: modeControl()),
                      ),
                      const Divider(height: 40),
                      Text(
                        remote ? tr.apiConnection : tr.onDevice,
                        style: ctx.desk.sectionTitle,
                      ),
                      const SizedBox(height: 12),
                      if (remote) ...[
                        Text(
                          widget.directory == null
                              ? tr.webApiScope
                              : tr.apiScope,
                          style: ctx.desk.help,
                        ),
                        const SizedBox(height: 16),
                        apiFields(wide),
                      ] else
                        DeskNotice(
                          widget.engine.installed
                              ? tr.systemModel
                              : tr.offlineLookup,
                        ),
                      if (widget.directory == null) ...[
                        const SizedBox(height: 20),
                        Text(tr.fontCredit, style: ctx.desk.caption),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
