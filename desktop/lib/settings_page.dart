import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'backend/model_api.dart';
import 'backend/workbench.dart';
import 'language.dart';
import 'visuals.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.engine,
    this.directory,
    this.onProfileChanged,
  });
  final LocalTutor engine;
  final VoidCallback? onProfileChanged;
  final Directory? directory;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final base = TextEditingController(),
      model = TextEditingController(),
      keyInput = TextEditingController();
  ModelSettings settings = const ModelSettings();
  ModelProfile get saved => settings.forProvider(provider);
  bool remote = false, busy = true, loaded = false;
  String? status, catalogMessage;
  NoticeTone statusTone = NoticeTone.information;
  bool catalogFailed = false;
  ApiProvider provider = ApiProvider.openAI;
  List<String> models = [];
  int catalogRevision = 0;
  bool listing = false, keyEdited = false;
  final keyFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    keyFocus.addListener(onKeyFocus);
    reload();
  }

  @override
  void dispose() {
    keyFocus.dispose();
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
    status = null;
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
    FocusScope.of(context).unfocus();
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

  Future<void> submit({required bool probe}) => run(() async {
    final endpoint = remote
        ? ModelProfile.normalizeBase(base.text)
        : saved.base;
    final id = model.text.trim();
    final token = keyInput.text.trim();
    if (remote && id.isEmpty) throw ApiFailure(tr.modelRequired);
    if (remote && needsCredential) throw ApiFailure(tr.keyRequired);
    if (token.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      throw ApiFailure(tr.invalidKey);
    }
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
    if (mounted) widget.onProfileChanged?.call();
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

  Future<void> forget() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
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
      if (mounted) widget.onProfileChanged?.call();
      if (mounted) {
        settings = next;
        if (provider == next.selected) remote = false;
        displayProvider(provider);
      }
      return tr.settingsSaved;
    });
  }

  Widget languageControl() => DropdownButton<String>(
    value: language.value.languageCode,
    items: const [
      DropdownMenuItem(value: 'zh', child: Text('简体中文')),
      DropdownMenuItem(value: 'en', child: Text('English')),
    ],
    onChanged: busy
        ? null
        : (v) => run(() async {
            if (v != null) {
              await changeLanguage(widget.directory, Locale(v));
              await widget.engine.initialize();
            }
            return null;
          }),
  );

  Widget modeControl() => SegmentedButton<bool>(
    segments: [
      ButtonSegment(value: false, label: Text(tr.onDevice)),
      ButtonSegment(value: true, label: Text(tr.modelApi)),
    ],
    selected: {remote},
    onSelectionChanged: busy || !loaded
        ? null
        : (v) {
            setState(() {
              invalidateCatalog();
              remote = v.single;
              status = null;
            });
            if (remote) autoList();
          },
  );

  Widget preferences({required bool horizontal}) {
    final locale = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr.interfaceLanguage, style: heading(22)),
        const SizedBox(height: 10),
        languageControl(),
      ],
    );
    final tutor = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr.tutorProvider, style: heading(22)),
        const SizedBox(height: 10),
        modeControl(),
      ],
    );
    if (horizontal) {
      return Wrap(spacing: 48, runSpacing: 16, children: [locale, tutor]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        locale,
        const Divider(height: 36, color: line),
        tutor,
      ],
    );
  }

  Widget apiFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      InputDecorator(
        decoration: InputDecoration(
          labelText: tr.provider,
          helperText: tr.providerRestore,
          border: const OutlineInputBorder(),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<ApiProvider>(
            value: provider,
            isExpanded: true,
            isDense: true,
            items: [
              for (final p in ApiProvider.values)
                DropdownMenuItem(
                  value: p,
                  child: Text(switch (p) {
                    ApiProvider.openAI => 'OpenAI',
                    ApiProvider.deepSeek => 'DeepSeek',
                    ApiProvider.ollama => tr.localOllama,
                    ApiProvider.custom => tr.customProvider,
                  }),
                ),
            ],
            onChanged: busy
                ? null
                : (p) {
                    if (p != null) selectProvider(p);
                  },
          ),
        ),
      ),
      const SizedBox(height: 12),
      if (provider == ApiProvider.custom)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(tr.customAgentGuide),
        ),
      TextField(
        controller: base,
        enabled: !busy,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: tr.apiBase,
          hintText: 'https://example.com/v1',
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {
          invalidateCatalog();
          keyInput.clear();
          model.clear();
          status = null;
        }),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: keyInput,
        focusNode: keyFocus,
        enabled: !busy,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: tr.apiKey,
          helperText: widget.directory != null && !Platform.isMacOS
              ? tr.desktopKey
              : saved.hasKey && sameBase
              ? tr.savedKey
              : widget.directory == null
              ? tr.webKey
              : tr.optionalKey,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {
          invalidateCatalog();
          keyEdited = true;
          status = null;
        }),
        onSubmitted: (_) {
          keyEdited = false;
          autoList();
        },
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: tr.availableModels,
                border: const OutlineInputBorder(),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  isExpanded: true,
                  isDense: true,
                  menuMaxHeight: 340,
                  value: models.contains(model.text) ? model.text : null,
                  hint: Text(listing ? tr.loadingModels : tr.selectModel),
                  items: [
                    for (final id in models)
                      DropdownMenuItem(
                        value: id,
                        child: Text(
                          id,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: busy || models.isEmpty
                      ? null
                      : (id) {
                          if (id != null) {
                            setState(() {
                              model.text = id;
                              status = null;
                            });
                          }
                        },
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: tr.refreshModels,
            icon: listing
                ? const SizedBox.square(
                    dimension: 19,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            onPressed:
                busy || listing || needsCredential || base.text.trim().isEmpty
                ? null
                : fetchModels,
          ),
        ],
      ),
      if (needsCredential || catalogMessage != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: DeskNotice(
            needsCredential ? tr.keyForList : catalogMessage!,
            tone: catalogFailed ? NoticeTone.error : NoticeTone.information,
          ),
        ),
      const SizedBox(height: 12),
      TextField(
        controller: model,
        enabled: !busy,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: tr.modelId,
          helperText: tr.manualModel,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() => status = null),
      ),
      const SizedBox(height: 12),
    ],
  );
  Widget actions() => DecoratedBox(
    decoration: const BoxDecoration(
      color: paper,
      border: Border(top: BorderSide(color: line)),
    ),
    child: SafeArea(
      top: false,
      child: Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1056),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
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
                    child: Text(
                      tr.probeDetail,
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: muted,
                      ),
                    ),
                  ),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 10,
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
    canPop: !busy,
    child: Scaffold(
      appBar: widget.directory == null
          ? null
          : AppBar(title: Text(tr.settings)),
      bottomNavigationBar: actions(),
      body: LayoutBuilder(
        builder: (ctx, box) {
          final wide =
              box.maxWidth >= 920 &&
              MediaQuery.textScalerOf(ctx).scale(16) <= 21;
          final form = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(remote ? tr.apiConnection : tr.onDevice, style: heading(27)),
              const SizedBox(height: 16),
              if (widget.directory == null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    tr.fontCredit,
                    style: const TextStyle(color: muted),
                  ),
                ),
              if (remote)
                apiFields()
              else
                DeskNotice(
                  widget.engine.installed ? tr.systemModel : tr.offlineLookup,
                ),
            ],
          );
          return SingleChildScrollView(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1056),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(24, wide ? 38 : 22, 24, 24),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 272,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  preferences(horizontal: false),
                                  if (remote) ...[
                                    const SizedBox(height: 24),
                                    DeskNotice(
                                      widget.directory == null
                                          ? tr.webApiScope
                                          : tr.apiScope,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 48),
                            Expanded(child: form),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            preferences(horizontal: true),
                            const Divider(height: 30, color: line),
                            if (remote) ...[
                              DeskNotice(
                                widget.directory == null
                                    ? tr.webApiScope
                                    : tr.apiScope,
                              ),
                              const SizedBox(height: 16),
                            ],
                            form,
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
